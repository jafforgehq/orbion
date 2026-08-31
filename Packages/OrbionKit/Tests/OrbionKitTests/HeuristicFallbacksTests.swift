//
//  HeuristicFallbacksTests.swift
//  OrbionKitTests
//
//  The heuristic fallbacks are what every feature degrades to below macOS 26
//  (or when Foundation Models fails) - they must be correct on their own.
//

import Foundation
import Testing
@testable import OrbionKit

@Suite("Metadata rewrite heuristics")
@MainActor
struct MetadataRewriteHeuristicsTests {
    @Test func titleCandidatesRespectLimitAndKeepAppName() {
        let candidates = MetadataRewriteHeuristics.candidates(
            field: .title,
            targetKeywords: ["habit tracker", "daily planner"],
            currentText: nil,
            appName: "Loopy"
        )
        #expect(!candidates.isEmpty)
        for c in candidates {
            #expect(c.charCount <= 30)
            #expect(c.text.contains("Loopy"))
            #expect(!c.keywordsCovered.isEmpty)
            #expect(c.rationale.hasPrefix("Heuristic draft:"))
        }
    }

    @Test func overlongCombinationsAreDropped() {
        let candidates = MetadataRewriteHeuristics.candidates(
            field: .title,
            targetKeywords: ["extraordinarily long keyword phrase exceeding limits"],
            currentText: nil,
            appName: "A Very Long Application Name Indeed"
        )
        for c in candidates { #expect(c.charCount <= 30) }
    }

    @Test func keywordsFieldPacksTokensWithoutAppNameWords() {
        let candidates = MetadataRewriteHeuristics.candidates(
            field: .keywords,
            targetKeywords: ["habit tracker", "loopy streaks", "daily habit"],
            currentText: "focus,productivity",
            appName: "Loopy"
        )
        let text = try! #require(candidates.first).text
        #expect(text.count <= 100)
        #expect(!text.contains(" "))
        // "loopy" is in the app name - Apple indexes the name already.
        #expect(!text.split(separator: ",").contains("loopy"))
        // Tokens are deduplicated ("habit" appears in two targets).
        let tokens = text.split(separator: ",").map(String.init)
        #expect(Set(tokens).count == tokens.count)
        #expect(tokens.contains("habit"))
        #expect(tokens.contains("focus"))
    }

    @Test func descriptionKeepsCurrentCopyAndAddsHook() {
        let candidates = MetadataRewriteHeuristics.candidates(
            field: .description,
            targetKeywords: ["habit tracker"],
            currentText: "Loopy helps you build habits.",
            appName: "Loopy"
        )
        let c = try! #require(candidates.first)
        #expect(c.text.contains("Habit Tracker"))
        #expect(c.text.contains("Loopy helps you build habits."))
    }

    @Test func emptyTargetsProduceNothing() {
        let candidates = MetadataRewriteHeuristics.candidates(
            field: .subtitle, targetKeywords: [], currentText: nil, appName: "Loopy"
        )
        #expect(candidates.isEmpty)
    }
}

@Suite("Review keyword heuristics")
@MainActor
struct ReviewKeywordHeuristicsTests {
    @Test func countsDistinctReviewsNotOccurrences() {
        let reviews: [(title: String?, body: String)] = [
            (title: nil, body: "sleep sounds sleep sounds sleep sounds are wonderful"),
            (title: "sleep sounds", body: "these help me relax"),
            (title: nil, body: "unrelated review body entirely"),
        ]
        let candidates = ReviewKeywordHeuristics.extract(
            reviews: reviews, appName: "Drift", excluding: []
        )
        let sleepSounds = candidates.first { $0.keyword == "sleep sounds" }
        #expect(sleepSounds?.mentionCount == 2)
    }

    @Test func excludesBrandAndTracked() {
        let reviews: [(title: String?, body: String)] = [
            (title: nil, body: "drift timer works great with white noise playback"),
            (title: nil, body: "the white noise playback and drift timer are solid"),
        ]
        let candidates = ReviewKeywordHeuristics.extract(
            reviews: reviews, appName: "Drift", excluding: ["white noise"]
        )
        #expect(!candidates.contains { $0.keyword.contains("drift") })
        #expect(!candidates.contains { $0.keyword == "white noise" })
        #expect(candidates.contains { $0.keyword == "noise playback" })
    }

