//
//  OverallTrendAnalyzer.swift
//  OrbionKit
//
//  One account-level answer to "is my ASO getting better or worse overall?"
//
//  Compares each active keyword's latest observed position against an
//  observation from a bounded look-back band (5-10 days ago). The band is
//  what keeps the number honest: an unbounded "newest older than 7 days"
//  comparison silently presents month-old data as a weekly trend. Keywords
//  with no observation in the band are reported as unmeasured, never guessed.
//
//  Pure over value tuples so the whole thing is unit-testable without
//  SwiftData fixtures.
//

import Foundation

public struct OverallTrend: Sendable, Equatable {
    public enum Verdict: String, Sendable {
        case improving, steady, declining, insufficient

        public var displayName: String {
            switch self {
            case .improving: return "Improving"
            case .steady: return "Steady"
            case .declining: return "Declining"
            case .insufficient: return "Not enough data"
            }
        }
    }

    public let verdict: Verdict
    /// Keywords whose observed position improved (moved earlier) vs. the band.
    public let improved: Int
    public let declined: Int
    public let steady: Int
    /// Keywords with usable observations at both ends.
    public let measured: Int
    public let totalActive: Int
    /// Mean position change across measured keywords; negative = improved.
    public let avgDelta: Double

    public init(
        verdict: Verdict, improved: Int, declined: Int, steady: Int,
        measured: Int, totalActive: Int, avgDelta: Double
    ) {
        self.verdict = verdict
        self.improved = improved
        self.declined = declined
        self.steady = steady
        self.measured = measured
        self.totalActive = totalActive
        self.avgDelta = avgDelta
    }
}

public enum OverallTrendAnalyzer {
    /// Look-back band: the comparison point must be 5-10 days old. Centered on
    /// a week, wide enough to survive weekend gaps in a daily cadence.
    public static let bandMinAge: TimeInterval = 5 * 86_400
    public static let bandMaxAge: TimeInterval = 10 * 86_400

    /// The latest observation must itself be recent for the comparison to
    /// describe "now".
    public static let latestMaxAge: TimeInterval = 3 * 86_400

    /// Average-delta threshold for calling the overall trend a direction
    /// rather than noise. One full position of average movement across every
    /// measured keyword is a real shift.
    public static let directionThreshold: Double = 1.0

    /// One keyword's observation history: (checkedAt, position). Position nil
    /// means "searched, not found in the top 200".
    public typealias Readings = [(checkedAt: Date, position: Int?)]

    public static func analyze(keywords: [Readings], now: Date = .now) -> OverallTrend {
        var improved = 0, declined = 0, steady = 0
        var deltas: [Int] = []

        for readings in keywords {
            guard let delta = keywordDelta(readings: readings, now: now) else { continue }
            deltas.append(delta)
            if delta < 0 { improved += 1 }
            else if delta > 0 { declined += 1 }
            else { steady += 1 }
        }

        let measured = deltas.count
        let avg = measured > 0 ? Double(deltas.reduce(0, +)) / Double(measured) : 0

        let verdict: OverallTrend.Verdict
        if measured < 3 {
            verdict = .insufficient
        } else if avg <= -directionThreshold {
            verdict = .improving
        } else if avg >= directionThreshold {
            verdict = .declining
        } else {
            verdict = .steady
        }

        return OverallTrend(
            verdict: verdict,
            improved: improved,
            declined: declined,
            steady: steady,
            measured: measured,
            totalActive: keywords.count,
            avgDelta: avg
        )
    }

    /// Position change for one keyword: latest fresh observation vs. the
    /// newest observation inside the look-back band. Nil when either end is
    /// missing - that keyword is unmeasured, not zero. "Not in top 200"
    /// scores as 201 on either end, consistent with OutcomeScorer.
    ///
    /// Public because every "7d Δ" surface (keywords table, KPI strip, CSV
    /// export) uses this one definition - previously each computed its own
    /// unbounded variant that could silently compare against months-old rows.
    public static func keywordDelta(readings: Readings, now: Date = .now) -> Int? {
        let sorted = readings.sorted { $0.checkedAt > $1.checkedAt }
        guard
            let latest = sorted.first,
            latest.checkedAt >= now.addingTimeInterval(-latestMaxAge)
        else { return nil }
        guard let past = sorted.first(where: {
            let age = now.timeIntervalSince($0.checkedAt)
            return age >= bandMinAge && age <= bandMaxAge
        }) else { return nil }
        // A keyword unranked at both ends carries no signal.
        if latest.position == nil && past.position == nil { return nil }
        return (latest.position ?? 201) - (past.position ?? 201)
    }
}
