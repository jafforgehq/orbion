//
//  DiscoveryScorer.swift
//  OrbionKit
//
//  Scores a keyword for someone who has not built the app yet.
//
//  OpportunityScorer cannot serve this case: it weights `currentRank` and
//  `rankChange7d`, which only exist once you ship. Pre-launch there is no rank,
//  so the question changes from "can I climb here?" to "is there room here, and
//  is anyone looking?".
//
//  WHAT THE INPUTS HONESTLY ARE
//   * competitorWeakness / titleMatch / concentration — computed by
//     KeywordResearchAnalyzer from one Search response. A crowding signal.
//   * hint presence and rank — Apple surfaces this term in autocomplete, and how
//     prominently. Ordinal interest, NOT volume.
//   * hint breadth — in how many storefronts the term is suggested. Corroboration
//     that interest isn't a single-market artifact.
//
//  What none of them are: demand, search volume, revenue, or profitability.
//  Nothing here can tell you a market is *lucrative*, only that it is *enterable*
//  and that Apple's own search knows the term exists.
//

import Foundation

public struct DiscoveryInput: Sendable {
    /// 0...1, from KeywordResearchAnalyzer.
    public let competitorWeakness: Double
    /// 0...1 share of the top 10 whose titles contain the full keyword.
    public let titleMatchRatio: Double
    /// Herfindahl index over top-10 rating counts. High means one app dominates.
    public let incumbentConcentration: Double
    /// Total results the storefront returned.
    public let resultCount: Int
    /// Apple's autocomplete position, if it suggests the term at all.
    public let hintRank: Int?
    /// Storefronts (of those checked) where Apple suggests the term.
    public let hintMarketCount: Int
    /// Storefronts actually checked, so breadth is a ratio not a raw count.
    public let marketsChecked: Int

    public init(
        competitorWeakness: Double,
        titleMatchRatio: Double,
        incumbentConcentration: Double,
        resultCount: Int,
        hintRank: Int? = nil,
        hintMarketCount: Int = 0,
        marketsChecked: Int = 1
    ) {
        self.competitorWeakness = competitorWeakness
        self.titleMatchRatio = titleMatchRatio
        self.incumbentConcentration = incumbentConcentration
        self.resultCount = resultCount
        self.hintRank = hintRank
        self.hintMarketCount = hintMarketCount
        self.marketsChecked = marketsChecked
    }
}

public struct DiscoveryScore: Codable, Sendable, Hashable {
    public let total: Double
    public let roomToEnter: Double
    public let interestSignal: Double
    public let fragmentation: Double
    /// True when Apple never suggested the term anywhere we checked. Such a
    /// keyword may still be worth building for, but the evidence is thinner and
    /// the report must say so.
    public let hasNoInterestEvidence: Bool

    public init(total: Double, roomToEnter: Double, interestSignal: Double,
                fragmentation: Double, hasNoInterestEvidence: Bool) {
        self.total = total
        self.roomToEnter = roomToEnter
        self.interestSignal = interestSignal
        self.fragmentation = fragmentation
        self.hasNoInterestEvidence = hasNoInterestEvidence
    }
}

public enum DiscoveryScorer {

    /// How much space there is for a newcomer.
    public static func roomToEnter(_ input: DiscoveryInput) -> Double {
        // A keyword nobody targets in their title is winnable on relevance alone.
        let titleGap = 1 - clamp01(input.titleMatchRatio)
        // An empty SERP is not opportunity, it's usually a term nobody searches.
        let depth: Double
        switch input.resultCount {
        case 0: depth = 0.0
        case 1..<10: depth = 0.5
        case 10..<60: depth = 1.0
        case 60..<150: depth = 0.8
        default: depth = 0.6
        }
        return clamp01(clamp01(input.competitorWeakness) * 0.55 + titleGap * 0.25 + depth * 0.20)
    }

    /// Ordinal evidence that people search this term. Never a volume estimate.
    public static func interestSignal(_ input: DiscoveryInput) -> Double {
        guard let rank = input.hintRank else { return 0 }
        // Apple's ordering is the only strength cue available; decay it gently.
        let position = max(0, 1 - Double(rank) / 12.0)
        let breadth = input.marketsChecked > 0
            ? Double(input.hintMarketCount) / Double(input.marketsChecked)
            : 0
        return clamp01(position * 0.6 + breadth * 0.4)
    }

    /// Fragmented incumbents are easier to displace than one entrenched leader.
    public static func fragmentation(_ input: DiscoveryInput) -> Double {
        clamp01(1 - clamp01(input.incumbentConcentration))
    }

    public static func score(_ input: DiscoveryInput) -> DiscoveryScore {
        let room = roomToEnter(input)
        let interest = interestSignal(input)
        let frag = fragmentation(input)

        // Room dominates because it rests on the most direct measurement we have.
        // Interest is weighted lower than it "deserves" precisely because it is
        // ordinal and rides on an undocumented endpoint.
        let total = clamp01(room * 0.50 + interest * 0.30 + frag * 0.20)

        return DiscoveryScore(
            total: total,
            roomToEnter: room,
            interestSignal: interest,
            fragmentation: frag,
            hasNoInterestEvidence: input.hintRank == nil && input.hintMarketCount == 0)
    }

    /// Markets where a keyword is materially easier than in the reference market.
    ///
    /// This is the arbitrage the multi-market sweep exists to find: the same term
    /// can be brutal in the US and workable in Brazil, which is an actionable
    /// launch decision rather than a trivia fact.
    public static func arbitrage(
        reference: (country: String, score: DiscoveryScore),
        others: [(country: String, score: DiscoveryScore)],
        minimumDelta: Double = 0.15
    ) -> [(country: String, delta: Double)] {
        others
            .map { ($0.country, $0.score.total - reference.score.total) }
            .filter { $0.1 >= minimumDelta }
            .sorted { $0.1 > $1.1 }
    }
}
