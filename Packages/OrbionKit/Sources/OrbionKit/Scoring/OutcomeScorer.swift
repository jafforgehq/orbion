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

    /// How far before a window's end an observation may sit and still count as
    /// measuring that window. Without this bound, a user who stopped opening
    /// the app after adopting a rewrite would have windows scored against the
    /// adoption-day snapshot (fabricating "inconclusive"), or against no row
    /// at all (fabricating position 201 and a false "regressed" notification).
    /// Four days tolerates weekend gaps in an otherwise daily cadence.
    public static let readingTolerance: TimeInterval = 4 * 86_400

    /// The observation that measures a window: the latest reading at or before
    /// `windowEnd`, but no older than `windowEnd - readingTolerance`. Returns
    /// nil when the window simply wasn't measured - callers must skip the
    /// keyword rather than substitute a value. Pure, for tests.
    static func selectReading(
        from readings: [(checkedAt: Date, position: Int?)],
        windowEnd: Date,
        tolerance: TimeInterval = readingTolerance
    ) -> (checkedAt: Date, position: Int?)? {
        readings
            .filter { $0.checkedAt <= windowEnd && $0.checkedAt >= windowEnd - tolerance }
            .max(by: { $0.checkedAt < $1.checkedAt })
    }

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
            guard let report = buildReport(
                baseline: baseline,
                targetKeywords: change.targetKeywords,
                adoptedAt: adoptedAt,
                app: app
            ) else {
                // No window had usable observations (tracking lapsed). Leave
                // the change pending rather than fabricating a verdict.
                continue
            }
            if let encoded = try? JSONEncoder().encode(report) {
                change.outcomeJSON = encoded
            }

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

    /// Returns nil when no elapsed window had usable observations - the
    /// caller must leave the change pending rather than record a verdict.
    private static func buildReport(
        baseline: [String: Int?],
        targetKeywords: [String],
        adoptedAt: Date,
        app: TrackedApp
    ) -> OutcomeReport? {
        var windows: [OutcomeReport.Window] = []
        var bestKeyword: String?
        var bestDelta: Int?

        for days in windowDays {
            let windowEnd = adoptedAt.addingTimeInterval(Double(days) * 86_400)
            // Only score windows that have actually elapsed.
            if windowEnd > Date() { break }
            guard let window = scoreWindow(
                baseline: baseline,
                targetKeywords: targetKeywords,
                windowEnd: windowEnd,
                app: app
            ) else { continue }
            windows.append(window.report(days: days))
            // Track best keyword/delta in this window - overwrites with each
            // longer window so the final values reflect the latest read.
            if let k = window.bestKeyword, let d = window.bestDelta {
                bestKeyword = k
                bestDelta = d
            }
        }

        guard let latest = windows.last else { return nil }
        let verdict = Self.verdict(forAvgDelta: latest.avgDelta)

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
        let measured: Int
        let bestKeyword: String?
        let bestDelta: Int?
        func report(days: Int) -> OutcomeReport.Window {
            .init(
                days: days,
                avgDelta: avgDelta,
                keywordsImproved: improved,
                keywordsTotal: total,
                keywordsMeasured: measured
            )
        }
    }

    /// Returns nil when no target keyword has an observation inside the
    /// window's tolerance band - a window measured by nothing scores nothing.
    private static func scoreWindow(
        baseline: [String: Int?],
        targetKeywords: [String],
        windowEnd: Date,
        app: TrackedApp
    ) -> WindowScore? {
        let keywords = targetKeywords.map { $0.lowercased() }
        var deltas: [(String, Int)] = []
        for keyword in keywords {
            let readings = app.rankings
                .filter { $0.keyword.lowercased() == keyword }
                .map { (checkedAt: $0.checkedAt, position: $0.position) }
            // Only a reading actually taken near the window's end measures the
            // window. A missing reading means the window wasn't observed for
            // this keyword - skip it. A reading with position == nil is a real
            // observation ("searched, not in the top 200") and scores as 201.
            guard let reading = selectReading(from: readings, windowEnd: windowEnd) else {
                continue
            }
            // Treat "not in top 200" as 201 for delta math - slight optimism
            // bias but consistent with how the keywords table renders rank.
            let baselinePos = baseline[keyword].flatMap { $0 } ?? 201
            let endPos = reading.position ?? 201
            deltas.append((keyword, endPos - baselinePos))
        }
        guard !deltas.isEmpty else { return nil }
        let avg = Double(deltas.reduce(0) { $0 + $1.1 }) / Double(deltas.count)
        let improved = deltas.filter { $0.1 < 0 }.count
        // Best = most-improved (most negative) delta.
        let best = deltas.min(by: { $0.1 < $1.1 })
        return WindowScore(
            avgDelta: avg,
            improved: improved,
            total: keywords.count,
            measured: deltas.count,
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
