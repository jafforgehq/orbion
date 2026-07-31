//
//  OutcomeScorer.swift
//  Orbion
//
//  Closes the other half of the rewrite-to-rank loop. For every adopted
//  PendingMetadataChange, computes per-target-keyword rank deltas at 7/14/28
//  day windows from the adoption date, and rolls them into a verdict.
//
//  Runs after every rank tracking sweep - outcomes only get sharper as ranks
//  accumulate. Verdict thresholds are intentionally loose: indie devs care
//  about "did this help, hurt, or do nothing" not 95% confidence intervals.
//

import Foundation
import SwiftData
import OSLog

public enum OutcomeScorer {
    private static let log = Logger(subsystem: "app.orbion", category: "outcomes")

    /// Windows we score, in days post-adoption.
    public static let windowDays: [Int] = [7, 14, 28]

    /// "Worked" / "regressed" cutoff - average rank improvement (or regression)
    /// of ≥3 positions across all target keywords. Tuned to err on the side of
    /// declaring "inconclusive" rather than crowing about a false positive.
    public static let verdictThreshold: Double = 3.0

    /// Pure verdict mapping. Extracted so tests can exercise the threshold
    /// without standing up SwiftData fixtures.
    public static func verdict(forAvgDelta avg: Double) -> OutcomeReport.Verdict {
        if avg <= -verdictThreshold { return .worked }
        if avg >= verdictThreshold { return .regressed }
        return .inconclusive
    }

    @MainActor
    public static func score(in context: ModelContext) async {
        let descriptor = FetchDescriptor<PendingMetadataChange>(
            predicate: #Predicate { $0.adoptedAt != nil }
        )
        let adopted = (try? context.fetch(descriptor)) ?? []
        if adopted.isEmpty { return }

        let notificationsOn = UserSettingsRepository.current(in: context).notificationsEnabled

        for change in adopted {
            guard let adoptedAt = change.adoptedAt, let app = change.app else { continue }
            let daysSince = Date().timeIntervalSince(adoptedAt) / 86_400
            // Need at least 7 days of post-adoption data before scoring.
            if daysSince < Double(windowDays.first ?? 7) { continue }

            guard let baseline = decodeBaseline(change.baselineRanksJSON) else { continue }
            let report = buildReport(
                baseline: baseline,
                targetKeywords: change.targetKeywords,
                adoptedAt: adoptedAt,
                app: app
            )
            change.outcomeJSON = (try? JSONEncoder().encode(report)) ?? change.outcomeJSON

            // Fire a notification on the first verdict transition. Rewriting
            // notifiedVerdictRaw makes this idempotent across sync runs.
            if notificationsOn,
               (report.verdict == .worked || report.verdict == .regressed),
               change.notifiedVerdictRaw != report.verdict.rawValue
            {
                let fieldName = change.field.displayName.lowercased()
                if report.verdict == .worked {
                    await NotificationManager.shared.notifyOutcomeWorked(
                        appName: app.name,
                        fieldName: fieldName,
                        bestKeyword: report.bestKeyword,
                        bestDelta: report.bestDelta,
                        changeID: change.id
                    )
                } else {
                    await NotificationManager.shared.notifyOutcomeRegressed(
                        appName: app.name,
                        fieldName: fieldName,
                        changeID: change.id
                    )
                }
                change.notifiedVerdictRaw = report.verdict.rawValue
            }
        }
        try? context.save()
    }

    /// Capture baseline ranks at the moment the user copies a candidate. Reads
    /// the most recent `KeywordRanking` for each target keyword on this app.
    @MainActor
    public static func captureBaseline(
        targetKeywords: [String],
        app: TrackedApp
    ) -> Data {
        var snapshot: [String: Int?] = [:]
        for keyword in targetKeywords.map({ $0.lowercased() }) {
            // Most recent ranking across all tracked-keyword rows for this app
            // matching the keyword string. Untracked target keywords get nil.
            let latest = app.rankings
                .filter { $0.keyword.lowercased() == keyword }
                .sorted { $0.checkedAt > $1.checkedAt }
                .first
            snapshot[keyword] = latest?.position
        }
        // Encode as `[String: Int?]` round-trip-safely.
        let payload = BaselinePayload(ranks: snapshot.mapValues { BaselineRank(position: $0) })
        return (try? JSONEncoder().encode(payload)) ?? Data()
    }

