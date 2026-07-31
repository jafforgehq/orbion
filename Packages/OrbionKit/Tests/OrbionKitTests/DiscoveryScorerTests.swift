import Foundation
import Testing
@testable import OrbionKit

struct DiscoveryScorerTests {

    private func input(
        weakness: Double = 0.5, titleMatch: Double = 0.5, concentration: Double = 0.5,
        resultCount: Int = 50, hintRank: Int? = nil,
        hintMarkets: Int = 0, checked: Int = 1
    ) -> DiscoveryInput {
        DiscoveryInput(
            competitorWeakness: weakness, titleMatchRatio: titleMatch,
            incumbentConcentration: concentration, resultCount: resultCount,
            hintRank: hintRank, hintMarketCount: hintMarkets, marketsChecked: checked)
    }

    @Test func emptySerpIsNotTreatedAsOpportunity() {
        // A keyword returning nothing usually means nobody searches it, not that
        // it is wide open. This is the single most dangerous false positive.
        let empty = DiscoveryScorer.roomToEnter(input(weakness: 1.0, titleMatch: 0, resultCount: 0))
        let healthy = DiscoveryScorer.roomToEnter(input(weakness: 1.0, titleMatch: 0, resultCount: 40))
        #expect(empty < healthy)
    }

    @Test func weakIncumbentsBeatStrongOnes() {
        let weak = DiscoveryScorer.roomToEnter(input(weakness: 0.9))
        let strong = DiscoveryScorer.roomToEnter(input(weakness: 0.1))
        #expect(weak > strong)
    }

    @Test func unclaimedTitlesIncreaseRoom() {
        let unclaimed = DiscoveryScorer.roomToEnter(input(titleMatch: 0.0))
        let claimed = DiscoveryScorer.roomToEnter(input(titleMatch: 1.0))
        #expect(unclaimed > claimed)
    }

    @Test func interestIsZeroWithoutHintEvidence() {
        #expect(DiscoveryScorer.interestSignal(input(hintRank: nil)) == 0)
        #expect(DiscoveryScorer.score(input(hintRank: nil)).hasNoInterestEvidence)
    }

    @Test func earlierHintRankOutranksLaterOne() {
        let first = DiscoveryScorer.interestSignal(input(hintRank: 0, hintMarkets: 1, checked: 1))
        let ninth = DiscoveryScorer.interestSignal(input(hintRank: 9, hintMarkets: 1, checked: 1))
        #expect(first > ninth)
    }

    @Test func breadthAcrossMarketsStrengthensInterest() {
        let narrow = DiscoveryScorer.interestSignal(input(hintRank: 2, hintMarkets: 1, checked: 6))
        let broad = DiscoveryScorer.interestSignal(input(hintRank: 2, hintMarkets: 6, checked: 6))
        #expect(broad > narrow, "corroboration across storefronts should count for something")
    }

