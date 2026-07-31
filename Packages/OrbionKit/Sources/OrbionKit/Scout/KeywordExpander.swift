//
//  KeywordExpander.swift
//  OrbionKit
//
//  Turns one seed keyword into a candidate set worth triaging.
//
//  Two grounded sources, deliberately no invented terms:
//
//   1. Apple's own search suggestions (AppleHintsClient) — real terms from the
//      storefront, but an undocumented endpoint.
//   2. N-grams mined from the titles of apps already ranking for the seed. These
//      are phrases real developers chose to target, and they come from the same
//      Search API call the triage stage needs anyway, so they cost nothing extra
//      and cannot go away.
//
//  (2) is the floor: if hints disappear tomorrow, expansion still works. Language
//  models are used later to *describe* opportunities, never to invent keywords —
//  a hallucinated keyword would poison every downstream metric.
//

import Foundation

public struct KeywordCandidate: Codable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable {
        case seed
        case appleHint
        case serpNGram
    }

    public let term: String
    public let source: Source
    /// Position in Apple's suggestion list, when that's where it came from.
    public let hintRank: Int?

    public init(term: String, source: Source, hintRank: Int? = nil) {
        self.term = term
        self.source = source
        self.hintRank = hintRank
    }
}

public enum KeywordExpander {

    /// Words too generic to be useful as a standalone candidate.
    static let stopWords: Set<String> = [
        "the", "and", "for", "with", "your", "you", "app", "apps", "free", "pro",
        "plus", "lite", "new", "best", "top", "all", "get", "now", "my", "our",
        "from", "that", "this", "into", "out", "über", "para", "con", "und",
    ]

    /// Mine 1–3 word phrases from ranking app titles.
    ///
    /// Only phrases appearing in at least `minOccurrences` distinct titles are
    /// kept: a phrase one app uses is that app's branding, while a phrase several
    /// independently chose is a category term.
    public static func nGrams(
        from results: [ItunesAppResult],
        seed: String,
        minOccurrences: Int = 2,
        limit: Int = 40
    ) -> [KeywordCandidate] {
        let seedKey = normalize(seed)
        var counts: [String: Int] = [:]

        for result in results {
            let tokens = tokenize(result.trackName)
            var seenInThisTitle = Set<String>()
            for size in 1...3 where tokens.count >= size {
                for start in 0...(tokens.count - size) {
                    let phrase = tokens[start..<(start + size)].joined(separator: " ")
                    guard isUsable(phrase: phrase, size: size, seedKey: seedKey) else { continue }
                    // Count each phrase once per title, so a title repeating a
                    // word doesn't look like independent corroboration.
                    if seenInThisTitle.insert(phrase).inserted {
                        counts[phrase, default: 0] += 1
                    }
                }
            }
        }

        return counts
            .filter { $0.value >= minOccurrences }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(limit)
            .map { KeywordCandidate(term: $0.key, source: .serpNGram) }
    }

    private static func isUsable(phrase: String, size: Int, seedKey: String) -> Bool {
        guard phrase != seedKey else { return false }
        let words = phrase.split(separator: " ").map(String.init)
        // A bare stop word is noise; a phrase merely containing one is fine
        // ("habit tracker for you" is bad, "budget planner" is good).
        if size == 1 && stopWords.contains(phrase) { return false }
        if let first = words.first, stopWords.contains(first) { return false }
        if let last = words.last, stopWords.contains(last) { return false }
        if phrase.count < 4 { return false }
        return true
    }

    private static func tokenize(_ title: String) -> [String] {
        title.lowercased()
            .replacingOccurrences(of: "[^a-z0-9à-ÿ ]", with: " ", options: .regularExpression)
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count > 1 }
    }

    static func normalize(_ s: String) -> String {
        s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Merge sources into a deduped candidate list, seed first.
    ///
    /// Apple hints outrank mined n-grams when both produce the same term: the
    /// hint carries an ordinal position that the n-gram doesn't.
    public static func merge(
        seed: String,
        hints: [AppleHintSuggestion],
        nGrams: [KeywordCandidate],
        limit: Int
    ) -> [KeywordCandidate] {
        var seen = Set<String>()
        var out: [KeywordCandidate] = []

        func append(_ candidate: KeywordCandidate) {
            let key = normalize(candidate.term)
            guard !key.isEmpty, seen.insert(key).inserted else { return }
            out.append(candidate)
        }

        append(KeywordCandidate(term: normalize(seed), source: .seed))
        for hint in hints {
            append(KeywordCandidate(term: normalize(hint.term),
                                    source: .appleHint, hintRank: hint.rank))
        }
        for gram in nGrams { append(gram) }

        return Array(out.prefix(limit))
    }
}