    private static func buildReport(
        baseline: [String: Int?],
        targetKeywords: [String],
        adoptedAt: Date,
        app: TrackedApp
    ) -> OutcomeReport {
        var windows: [OutcomeReport.Window] = []
        var bestKeyword: String?
        var bestDelta: Int?

        for days in windowDays {
            let windowEnd = adoptedAt.addingTimeInterval(Double(days) * 86_400)
            // Only score windows that have actually elapsed.
            if windowEnd > Date() { break }
            let window = scoreWindow(
                baseline: baseline,
                targetKeywords: targetKeywords,
                windowEnd: windowEnd,
                app: app
            )
            windows.append(window.report(days: days))
            // Track best keyword/delta in this window - overwrites with each
            // longer window so the final values reflect the latest read.
            if let k = window.bestKeyword, let d = window.bestDelta {
                bestKeyword = k
                bestDelta = d
            }
        }

        let latest = windows.last
        let avg = latest?.avgDelta ?? 0
        let verdict = Self.verdict(forAvgDelta: avg)

        return OutcomeReport(
            computedAt: .now,
            windows: windows,
            verdict: verdict,
            bestKeyword: bestKeyword,
            bestDelta: bestDelta
        )
    }

    private struct WindowScore {
        let avgDelta: Double
        let improved: Int
        let total: Int
        let bestKeyword: String?
        let bestDelta: Int?
        func report(days: Int) -> OutcomeReport.Window {
            .init(days: days, avgDelta: avgDelta, keywordsImproved: improved, keywordsTotal: total)
        }
    }

    private static func scoreWindow(
        baseline: [String: Int?],
        targetKeywords: [String],
        windowEnd: Date,
        app: TrackedApp
    ) -> WindowScore {
        var deltas: [(String, Int)] = []
        for keyword in targetKeywords.map({ $0.lowercased() }) {
            // Find the ranking closest to (but not after) windowEnd.
            let candidate = app.rankings
                .filter { $0.keyword.lowercased() == keyword && $0.checkedAt <= windowEnd }
                .sorted { $0.checkedAt > $1.checkedAt }
                .first
            // Treat "not in top 200" as 201 for delta math - slight optimism
            // bias but consistent with how the keywords table renders rank.
            let baselinePos = baseline[keyword].flatMap { $0 } ?? 201
            let endPos = candidate?.position ?? 201
            let delta = endPos - baselinePos
            deltas.append((keyword, delta))
        }
        guard !deltas.isEmpty else {
            return WindowScore(avgDelta: 0, improved: 0, total: 0, bestKeyword: nil, bestDelta: nil)
        }
        let avg = Double(deltas.reduce(0) { $0 + $1.1 }) / Double(deltas.count)
        let improved = deltas.filter { $0.1 < 0 }.count
        // Best = most-improved (most negative) delta.
        let best = deltas.min(by: { $0.1 < $1.1 })
        return WindowScore(
            avgDelta: avg,
            improved: improved,
            total: deltas.count,
            bestKeyword: best?.0,
            bestDelta: best?.1
        )
    }

    // MARK: - Codable bridges for the baseline JSON blob

    private struct BaselinePayload: Codable {
        let ranks: [String: BaselineRank]
    }
    private struct BaselineRank: Codable {
        let position: Int?
    }

    private static func decodeBaseline(_ data: Data) -> [String: Int?]? {
        guard let payload = try? JSONDecoder().decode(BaselinePayload.self, from: data) else { return nil }
        return payload.ranks.mapValues { $0.position }
    }
}