    @Test func fragmentedMarketsScoreHigherThanDominatedOnes() {
        #expect(DiscoveryScorer.fragmentation(input(concentration: 0.1))
                > DiscoveryScorer.fragmentation(input(concentration: 0.9)))
    }

    @Test func allComponentsStayInUnitRange() {
        for weakness in [0.0, 0.5, 1.0] {
            for match in [0.0, 0.5, 1.0] {
                for count in [0, 5, 50, 200] {
                    for rank in [nil, 0, 20] as [Int?] {
                        let s = DiscoveryScorer.score(input(
                            weakness: weakness, titleMatch: match,
                            resultCount: count, hintRank: rank,
                            hintMarkets: rank == nil ? 0 : 3, checked: 3))
                        #expect(s.total >= 0 && s.total <= 1)
                        #expect(s.roomToEnter >= 0 && s.roomToEnter <= 1)
                        #expect(s.interestSignal >= 0 && s.interestSignal <= 1)
                        #expect(s.fragmentation >= 0 && s.fragmentation <= 1)
                    }
                }
            }
        }
    }

    @Test func roomOutweighsInterest() {
        // Interest rides on an undocumented endpoint and is only ordinal, so it
        // must never dominate the directly-measured crowding signal.
        let roomy = DiscoveryScorer.score(input(weakness: 1.0, titleMatch: 0, resultCount: 40))
        let interesting = DiscoveryScorer.score(
            input(weakness: 0.0, titleMatch: 1.0, resultCount: 40,
                  hintRank: 0, hintMarkets: 6, checked: 6))
        #expect(roomy.total > interesting.total)
    }

    @Test func arbitrageFindsEasierMarketsOnly() {
        let home = DiscoveryScore(total: 0.30, roomToEnter: 0.3, interestSignal: 0.3,
                                  fragmentation: 0.3, hasNoInterestEvidence: false)
        let easy = DiscoveryScore(total: 0.70, roomToEnter: 0.7, interestSignal: 0.7,
                                  fragmentation: 0.7, hasNoInterestEvidence: false)
        let same = DiscoveryScore(total: 0.32, roomToEnter: 0.3, interestSignal: 0.3,
                                  fragmentation: 0.3, hasNoInterestEvidence: false)

        let found = DiscoveryScorer.arbitrage(
            reference: ("us", home), others: [("br", easy), ("de", same)])

        #expect(found.map(\.country) == ["br"], "only materially easier markets qualify")
        #expect(abs(found[0].delta - 0.40) < 0.0001)
    }

    @Test func arbitrageIsOrderedByAdvantage() {
        let home = DiscoveryScore(total: 0.2, roomToEnter: 0.2, interestSignal: 0.2,
                                  fragmentation: 0.2, hasNoInterestEvidence: false)
        func score(_ v: Double) -> DiscoveryScore {
            DiscoveryScore(total: v, roomToEnter: v, interestSignal: v,
                           fragmentation: v, hasNoInterestEvidence: false)
        }
        let found = DiscoveryScorer.arbitrage(
            reference: ("us", home),
            others: [("de", score(0.5)), ("br", score(0.9)), ("jp", score(0.7))])
        #expect(found.map(\.country) == ["br", "jp", "de"])
    }
}

struct ComplaintMinerTests {

    private func review(_ body: String, rating: Int, id: String = UUID().uuidString) -> FetchedReview {
        FetchedReview(sourceReviewId: id, title: nil, body: body, rating: rating,
                      authorName: "u", appVersion: "1.0", submittedAt: .now)
    }

    @Test func ignoresPositiveReviews() {
        let themes = ComplaintMiner.mine(reviews: [
            (review("The sync is wonderful and fast", rating: 5), "A"),
            (review("Sync works great across devices", rating: 5), "B"),
        ])
        #expect(themes.isEmpty, "praise is not an unmet need")
    }

    @Test func requiresMoreThanOneMention() {
        let themes = ComplaintMiner.mine(reviews: [
            (review("sync is broken for me", rating: 2), "A"),
        ])
        #expect(themes.isEmpty, "a single review is an anecdote, not a theme")
    }

    @Test func tallyIsRealAndQuotesAreVerbatim() {
        let body = "The paywall blocks everything after three days"
        let themes = ComplaintMiner.mine(reviews: [
            (review(body, rating: 1), "Alpha"),
            (review("far too expensive for a simple tracker", rating: 2), "Beta"),
        ])
        let pricing = try? #require(themes.first { $0.label == "Pricing and paywalls" })
        #expect(pricing?.mentions == 2)
        #expect(pricing?.sourceApps == ["Alpha", "Beta"])
        #expect(pricing?.sampleQuotes.contains(body) == true,
                "quotes must be verbatim so the user can judge the evidence")
    }

    @Test func sortsByMentionCount() {
        var reviews: [(FetchedReview, String)] = []
        for i in 0..<5 { reviews.append((review("crash on launch \(i)", rating: 1), "A")) }
        for i in 0..<2 { reviews.append((review("too expensive \(i)", rating: 2), "B")) }
        let themes = ComplaintMiner.mine(reviews: reviews)
        #expect(themes.first?.label == "Stability and crashes")
    }

    @Test func excerptTrimsAtSentenceBoundary() {
        let long = String(repeating: "word ", count: 60) + "end."
        let excerpt = try? #require(ComplaintMiner.excerpt(from: long, limit: 40))
        #expect((excerpt?.count ?? 999) <= 41)
    }

    @Test func shortBodiesAreSkipped() {
        #expect(ComplaintMiner.excerpt(from: "bad") == nil)
    }
}
