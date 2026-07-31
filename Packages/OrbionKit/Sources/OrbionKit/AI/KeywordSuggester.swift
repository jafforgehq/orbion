//
//  KeywordSuggester.swift
//  Orbion
//
//  Suggests seed keywords for a newly-imported app. v1 uses heuristic extraction
//  from name/subtitle/description/category. Phase 5 swaps in Foundation Models
//  on-device generation via the same `suggest` API.
//

import Foundation

public struct KeywordSuggestion: Sendable {
    public enum Intent: String, Sendable {
        case category, useCase, feature, branded, competitor
    }
    public let keyword: String
    public let intent: Intent
    public let relevance: Double   // 0..1
    public let reason: String
}

public enum KeywordSuggester {
    /// FM-first suggester. Tries Foundation Models on-device generation; falls
    /// back to the deterministic heuristic when FM is unavailable or fails.
    /// Heuristic produces noisy bigrams from the description ("extensive
    /// library", "explore extensive"); FM produces real category/use-case/
    /// feature/branded keywords with rationale.
    @MainActor
    public static func suggestPreferringFM(forApp app: TrackedApp) async -> [KeywordSuggestion] {
        if let fm = await tryFoundationModels(forApp: app), !fm.isEmpty {
            return fm
        }
        return suggest(forApp: app)
    }

    @MainActor
    private static func tryFoundationModels(forApp app: TrackedApp) async -> [KeywordSuggestion]? {
        guard #available(macOS 26, *) else { return nil }
        #if canImport(FoundationModels)
        let prompt = buildFMPrompt(forApp: app)
        do {
            let result = try await FoundationModelsClient.shared.suggestKeywords(prompt: prompt)
            return result.suggestions.compactMap { fm -> KeywordSuggestion? in
                let lower = fm.keyword.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !lower.isEmpty, lower.count <= 50 else { return nil }
                return KeywordSuggestion(
                    keyword: lower,
                    intent: parseIntent(fm.intent),
                    relevance: max(0, min(1, fm.relevance)),
                    reason: fm.reason
                )
            }
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    private static func parseIntent(_ raw: String) -> KeywordSuggestion.Intent {
        switch raw.lowercased() {
        case "category": return .category
        case "use_case", "usecase", "use-case": return .useCase
        case "feature": return .feature
        case "branded", "brand": return .branded
        case "competitor": return .competitor
        default: return .feature
        }
    }

    private static func buildFMPrompt(forApp app: TrackedApp) -> String {
        let snapshot = app.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }.first
        let description = String((snapshot?.appDescription ?? "").prefix(1200))
        var lines: [String] = []
        lines.append("You are seeding keyword candidates for App Store Optimization (ASO).")
        lines.append("App: \(app.name)")
        if let genre = app.primaryGenre { lines.append("Primary category: \(genre)") }
        if let secondary = app.secondaryGenre { lines.append("Secondary category: \(secondary)") }
        lines.append("Country: \(app.country.uppercased())")
        if !description.isEmpty {
            lines.append("")
            lines.append("Description:")
            lines.append(description)
        }
        lines.append("")
        lines.append("Generate 12-20 lowercase keyword candidates a user would type into App Store search. Mix intents: category, use_case, feature, branded, competitor. Avoid generic adjectives ('amazing', 'great'). Keep each keyword 1-4 words. Score relevance 0..1 where 1.0 = exact-match brand/category and 0.3 = long-tail.")
        return lines.joined(separator: "\n")
    }

    /// Returns 6-12 seed suggestions derived from the app's metadata. Inserted as
    /// paused keywords so the user can review and activate.
    public static func suggest(forApp app: TrackedApp) -> [KeywordSuggestion] {
        var out: [KeywordSuggestion] = []

        // Category-based.
        if let genre = app.primaryGenre {
            let lower = genre.lowercased()
            out.append(.init(keyword: lower, intent: .category, relevance: 0.7, reason: "Primary App Store category."))
            out.append(.init(keyword: "best \(lower) app", intent: .category, relevance: 0.5, reason: "Common long-tail variant."))
        }
        if let secondary = app.secondaryGenre {
            out.append(.init(keyword: secondary.lowercased(), intent: .category, relevance: 0.5, reason: "Secondary category."))
        }

        // Title-derived.
        let nameTokens = tokens(from: app.name).filter { $0.count >= 3 }
        for token in nameTokens.prefix(3) {
            out.append(.init(keyword: token, intent: .branded, relevance: 0.9, reason: "Pulled from app title."))
        }

        // Pair the first title token with the genre as a use-case combo.
        if let firstToken = nameTokens.first, let genre = app.primaryGenre {
            out.append(.init(
                keyword: "\(firstToken) \(genre.lowercased())",
                intent: .useCase,
                relevance: 0.6,
                reason: "Title token combined with category."
            ))
        }

        // Description-derived: pull noun-phrase-like 2-grams from first 400 chars.
        if let desc = (app.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }.first?.appDescription) {
            let bigrams = extractBigrams(from: String(desc.prefix(400)))
            for bigram in bigrams.prefix(4) {
                out.append(.init(keyword: bigram, intent: .feature, relevance: 0.4, reason: "Phrase from description."))
            }
        }

        // Dedupe and trim.
        var seen = Set<String>()
        return out.filter { sugg in
            let key = sugg.keyword.lowercased()
            if seen.contains(key) { return false }
            seen.insert(key)
            return true
        }
        .prefix(12)
        .map { $0 }
    }

    private static func tokens(from text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !stopwords.contains($0) }
    }

    private static func extractBigrams(from text: String) -> [String] {
        let words = tokens(from: text).filter { $0.count >= 4 }
        var bigrams: [String] = []
        for i in 0..<max(0, words.count - 1) {
            let phrase = "\(words[i]) \(words[i + 1])"
            if !stopwords.contains(words[i]) && !stopwords.contains(words[i + 1]) {
                bigrams.append(phrase)
            }
        }
        return bigrams
    }

    private static let stopwords: Set<String> = [
        "the", "and", "for", "with", "from", "that", "this", "your", "you", "are", "any",
        "app", "apps", "all", "our", "out", "use", "using", "make", "made", "every",
        "more", "most", "into", "over", "very", "much", "about", "other", "their",
        "what", "when", "while", "than", "such", "just", "also", "some", "have", "has",
    ]
}
