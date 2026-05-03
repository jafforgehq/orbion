//
//  RedditDemandSignalAggregator.swift
//  Orbion
//
//  For each tracked keyword, count Reddit posts that mention it in
//  recommendation-intent patterns ("best X app", "recommend X app",
//  "looking for X app"). Map to a 0..100 demand score.
//

import Foundation

enum RedditDemandSignalAggregator {
    /// Patterns that indicate someone is actively looking for an app to do `X`.
    /// We OR them together with Reddit's `(...)` grouping so a single search
    /// counts all three signal types.
    static func recommendationQuery(for keyword: String) -> String {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        return #"("best \#(trimmed) app" OR "recommend \#(trimmed) app" OR "looking for \#(trimmed) app")"#
    }

    /// Maps raw Reddit mention count over the last 90 days to a 0..100 score.
    /// Calibrated so that ~50 mentions = 90 (intense demand), ~5 mentions = 50
    /// (clear demand), 0 mentions = 0 (no signal).
    static func score(mentions: Int) -> Int {
        switch mentions {
        case 0: return 0
        case 1: return 12
        case 2: return 25
        case 3...5: return 40
        case 6...10: return 55
        case 11...20: return 70
        case 21...50: return 85
        default: return 95
        }
    }
}
