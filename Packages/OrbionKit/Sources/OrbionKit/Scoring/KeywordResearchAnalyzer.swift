//
//  KeywordResearchAnalyzer.swift
//  Orbion
//
//  Ported from src/lib/scoring/keyword-research.ts
//

import Foundation

public enum ResearchVerdict: String, Codable, CaseIterable, Sendable {
    case wideOpen = "wide_open"
    case workable
    case saturated
    case brutal

    public var displayName: String {
        switch self {
        case .wideOpen: return "Sparse results"
        case .workable: return "Mixed results"
        case .saturated: return "Crowded results"
        case .brutal: return "Highly crowded"
        }
    }
}

public struct ResearchAppRow: Codable, Hashable, Sendable {
    public let rank: Int
    public let trackId: Int
    public let name: String
    public let developer: String?
    public let iconUrl: String?
    public let ratingCount: Int?
    public let averageRating: Double?
    public let price: Double?
    public let primaryGenre: String?
    public let appStoreUrl: String?
    public let titleMatchesKeyword: Bool
}

public struct KeywordResearchStats: Codable, Sendable {
    public let top10AvgRatingCount: Double?
    public let top10MedianRatingCount: Double?
    public let top10TitleMatchRatio: Double
    public let top10AverageRating: Double?
    public let incumbentConcentration: Double
}

public struct KeywordResearchScores: Codable, Sendable {
    public let difficulty: Double
    public let competitorWeakness: Double
}

public struct KeywordResearchResult: Codable, Sendable {
    public let keyword: String
    public let country: String
    public let resultCount: Int
    public let top: [ResearchAppRow]
    public let stats: KeywordResearchStats
    public let scores: KeywordResearchScores
    public let verdict: ResearchVerdict
    public let verdictReason: String
}

public enum KeywordResearchAnalyzer {
    public static let topN = 10

    public static func analyze(keyword: String, country: String, results: [ItunesAppResult]) -> KeywordResearchResult {
        let top = results.prefix(25).enumerated().map { idx, r in
            row(from: r, rank: idx + 1, keyword: keyword)
        }
        let top10 = Array(top.prefix(topN))

        let ratingCounts: [Double] = top10.compactMap { $0.ratingCount.map(Double.init) }
        let ratings: [Double] = top10.compactMap { $0.averageRating }

        let top10Avg = avg(ratingCounts)
        let top10Median = median(ratingCounts)
        let top10AvgRating = avg(ratings)
        let top10TitleMatch = top10.isEmpty ? 0 : Double(top10.filter { $0.titleMatchesKeyword }.count) / Double(top10.count)
        let concentration = herfindahl(ratingCounts)

        let weakness = competitorWeaknessFromStats(top10Avg: top10Avg, titleMatch: top10TitleMatch)
        let difficulty = clamp01(1 - weakness)

        let (verdict, reason) = decide(
            top10Avg: top10Avg,
            titleMatch: top10TitleMatch,
            concentration: concentration,
            resultCount: results.count
        )

        return KeywordResearchResult(
            keyword: keyword,
            country: country,
            resultCount: results.count,
            top: Array(top),
            stats: KeywordResearchStats(
                top10AvgRatingCount: top10Avg,
                top10MedianRatingCount: top10Median,
                top10TitleMatchRatio: top10TitleMatch,
                top10AverageRating: top10AvgRating,
                incumbentConcentration: concentration
            ),
            scores: KeywordResearchScores(difficulty: difficulty, competitorWeakness: weakness),
            verdict: verdict,
            verdictReason: reason
        )
    }

    private static func row(from r: ItunesAppResult, rank: Int, keyword: String) -> ResearchAppRow {
        ResearchAppRow(
            rank: rank,
            trackId: r.trackId,
            name: r.trackName,
            developer: r.artistName,
            iconUrl: r.artworkUrl100 ?? r.artworkUrl60,
            ratingCount: r.userRatingCount,
            averageRating: r.averageUserRating,
            price: r.price,
            primaryGenre: r.primaryGenreName,
            appStoreUrl: r.trackViewUrl,
            titleMatchesKeyword: titleContainsKeyword(title: r.trackName, keyword: keyword)
        )
    }

    private static func titleContainsKeyword(title: String, keyword: String) -> Bool {
        guard !title.isEmpty, !keyword.isEmpty else { return false }
        let haystack = title.lowercased()
        let tokens = keyword.lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { $0.count >= 3 }
        if tokens.isEmpty { return haystack.contains(keyword.lowercased()) }
        return tokens.allSatisfy { haystack.contains($0) }
    }

    private static func competitorWeaknessFromStats(top10Avg: Double?, titleMatch: Double) -> Double {
        let ratingScore: Double
        if let rc = top10Avg {
            switch rc {
            case _ where rc > 100_000: ratingScore = 0.1
            case _ where rc > 10_000: ratingScore = 0.4
            case _ where rc > 1_000: ratingScore = 0.7
            default: ratingScore = 1.0
            }
        } else {
            ratingScore = 0.5
        }
        let matchScore = 1 - titleMatch
        return clamp01((ratingScore + matchScore) / 2)
    }

    private static func decide(top10Avg: Double?, titleMatch: Double, concentration: Double, resultCount: Int)
        -> (ResearchVerdict, String)
    {
        if resultCount == 0 {
            return (.wideOpen, "No apps were returned in this observed Search response. This does not establish demand or the absence of competitors.")
        }
        if let avg = top10Avg, avg > 100_000 {
            return (
                .brutal,
                "The top 10 returned apps average \(formatCount(avg)) ratings. This is a crowded-result signal, not a market-size estimate."
            )
        }
        if let avg = top10Avg, avg > 10_000, titleMatch >= 0.5 {
            return (
                .saturated,
                "The top 10 returned apps average \(formatCount(avg)) ratings and \(Int((titleMatch * 100).rounded()))% contain this term in their title."
            )
        }
        if let avg = top10Avg, avg < 1_000, titleMatch < 0.5 {
            return (
                .wideOpen,
                "The top 10 returned apps average \(formatCount(avg)) ratings and few contain this term in their title. More observation is needed before drawing a market conclusion."
            )
        }
        var reasons: [String] = []
        if let avg = top10Avg {
            reasons.append("top-10 avg \(formatCount(avg)) ratings")
        }
        reasons.append("\(Int((titleMatch * 100).rounded()))% title-match")
        reasons.append(concentration > 0.4 ? "a few apps dominate the SERP" : "the SERP is fragmented")
        return (.workable, "\(reasons.joined(separator: ", ")). This is a Search-result summary, not a demand or profitability assessment.")
    }

    private static func avg(_ nums: [Double]) -> Double? {
        guard !nums.isEmpty else { return nil }
        return nums.reduce(0, +) / Double(nums.count)
    }

    private static func median(_ nums: [Double]) -> Double? {
        guard !nums.isEmpty else { return nil }
        let sorted = nums.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    private static func herfindahl(_ ratingCounts: [Double]) -> Double {
        let total = ratingCounts.reduce(0, +)
        guard total > 0 else { return 0 }
        return ratingCounts.reduce(0) { acc, n in acc + pow(n / total, 2) }
    }

    private static func formatCount(_ n: Double) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", n / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fk", n / 1_000) }
        return "\(Int(n.rounded()))"
    }
}
