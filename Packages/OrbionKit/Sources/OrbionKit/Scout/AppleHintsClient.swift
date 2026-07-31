//
//  AppleHintsClient.swift
//  OrbionKit
//
//  Reads the App Store's own search suggestions, per storefront.
//
//  WHAT THIS IS
//  Terms Apple surfaces in App Store search autocomplete. Suggestions differ by
//  storefront — searching "budget" returns "budget planner" in the UK and
//  "budget e finanze" in Italy — which makes it the only grounded expansion
//  signal available without paid data.
//
//  WHAT THIS IS NOT
//  It is not search volume. Apple returns an *ordered list*, not counts, so the
//  honest reading is ordinal ("Apple suggests this term, ranked 3rd") and never
//  cardinal ("N searches per month"). Nothing downstream may present it as
//  volume. See DiscoveryScorer for how the ordinal signal is used.
//
//  STABILITY
//  This endpoint is undocumented and carries no compatibility promise. It is
//  therefore treated as an accelerant, never a dependency: every failure mode
//  (unknown storefront, HTTP error, malformed plist, empty array) returns an
//  empty result, and KeywordExpander falls back to mining n-grams out of SERP
//  titles, which uses only endpoints Orbion already relies on.
//

import Foundation

public struct AppleHintSuggestion: Codable, Hashable, Sendable {
    public let term: String
    /// 0-based position in Apple's ordering. Lower is more prominent.
    public let rank: Int

    public init(term: String, rank: Int) {
        self.term = term
        self.rank = rank
    }
}

public struct AppleHintsClient: Sendable {
    public static let shared = AppleHintsClient()

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Storefront identifiers for the `X-Apple-Store-Front` header.
    ///
    /// Every entry here was verified against the live endpoint. Countries Orbion
    /// supports but that are absent from this map simply return no hints and fall
    /// back to n-gram expansion — a wrong ID would silently return another
    /// market's suggestions, which is worse than returning nothing.
    public static let storefronts: [String: Int] = [
        "us": 143441, "gb": 143444, "ca": 143455, "au": 143460,
        "de": 143443, "fr": 143442, "es": 143454, "it": 143450,
        "jp": 143462, "kr": 143466, "br": 143503, "in": 143467,
    ]

    public static func supports(country: String) -> Bool {
        storefronts[country.lowercased()] != nil
    }

    /// Suggestions for `term` in `country`. Empty when unavailable — never throws
    /// for an expected failure, because callers must degrade rather than abort.
    public func hints(for term: String, country: String) async -> [AppleHintSuggestion] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let storefront = Self.storefronts[country.lowercased()],
              var components = URLComponents(
                string: "https://search.itunes.apple.com/WebObjects/MZSearchHints.woa/wa/hints")
        else { return [] }

        components.queryItems = [
            URLQueryItem(name: "clientApplication", value: "Software"),
            URLQueryItem(name: "term", value: trimmed),
        ]
        guard let url = components.url else { return [] }

        var request = URLRequest(url: url)
        // Without this header the endpoint answers 200 with an empty hints array.
        request.setValue("\(storefront)-1,29", forHTTPHeaderField: "X-Apple-Store-Front")
        request.setValue("iTunes/12.9 (Macintosh)", forHTTPHeaderField: "User-Agent")

        do {
            try await AppleRateLimiter.shared.acquire(.search)
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return []
            }
            return Self.parse(plist: data, excluding: trimmed)
        } catch is CancellationError {
            return []
        } catch {
            return []
        }
    }

    /// Parse the plist payload. Exposed for tests so parsing is verified against
    /// a real captured response rather than only end-to-end.
    public static func parse(plist data: Data, excluding seed: String? = nil) -> [AppleHintSuggestion] {
        guard let root = try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil) as? [String: Any],
              let raw = root["hints"] as? [[String: Any]]
        else { return [] }

        let seedKey = seed?.lowercased().trimmingCharacters(in: .whitespaces)
        var seen = Set<String>()
        var out: [AppleHintSuggestion] = []

        for entry in raw {
            guard let term = entry["term"] as? String else { continue }
            let key = term.lowercased().trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, key != seedKey, seen.insert(key).inserted else { continue }
            out.append(AppleHintSuggestion(term: term, rank: out.count))
        }
        return out
    }
}
