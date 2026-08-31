//
//  OverallTrendAnalyzerTests.swift
//  OrbionKitTests
//

import Foundation
import Testing
@testable import OrbionKit

@Suite("Overall trend")
struct OverallTrendAnalyzerTests {
    private let now = Date(timeIntervalSince1970: 1_756_500_000)

    private func reading(daysAgo: Double, position: Int?) -> (checkedAt: Date, position: Int?) {
        (checkedAt: now.addingTimeInterval(-daysAgo * 86_400), position: position)
    }

    // MARK: keywordDelta

    @Test func deltaComparesFreshLatestAgainstBandReading() {
        let readings = [
            reading(daysAgo: 0.5, position: 20),
            reading(daysAgo: 7, position: 32),
            reading(daysAgo: 30, position: 90),
        ]
        #expect(OverallTrendAnalyzer.keywordDelta(readings: readings, now: now) == -12)
    }

    @Test func staleLatestMeansUnmeasured() {
        // Latest reading is 6 days old - it doesn't describe "now".
        let readings = [
            reading(daysAgo: 6, position: 20),
            reading(daysAgo: 8, position: 30),
        ]
        #expect(OverallTrendAnalyzer.keywordDelta(readings: readings, now: now) == nil)
    }

    @Test func comparisonOlderThanBandIsNotUsed() {
        // The only older reading is 30 days old; the old code would have
        // labeled this a "7d" delta.
        let readings = [
            reading(daysAgo: 0.5, position: 20),
            reading(daysAgo: 30, position: 90),
        ]
        #expect(OverallTrendAnalyzer.keywordDelta(readings: readings, now: now) == nil)
    }

    @Test func unrankedAtOneEndScoresAs201() {
        let appeared = [
            reading(daysAgo: 0.5, position: 150),
            reading(daysAgo: 7, position: nil),
        ]
        #expect(OverallTrendAnalyzer.keywordDelta(readings: appeared, now: now) == 150 - 201)

        let unrankedBothEnds = [
            reading(daysAgo: 0.5, position: nil),
            reading(daysAgo: 7, position: nil),
        ]
        #expect(OverallTrendAnalyzer.keywordDelta(readings: unrankedBothEnds, now: now) == nil)
    }

    // MARK: analyze

    private func keyword(latest: Int?, past: Int?) -> OverallTrendAnalyzer.Readings {
        [reading(daysAgo: 0.5, position: latest), reading(daysAgo: 7, position: past)]
    }

    @Test func improvingWhenAverageMovesUp() {
        let trend = OverallTrendAnalyzer.analyze(keywords: [
            keyword(latest: 10, past: 20),
            keyword(latest: 30, past: 33),
            keyword(latest: 50, past: 50),
        ], now: now)
        #expect(trend.verdict == .improving)
        #expect(trend.improved == 2)
        #expect(trend.steady == 1)
        #expect(trend.declined == 0)
        #expect(trend.measured == 3)
    }

    @Test func decliningWhenAverageMovesDown() {
        let trend = OverallTrendAnalyzer.analyze(keywords: [
            keyword(latest: 25, past: 10),
            keyword(latest: 44, past: 40),
            keyword(latest: 50, past: 50),
        ], now: now)
        #expect(trend.verdict == .declining)
        #expect(trend.declined == 2)
    }

    @Test func steadyWhenMovementCancelsOut() {
        let trend = OverallTrendAnalyzer.analyze(keywords: [
            keyword(latest: 10, past: 12),
            keyword(latest: 42, past: 40),
            keyword(latest: 50, past: 50),
        ], now: now)
        #expect(trend.verdict == .steady)
    }

    @Test func insufficientBelowThreeMeasuredKeywords() {
        let trend = OverallTrendAnalyzer.analyze(keywords: [
            keyword(latest: 10, past: 20),
            keyword(latest: 30, past: 35),
            // Unmeasured: no reading in the band.
            [reading(daysAgo: 0.5, position: 12)],
        ], now: now)
        #expect(trend.verdict == .insufficient)
        #expect(trend.measured == 2)
        #expect(trend.totalActive == 3)
    }

    @Test func emptyInputIsInsufficient() {
        let trend = OverallTrendAnalyzer.analyze(keywords: [], now: now)
        #expect(trend.verdict == .insufficient)
        #expect(trend.measured == 0)
    }
}
