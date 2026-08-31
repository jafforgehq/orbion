//
//  AppleAdsPopularityTable.swift
//  OrbionKit
//
//  Pure matching layer between Apple's search-term popularity report and
//  Orbion's tracked keywords.
//
//  The report is a fixed table Apple assembles (top eligible terms per country
//  and genre); you cannot ask it about an arbitrary keyword. So Orbion fetches
//  the storefront's table and looks tracked keywords up in it. A keyword with
//  no row is *below Apple's coverage* - that is reported as absence, never
//  estimated or interpolated.
//

import Foundation

public struct AppleAdsPopularityTable: Sendable {
    /// Best observation for one search term across all genres.
    public struct Entry: Sendable, Equatable {
        /// Apple's overall popularity within the country, 1-100.
        public let searchPopularity1to100: Int
        /// Best (lowest) in-genre rank seen for the term, when provided.
        public let bestRankInGenre: Int?
        /// The genre the best rank came from.
        public let bestGenre: String?
        /// Report month ("YYYY-MM") the entry came from, when provided.
        public let month: String?
    }

    private let entries: [String: Entry]

    /// Builds a lookup table from raw report rows. The same term appears once
    /// per genre it is eligible in; the overall 1-100 score is country-wide,
    /// so rows are collapsed per term, keeping the maximum score seen and the
    /// best in-genre rank. Rows without the overall score are skipped - the
    /// table only ever answers with Apple's own numbers.
    public init(rows: [AppleAdsPopularityRow]) {
        var collapsed: [String: Entry] = [:]
        for row in rows {
            guard let score = row.searchPopularity1to100 else { continue }
            let key = Self.normalize(row.searchTerm)
            guard !key.isEmpty else { continue }
            let existing = collapsed[key]
            let rankImproves: Bool = {
                guard let rank = row.rankInGenre else { return false }
                guard let existingRank = existing?.bestRankInGenre else { return true }
                return rank < existingRank
            }()
            let best = Entry(
                searchPopularity1to100: max(score, existing?.searchPopularity1to100 ?? 0),
                bestRankInGenre: rankImproves ? row.rankInGenre : existing?.bestRankInGenre,
                bestGenre: rankImproves ? row.genre : existing?.bestGenre,
                month: row.month ?? existing?.month
            )
            collapsed[key] = best
        }
        entries = collapsed
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var count: Int { entries.count }

    /// Looks a keyword up the same way TrackedKeyword normalizes its text.
    public func entry(forKeyword keyword: String) -> Entry? {
        entries[Self.normalize(keyword)]
    }

    /// Lowercase, trim, and collapse internal whitespace so "Habit  Tracker "
    /// and "habit tracker" hit the same row.
    public static func normalize(_ term: String) -> String {
        term.lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}
