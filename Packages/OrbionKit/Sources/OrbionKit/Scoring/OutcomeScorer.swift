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
            // Pre-storefront reports may contain phantom wins. Never display
            // or retain one when it cannot be recomputed from real readings.
            if change.outcomeJSON != nil, change.verifiedOutcome == nil {
                change.outcomeJSON = nil
            }
            guard let baseline = baseline(for: change, app: app), !baseline.ranks.isEmpty else { continue }
            let daysSince = Date().timeIntervalSince(adoptedAt) / 86_400
            if daysSince < Double(windowDays.first ?? 7) { continue }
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
            // Retention may have pruned observations used for an older
            // report. Never replace a verified later window with an earlier one.
            if let saved = change.verifiedOutcome,
               let previous = saved.windows.last, let latest = report.windows.last,
               previous.days > latest.days { continue }
            guard let encoded = try? JSONEncoder().encode(report) else { continue }
            change.outcomeJSON = encoded

            // Fire a notification on the first verdict transition. Rewriting
            // notifiedVerdictRaw makes this idempotent across sync runs.
            if notificationsOn,
               (report.verdict == .worked || report.verdict == .regressed),
               change.notifiedVerdictRaw != report.verdict.rawValue
            {
                let fieldName = change.field.displayName.lowercased()
                let listing = "\(app.name) (\(app.country.uppercased()))"
                if report.verdict == .worked {
                    await NotificationManager.shared.notifyOutcomeWorked(
                        appName: listing,
                        fieldName: fieldName,
                        bestKeyword: report.bestKeyword,
                        bestDelta: report.bestDelta,
                        changeID: change.id
                    )
                } else {
                    await NotificationManager.shared.notifyOutcomeRegressed(
                        appName: listing,
                        fieldName: fieldName,
                        changeID: change.id
                    )
                }
                change.notifiedVerdictRaw = report.verdict.rawValue
            }
        }
        try? context.save()
    }

    /// A missing key means no search ran. A present key with nil position
    /// means a completed search did not return the app.
    private struct BaselinePayload: Codable {
        let country: String? // absent only in legacy snapshots
        let ranks: [String: BaselineRank]
    }

    private struct BaselineRank: Codable, Equatable {
        let position: Int?
    }

    @MainActor
    public static func captureBaseline(
        targetKeywords: [String],
        app: TrackedApp,
        at copiedAt: Date = .now
    ) -> Data {
        let payload = snapshot(keywords: targetKeywords, app: app, at: copiedAt)
        return (try? JSONEncoder().encode(payload)) ?? Data()
    }

    private static func snapshot(keywords: [String], app: TrackedApp, at date: Date) -> BaselinePayload {
        let country = app.country.lowercased()
        let targets = Set(keywords.map { $0.lowercased() })
        var latest: [String: KeywordRanking] = [:]
        for row in app.rankings where row.checkedAt <= date && row.country.lowercased() == country {
            let key = row.keyword.lowercased()
            guard targets.contains(key), row.checkedAt > (latest[key]?.checkedAt ?? .distantPast) else { continue }
            latest[key] = row
        }
        return BaselinePayload(country: country, ranks: latest.mapValues { BaselineRank(position: $0.position) })
    }

    private static func baseline(for change: PendingMetadataChange, app: TrackedApp) -> BaselinePayload? {
        guard let saved = try? JSONDecoder().decode(BaselinePayload.self, from: change.baselineRanksJSON) else {
            return nil
        }
        if let country = saved.country {
            return country == app.country.lowercased() ? saved : nil
        }
        // Legacy nil meant either "never searched" or "not found", and even
        // numeric ranks could come from another market. Require corroboration
        // at copy time. Never use a later search to fill in a missing baseline.
        let local = snapshot(keywords: change.targetKeywords, app: app, at: change.copiedAt)
        let confirmed = local.ranks.filter { saved.ranks[$0.key] == $0.value }
        let upgraded = BaselinePayload(country: local.country, ranks: confirmed)
        if let encoded = try? JSONEncoder().encode(upgraded) {
            change.baselineRanksJSON = encoded
        }
        return upgraded
    }

    public static func hasBaseline(_ change: PendingMetadataChange) -> Bool {
        guard let saved = try? JSONDecoder().decode(BaselinePayload.self, from: change.baselineRanksJSON),
              let country = saved.country, country == change.app?.country.lowercased() else { return false }
        return !saved.ranks.isEmpty
    }

    private typealias Readings = [(checkedAt: Date, position: Int?)]

    /// Returns nil when no elapsed window had usable observations - the
    /// caller must leave the change pending rather than record a verdict.
    private static func buildReport(
        baseline: BaselinePayload,
        targetKeywords: [String],
        adoptedAt: Date,
        app: TrackedApp
    ) -> OutcomeReport? {
        let keywords = Set(targetKeywords.map { $0.lowercased() }).sorted()
        var readings: [String: Readings] = [:]
        for row in app.rankings where row.country.lowercased() == baseline.country {
            let key = row.keyword.lowercased()
            if baseline.ranks[key] != nil {
                readings[key, default: []].append((row.checkedAt, row.position))
            }
        }
        var windows: [OutcomeReport.Window] = []
        var bestKeyword: String?
        var bestDelta: Int?

        for days in windowDays {
            let windowEnd = adoptedAt.addingTimeInterval(Double(days) * 86_400)
            // Only score windows that have actually elapsed.
            if windowEnd > Date() { break }
            guard let window = scoreWindow(
                baseline: baseline,
                targetKeywords: keywords,
                windowEnd: windowEnd,
                readings: readings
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
            bestDelta: bestDelta,
            storefront: baseline.country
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
        baseline: BaselinePayload,
        targetKeywords: [String],
        windowEnd: Date,
        readings: [String: Readings]
    ) -> WindowScore? {
        var deltas: [(String, Int)] = []
        for keyword in targetKeywords {
            guard let initial = baseline.ranks[keyword],
                  let samples = readings[keyword],
                  let reading = selectReading(from: samples, windowEnd: windowEnd) else { continue }
            // Only completed searches can use the outside-top-200 convention.
            let baselinePos = initial.position ?? 201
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
            total: targetKeywords.count,
            measured: deltas.count,
            bestKeyword: best?.0,
            bestDelta: best?.1
        )
    }
}
