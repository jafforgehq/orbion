//
//  CompetitorScorer.swift
//  Orbion
//
//  Ported from src/lib/scoring/competitor.ts
//
//  competitor_score =
//      shared_keyword_count * 3
//      + top_10_overlap_count * 5
//      + top_50_overlap_count
//      + same_category_bonus
//      + rating_count_strength_bonus
//

import Foundation

public struct CompetitorScoreInput: Sendable {
    public let sharedKeywordCount: Int
    public let top10Count: Int
    public let top50Count: Int
    public let sameCategory: Bool
    public let ratingCount: Int?
}

public enum CompetitorScorer {
    public static func score(_ input: CompetitorScoreInput) -> Double {
        let sameCategoryBonus: Double = input.sameCategory ? 5 : 0
        let ratingStrength = ratingCountStrengthBonus(input.ratingCount ?? 0)
        return Double(input.sharedKeywordCount) * 3
            + Double(input.top10Count) * 5
            + Double(input.top50Count)
            + sameCategoryBonus
            + ratingStrength
    }

    private static func ratingCountStrengthBonus(_ ratings: Int) -> Double {
        switch ratings {
        case _ where ratings >= 100_000: return 8
        case _ where ratings >= 10_000: return 5
        case _ where ratings >= 1_000: return 3
        case _ where ratings >= 100: return 1
        default: return 0
        }
    }
}
