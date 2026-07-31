//
//  SERPCompetitionScorer.swift
//  Orbion
//
//  A transparent competition signal derived only from one observed Apple
//  Search response. It is not demand, search volume, market size, or revenue.
//
//  0..100 with four weighted bands; we expose the breakdown so the UI can
//  show *why* a score is what it is.
//
//  responseDensity   (0..20)  - how much of the top-200 response is populated
//  competition       (0..40)  - top-10 average rating count band
//  matchConcentration(0..20)  - % of top-10 with the keyword in their title
//  resultDepth       (0..20)  - how many of top-50 carry meaningful rating volume
//

import Foundation

public struct SERPCompetitionBreakdown: Sendable {
    public let responseDensity: Int
    public let competition: Int
    public let matchConcentration: Int
    public let resultDepth: Int

    public var total: Int { min(100, responseDensity + competition + matchConcentration + resultDepth) }
}

public enum SERPCompetitionScorer {
    public static func score(keyword: String, results: [SerpResult]) -> SERPCompetitionBreakdown {
        let resultCount = results.count
        let top10 = results.sorted { $0.position < $1.position }.prefix(10)
        let top50 = results.sorted { $0.position < $1.position }.prefix(50)

        // 1. Response density - scaled toward the requested 200-result limit.
        let responseDensity: Int = {
            if resultCount == 0 { return 0 }
            let ratio = Double(min(resultCount, 200)) / 200.0
            return Int((ratio * 20).rounded())
        }()

        // 2. Competition - band by top-10 average rating count.
        let ratingCounts = top10.compactMap { $0.ratingCount.map(Double.init) }
        let avgTopRating: Double? = ratingCounts.isEmpty ? nil : ratingCounts.reduce(0, +) / Double(ratingCounts.count)
        let competition: Int = {
            guard let avg = avgTopRating else { return 0 }
            switch avg {
            case _ where avg >= 1_000_000: return 40
            case _ where avg >= 100_000: return 32
            case _ where avg >= 10_000: return 22
            case _ where avg >= 1_000: return 14
            case _ where avg >= 100: return 6
            default: return 2
            }
        }()

        // 3. Match concentration - what fraction of the top 10 explicitly target this keyword in their title?
        let normalizedKeyword = keyword.lowercased()
        let matchedCount = top10.filter { result in
            guard let name = result.name?.lowercased() else { return false }
            return tokenize(normalizedKeyword).allSatisfy { name.contains($0) }
        }.count
        let matchRatio = top10.isEmpty ? 0 : Double(matchedCount) / Double(top10.count)
        let matchConcentration = Int((matchRatio * 20).rounded())

        // 4. Result depth - how many of the top 50 have ≥1k ratings? Indicates real ecosystem.
        let depthQualified = top50.filter { ($0.ratingCount ?? 0) >= 1_000 }.count
        let resultDepth: Int = {
            switch depthQualified {
            case _ where depthQualified >= 25: return 20
            case _ where depthQualified >= 15: return 15
            case _ where depthQualified >= 8: return 10
            case _ where depthQualified >= 3: return 5
            default: return 0
            }
        }()

        return SERPCompetitionBreakdown(
            responseDensity: responseDensity,
            competition: competition,
            matchConcentration: matchConcentration,
            resultDepth: resultDepth
        )
    }

    private static func tokenize(_ s: String) -> [String] {
        s.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { $0.count >= 2 }
    }
}
