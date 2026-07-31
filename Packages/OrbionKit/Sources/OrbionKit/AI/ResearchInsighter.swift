//
//  ResearchInsighter.swift
//  Orbion
//
//  After the deterministic Research analyzer produces a verdict + top 25,
//  Foundation Models reads the same data and writes:
//    - 5-8 long-tail keyword variants the user could realistically rank for
//    - A 2-3 sentence positioning angle (what the top 10 isn't covering)
//
//  Designed to make the Research view actionable instead of stopping at
//  a categorical market judgment.
//

import Foundation

public struct ResearchInsight: Sendable {
    public struct Variant: Hashable, Sendable {
        public let keyword: String
        public let rationale: String
    }

    public let positioningAngle: String
    public let variants: [Variant]
}

@MainActor
public enum ResearchInsighter {
    public enum InsighterError: Error, LocalizedError {
        case unavailable(reason: String)
        case generationFailed(String)

        public var errorDescription: String? {
            switch self {
            case .unavailable(let r): return "Apple Intelligence isn't available: \(r)"
            case .generationFailed(let m): return m
            }
        }
    }

    public static func generate(for analysis: KeywordResearchResult) async throws -> ResearchInsight {
        guard #available(macOS 26, *) else {
            throw InsighterError.unavailable(reason: "Requires macOS 26.")
        }
        #if canImport(FoundationModels)
        let prompt = buildPrompt(for: analysis)
        do {
            let fm = try await FoundationModelsClient.shared.researchInsights(prompt: prompt)
            let variants = fm.longTailVariants.compactMap { v -> ResearchInsight.Variant? in
                let kw = v.keyword.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !kw.isEmpty, kw != analysis.keyword.lowercased() else { return nil }
                return ResearchInsight.Variant(keyword: kw, rationale: v.rationale)
            }
            return ResearchInsight(
                positioningAngle: fm.positioningAngle.trimmingCharacters(in: .whitespacesAndNewlines),
                variants: variants
            )
        } catch {
            throw InsighterError.generationFailed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
        #else
        throw InsighterError.unavailable(reason: "FoundationModels framework not present.")
        #endif
    }

    private static func buildPrompt(for analysis: KeywordResearchResult) -> String {
        var lines: [String] = []
        lines.append("You are an App Store Optimization advisor for indie developers.")
        lines.append("")
        lines.append("Keyword: \"\(analysis.keyword)\"")
        lines.append("Country: \(analysis.country.uppercased())")
        lines.append("Verdict: \(analysis.verdict.displayName) - \(analysis.verdictReason)")
        lines.append("Difficulty: \(Int((analysis.scores.difficulty * 100).rounded()))%")
        lines.append("Competitor weakness: \(Int((analysis.scores.competitorWeakness * 100).rounded()))%")
        if let avg = analysis.stats.top10AvgRatingCount {
            lines.append("Top-10 average ratings: \(Int(avg.rounded()))")
        }
        lines.append("Title-match ratio in top 10: \(Int((analysis.stats.top10TitleMatchRatio * 100).rounded()))%")
        lines.append("")
        lines.append("Top 25 observed Apple Search response (position | name | developer | rating count | exact title match):")
        for row in analysis.top {
            let rating = row.ratingCount.map { "\($0)" } ?? "-"
            lines.append("#\(row.rank) | \(row.name) | \(row.developer ?? "-") | \(rating) | \(row.titleMatchesKeyword ? "yes" : "no")")
        }
        lines.append("")
        lines.append("Tasks:")
        lines.append("1. positioningAngle (2-3 sentences): identify what the top 10 is NOT doing. Be specific. Reference actual app names. Skip platitudes ('focus on differentiation'). Example tone: 'Top 5 are all sleep-focused. None target short 5-min commute sessions or focus-mode users.'")
        lines.append("2. longTailVariants (5-8 items): keywords worth investigating from this Search response. Each must be 2-5 words, distinct from \"\(analysis.keyword)\". Do not claim demand, market size, or future ranking. For each, give one short rationale referencing the response (e.g., 'First 10 results have zero Apple Watch first-party apps').")
        lines.append("")
        lines.append("Avoid: generic advice, vague rationales, variants that just add 'app' or 'free' to the original.")
        return lines.joined(separator: "\n")
    }
}
