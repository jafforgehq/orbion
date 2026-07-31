//
//  OpportunityScorer.swift
//  Orbion
//
//  Ported from src/lib/scoring/opportunity.ts
//

import Foundation

public struct OpportunityInput: Sendable {
    public let currentRank: Int?
    public let rankChange7d: Int?              // negative means rank improved
    public let top10AverageRatingCount: Double?
    public let top10TitleSubtitleMatchRatio: Double  // 0..1
    public let relevance: Double               // 0..1
    public let metadataGap: Double             // 0..1
}

public enum OpportunityScorer {
    public static func rankReachability(_ rank: Int?) -> Double {
        guard let rank else { return 0.2 }
        switch rank {
        case ...10: return 0.4
        case 11...30: return 1.0
        case 31...60: return 0.7
        case 61...100: return 0.4
        default: return 0.2
        }
    }

    public static func competitorWeakness(top10AverageRatingCount: Double?, top10TitleMatchRatio: Double) -> Double {
        let ratingScore: Double
        if let rc = top10AverageRatingCount {
            switch rc {
            case _ where rc > 100_000: ratingScore = 0.1
            case _ where rc > 10_000: ratingScore = 0.4
            case _ where rc > 1_000: ratingScore = 0.7
            default: ratingScore = 1.0
            }
        } else {
            ratingScore = 0.5
        }
        let matchScore = 1 - top10TitleMatchRatio
        return clamp01((ratingScore + matchScore) / 2)
    }

    public static func positiveMomentum(_ rankChange7d: Int?) -> Double {
        guard let d = rankChange7d else { return 0.5 }
        if d <= -10 { return 1.0 }
        if d <= -3 { return 0.8 }
        if d < 0 { return 0.6 }
        if d == 0 { return 0.5 }
        if d <= 3 { return 0.3 }
        return 0.1
    }

    public static func score(_ input: OpportunityInput) -> Double {
        let relevance = clamp01(input.relevance)
        let reachability = rankReachability(input.currentRank)
        let weakness = competitorWeakness(
            top10AverageRatingCount: input.top10AverageRatingCount,
            top10TitleMatchRatio: input.top10TitleSubtitleMatchRatio)
        let momentum = positiveMomentum(input.rankChange7d)
        let gap = clamp01(input.metadataGap)
        return relevance * 0.35
            + reachability * 0.25
            + weakness * 0.20
            + momentum * 0.10
            + gap * 0.10
    }
}

@inline(__always)
public func clamp01(_ value: Double) -> Double {
    min(1, max(0, value))
}