    @Test func singleMentionPhrasesAreExcluded() {
        let reviews: [(title: String?, body: String)] = [
            (title: nil, body: "unique phrase alpha"),
            (title: nil, body: "different phrase beta"),
        ]
        let candidates = ReviewKeywordHeuristics.extract(
            reviews: reviews, appName: "X", excluding: []
        )
        #expect(candidates.isEmpty)
    }
}

@Suite("Review reply heuristics")
@MainActor
struct ReviewReplyHeuristicsTests {
    private func review(rating: Int, title: String? = nil) -> Review {
        Review(
            externalAppStoreId: "1", country: "us", sourceReviewId: UUID().uuidString,
            title: title, body: "body", rating: rating,
            authorName: nil, appVersion: nil, submittedAt: .now
        )
    }

    @Test func repliesStayWithinAppleLimitForAllRatings() {
        for rating in 1...5 {
            let reply = ReviewReplyHeuristics.draft(
                for: review(rating: rating, title: "Crashes on launch every time I open it on my old iPad"),
                appName: "Loopy"
            )
            #expect(!reply.isEmpty)
            #expect(reply.count <= 300, "rating \(rating) reply is \(reply.count) chars")
            #expect(reply.contains("Loopy"))
        }
    }

    @Test func lowRatingReplyAcknowledgesAndOffersNextStep() {
        let reply = ReviewReplyHeuristics.draft(for: review(rating: 1, title: "Lost my data"), appName: "Loopy")
        #expect(reply.contains("Lost my data"))
        #expect(reply.lowercased().contains("support"))
    }
}

@Suite("Review action heuristics")
@MainActor
struct ReviewActionHeuristicsTests {
    private func theme(_ label: String, _ sentiment: ReviewSentiment, count: Int) -> ReviewTheme {
        ReviewTheme(label: label, sentiment: sentiment, sampleQuotes: [], reviewCount: count)
    }

    @Test func complaintOutranksLargerPraise() {
        let action = ReviewActionHeuristics.topAction(themes: [
            theme("Beautiful design", .praise, count: 40),
            theme("Sync loses data", .complaint, count: 5),
        ])
        #expect(action?.contains("Sync loses data") == true)
    }

    @Test func praiseOnlyBecomesMarketingAdvice() {
        let action = ReviewActionHeuristics.topAction(themes: [
            theme("Beautiful design", .praise, count: 12)
        ])
        #expect(action?.contains("Beautiful design") == true)
        #expect(action?.lowercased().contains("subtitle") == true)
    }

    @Test func emptyThemesReturnNil() {
        #expect(ReviewActionHeuristics.topAction(themes: []) == nil)
    }
}

@Suite("Research insight heuristics")
@MainActor
struct ResearchInsightHeuristicsTests {
    private func row(rank: Int, name: String, titleMatch: Bool = false) -> ResearchAppRow {
        ResearchAppRow(
            rank: rank, trackId: rank, name: name, developer: nil, iconUrl: nil,
            ratingCount: 1000, averageRating: 4.5, price: 0, primaryGenre: nil,
            appStoreUrl: nil, titleMatchesKeyword: titleMatch
        )
    }

    private func analysis(keyword: String, rows: [ResearchAppRow]) -> KeywordResearchResult {
        KeywordResearchResult(
            keyword: keyword, country: "us", resultCount: rows.count, top: rows,
            stats: KeywordResearchStats(
                top10AvgRatingCount: 5000, top10MedianRatingCount: 3000,
                top10TitleMatchRatio: 0.3, top10AverageRating: 4.4,
                incumbentConcentration: 0.2
            ),
            scores: KeywordResearchScores(difficulty: 0.5, competitorWeakness: 0.5),
            verdict: .workable, verdictReason: "test"
        )
    }

    @Test func variantsRequireTwoDistinctTitles() {
        let result = ResearchInsightHeuristics.insight(for: analysis(keyword: "focus", rows: [
            row(rank: 1, name: "Deep Work Timer"),
            row(rank: 2, name: "Deep Work Sessions"),
            row(rank: 3, name: "Unrelated Puzzle Game"),
        ]))
        #expect(result.variants.contains { $0.keyword == "deep work" })
        #expect(!result.variants.contains { $0.keyword.contains("puzzle") })
        #expect(!result.positioningAngle.isEmpty)
        #expect(result.positioningAngle.contains("deterministic summary"))
    }

    @Test func originalKeywordIsNeverAVariant() {
        let result = ResearchInsightHeuristics.insight(for: analysis(keyword: "deep work", rows: [
            row(rank: 1, name: "Deep Work Timer"),
            row(rank: 2, name: "Deep Work Sessions"),
        ]))
        #expect(!result.variants.contains { $0.keyword == "deep work" })
    }
}
