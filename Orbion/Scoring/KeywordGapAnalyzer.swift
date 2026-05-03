//
//  KeywordGapAnalyzer.swift
//  Orbion
//
//  Surfaces keywords that multiple competitors target in their App Store
//  listings (title + subtitle + first 200 chars of description) but the user
//  is not currently tracking. Pure data analysis over existing metadata
//  snapshots — no API calls.
//

import Foundation

struct KeywordGapCandidate: Identifiable, Sendable {
    let id = UUID()
    /// 1- or 2-word phrase, lowercased.
    let keyword: String
    /// How many distinct competitors mentioned this keyword in their listing.
    let competitorMentionCount: Int
    /// Sample of the competitors who mention it (up to 3 names).
    let mentionedBy: [String]
    /// Highest-priority position that competitor reaches for any tracked keyword
    /// — used as a soft signal of "this competitor is winning, take notes."
    let topCompetitorScore: Double
    /// Soft indicator of confidence; the gap is real if multiple strong
    /// competitors agree on a keyword the user doesn't track.
    var confidence: Confidence {
        switch (competitorMentionCount, topCompetitorScore) {
        case (let n, let s) where n >= 4 || s >= 30: .high
        case (let n, _) where n >= 2: .medium
        default: .low
        }
    }

    enum Confidence: String { case high, medium, low }
}

enum KeywordGapAnalyzer {
    static func analyze(app: TrackedApp) -> [KeywordGapCandidate] {
        let competitors = app.competitors.filter { $0.status == .active }
        guard !competitors.isEmpty else { return [] }

        let trackedKeywords = Set(
            app.trackedKeywords
                .filter { $0.status != .deleted }
                .map { $0.keyword.lowercased() }
        )
        let appNameTokens = Set(tokens(from: app.name))

        // For each competitor, pull their latest snapshot and tokenize.
        var phraseOwners: [String: Set<UUID>] = [:]
        var phraseSampleNames: [String: [String]] = [:]
        var competitorScores: [UUID: Double] = [:]

        for comp in competitors {
            guard let snapshot = comp.metadataSnapshots.sorted(by: { $0.fetchedAt > $1.fetchedAt }).first else { continue }
            let blob = [
                snapshot.name ?? "",
                snapshot.subtitle ?? "",
                String((snapshot.appDescription ?? "").prefix(240)),
            ].joined(separator: " ")
            let phrases = candidatePhrases(from: blob)

            competitorScores[comp.id] = NSDecimalNumber(decimal: comp.competitorScore).doubleValue
            for phrase in phrases {
                // Skip phrases the user already tracks or that are part of their own app name.
                if trackedKeywords.contains(phrase) { continue }
                if appNameTokens.contains(phrase) { continue }
                phraseOwners[phrase, default: []].insert(comp.id)
                if phraseSampleNames[phrase, default: []].count < 3 {
                    if let name = comp.name {
                        var current = phraseSampleNames[phrase, default: []]
                        if !current.contains(name) {
                            current.append(name)
                            phraseSampleNames[phrase] = current
                        }
                    }
                }
            }
        }

        // Build candidates that ≥2 competitors agree on.
        var candidates: [KeywordGapCandidate] = []
        for (phrase, owners) in phraseOwners where owners.count >= 2 {
            let topScore = owners.compactMap { competitorScores[$0] }.max() ?? 0
            candidates.append(KeywordGapCandidate(
                keyword: phrase,
                competitorMentionCount: owners.count,
                mentionedBy: phraseSampleNames[phrase] ?? [],
                topCompetitorScore: topScore
            ))
        }

        // Sort: highest mention count first, break ties by competitor score.
        return candidates.sorted {
            if $0.competitorMentionCount != $1.competitorMentionCount {
                return $0.competitorMentionCount > $1.competitorMentionCount
            }
            return $0.topCompetitorScore > $1.topCompetitorScore
        }
    }

    // MARK: - Tokenization

    /// Returns 1-grams and 2-grams from the input text, filtered to plausible
    /// keyword candidates (no stopwords, length ≥ 4 chars, no leading digits).
    private static func candidatePhrases(from text: String) -> Set<String> {
        let words = tokens(from: text).filter { isAcceptableToken($0) }
        var phrases = Set<String>()
        // 1-grams
        for word in words {
            phrases.insert(word)
        }
        // 2-grams
        for i in 0..<max(0, words.count - 1) {
            let bigram = "\(words[i]) \(words[i + 1])"
            phrases.insert(bigram)
        }
        return phrases
    }

    private static func tokens(from text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    private static func isAcceptableToken(_ token: String) -> Bool {
        guard token.count >= 4 else { return false }
        guard !token.first!.isNumber else { return false }
        return !stopwords.contains(token)
    }

    private static let stopwords: Set<String> = [
        "the", "and", "for", "with", "from", "that", "this", "your", "you", "are", "any",
        "app", "apps", "all", "our", "out", "use", "using", "make", "made", "every",
        "more", "most", "into", "over", "very", "much", "about", "other", "their",
        "what", "when", "while", "than", "such", "just", "also", "some", "have", "has",
        "best", "free", "easy", "simple", "today", "still", "still", "these", "those",
        "first", "every", "perfect", "great", "ever", "never", "always", "would", "could",
        "should", "really", "things", "like", "well", "find", "help", "want", "need",
        "anything", "everything", "something", "available", "right", "around",
    ]
}
