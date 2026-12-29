//
//  KeywordGapAnalyzer.swift
//  Orbion
//
//  Surfaces keywords that multiple competitors target in their App Store
//  listings (title + subtitle + first 200 chars of description) but the user
//  is not currently tracking. Pure data analysis over existing metadata
//  snapshots - no API calls.
//

import Foundation

public struct KeywordGapCandidate: Identifiable, Sendable {
    public let id = UUID()
    /// 1- or 2-word phrase, lowercased.
    public let keyword: String
    /// How many distinct competitors mentioned this keyword in their listing.
    public let competitorMentionCount: Int
    /// Sample of the competitors who mention it (up to 3 names).
    public let mentionedBy: [String]
    /// Highest-priority position that competitor reaches for any tracked keyword
    /// - used as a soft signal of "this competitor is winning, take notes."
    public let topCompetitorScore: Double
    /// Soft indicator of confidence; the gap is real if multiple strong
    /// competitors agree on a keyword the user doesn't track.
    public var confidence: Confidence {
        switch (competitorMentionCount, topCompetitorScore) {
        case (let n, let s) where n >= 4 || s >= 30: .high
        case (let n, _) where n >= 2: .medium
        default: .low
        }
    }

    public enum Confidence: String { case high, medium, low }
}

public enum KeywordGapAnalyzer {
    /// Cap result count - the UI is only useful when the list is actionable.
    private static let maxCandidates = 100
    /// Only the top-N competitors by score feed the analyzer. Long-tail
    /// competitors mostly contribute noise and they balloon the phrase set.
    private static let maxCompetitorsToAnalyze = 30
    /// Require ≥N competitors to share a phrase before it counts as a gap.
    private static let minMentionCount = 3

    public static func analyze(app: TrackedApp) -> [KeywordGapCandidate] {
        let allActive = app.competitors.filter { $0.status == .active && $0.country == app.country }
        guard !allActive.isEmpty else { return [] }
        // Limit to top-N by score so a flood of low-signal SERP competitors
        // doesn't dominate the analysis.
        let competitors = allActive
            .sorted { (NSDecimalNumber(decimal: $0.competitorScore).doubleValue) > (NSDecimalNumber(decimal: $1.competitorScore).doubleValue) }
            .prefix(maxCompetitorsToAnalyze)

        let trackedKeywords = Set(
            app.trackedKeywords
                .filter { $0.status != .deleted && $0.country == app.country }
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

        // Build candidates that ≥minMentionCount competitors agree on.
        var candidates: [KeywordGapCandidate] = []
        for (phrase, owners) in phraseOwners where owners.count >= minMentionCount {
            let topScore = owners.compactMap { competitorScores[$0] }.max() ?? 0
            candidates.append(KeywordGapCandidate(
                keyword: phrase,
                competitorMentionCount: owners.count,
                mentionedBy: phraseSampleNames[phrase] ?? [],
                topCompetitorScore: topScore
            ))
        }

        // Sort: highest mention count first, break ties by competitor score.
        let sorted = candidates.sorted {
            if $0.competitorMentionCount != $1.competitorMentionCount {
                return $0.competitorMentionCount > $1.competitorMentionCount
            }
            return $0.topCompetitorScore > $1.topCompetitorScore
        }
        return Array(sorted.prefix(maxCandidates))
    }

    // MARK: - Tokenization

    /// Returns 2-grams from the input text. 1-grams are too noisy to be useful
    /// gap candidates - common verbs/adjectives like "amazing", "reach",
    /// "celebrate" overlap across many app listings without indicating real
    /// keyword opportunities. Bigrams encode intent ("anywhere anytime",
    /// "offline player") and surface targetable phrases.
    private static func candidatePhrases(from text: String) -> Set<String> {
        let words = tokens(from: text).filter { isAcceptableToken($0) }
        var phrases = Set<String>()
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
        "app", "apps", "all", "our", "out", "use", "using", "used", "make", "made", "every",
        "more", "most", "into", "over", "very", "much", "about", "other", "their", "them",
        "what", "when", "while", "than", "such", "just", "also", "some", "have", "has", "had",
        "best", "free", "easy", "simple", "today", "still", "these", "those", "they",
        "first", "perfect", "great", "ever", "never", "always", "would", "could",
        "should", "really", "things", "thing", "like", "well", "find", "help", "want", "need",
        "anything", "everything", "something", "available", "right", "around",
        "amazing", "awesome", "love", "loved", "loves", "incredible", "fantastic",
        "celebrate", "celebrating", "visuals", "understand", "understanding", "reach",
        "which", "where", "here", "there", "down", "without", "within", "across",
        "good", "better", "fast", "faster", "fastest", "quick", "quickly", "quickest",
        "smart", "smarter", "smartest", "easier", "easiest", "powerful", "powerfully",
        "feature", "features", "premium", "advanced", "modern", "design", "designed",
        "experience", "experiences", "support", "supports", "supported",
        "music", "song", "songs", "audio", "video", "image", "images", "photo", "photos",
        "lets", "let's", "able", "many", "only", "even", "now", "new", "newest",
    ]
}
