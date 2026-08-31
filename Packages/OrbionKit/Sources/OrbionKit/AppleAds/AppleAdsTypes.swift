//
//  AppleAdsTypes.swift
//  OrbionKit
//
//  Wire types for the Apple Ads Platform API (api.ads.apple.com, v1).
//
//  Only the Search Term Popularity insights endpoint is used. It returns
//  Apple's own relative search-popularity rankings - the same 1-100 index the
//  Apple Ads UI displays. It is a *relative* index, not search volume, and it
//  only covers terms Apple considers eligible (roughly the top 500 per country
//  and genre with ≥500 searches in the period). Keywords outside that coverage
//  simply have no row; Orbion reports them as "below Apple's coverage" rather
//  than estimating a value.
//

import Foundation

public enum AppleAdsError: Error, LocalizedError, Equatable {
    case notConfigured
    case jwt(message: String)
    case http(status: Int, message: String)
    case decoding(message: String)
    case network(message: String)
    case noAdAccount

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Apple Ads is not connected. Add your API credentials in Settings → Apple Ads."
        case .jwt(let m):
            return "Could not sign the Apple Ads client secret: \(m)"
        case .http(let status, let message):
            return "Apple Ads returned HTTP \(status): \(message)"
        case .decoding(let m):
            return "Could not decode the Apple Ads response: \(m)"
        case .network(let m):
            return "Network error talking to Apple Ads: \(m)"
        case .noAdAccount:
            return "The connected Apple Ads credentials have no accessible ad account."
        }
    }
}

// MARK: - Request

/// Body for `POST /v1/insights/apps/search-term-popularity/query`.
public struct AppleAdsPopularityRequest: Encodable, Sendable {
    public struct Filter: Encodable, Sendable {
        public let field: String
        public let `operator`: String
        public let value: [String]

        public init(field: String, operator op: String, value: [String]) {
            self.field = field
            self.operator = op
            self.value = value
        }
    }

    public struct TimeRange: Encodable, Sendable {
        public let start: String        // YYYY-MM-DD
        public let end: String          // YYYY-MM-DD
        public let granularity: String  // MONTHLY | WEEKLY_SUN_SAT

        public init(start: String, end: String, granularity: String = "MONTHLY") {
            self.start = start
            self.end = end
            self.granularity = granularity
        }
    }

    public struct Pagination: Encodable, Sendable {
        public let offset: Int
        public let pageSize: Int

        public init(offset: Int, pageSize: Int) {
            self.offset = offset
            self.pageSize = pageSize
        }
    }

    public let filters: [Filter]
    public let timeRange: TimeRange
    public let pagination: Pagination
    /// Metric columns to include. The row documentation states metric fields
    /// are "included only when requested via the request's `fields` array";
    /// the client retries without this property if the server rejects it.
    public let fields: [String]?

    public init(
        filters: [Filter],
        timeRange: TimeRange,
        pagination: Pagination,
        fields: [String]?
    ) {
        self.filters = filters
        self.timeRange = timeRange
        self.pagination = pagination
        self.fields = fields
    }
}

// MARK: - Response

/// One row of the search-term popularity report.
///
/// Dimension fields (`countryOrRegion`, `genre`, `searchTerm`, and the date)
/// are always present; metric fields are optional because they depend on the
/// request's `fields` array and on Apple's coverage.
public struct AppleAdsPopularityRow: Decodable, Sendable, Equatable {
    public let month: String?
    public let week: String?
    public let countryOrRegion: String
    public let genre: String
    public let searchTerm: String
    public let rankInGenre: Int?
    public let searchPopularityInGenre: Int?
    public let searchPopularity1to100: Int?
    public let searchPopularity1to5: Int?

    public init(
        month: String? = nil,
        week: String? = nil,
        countryOrRegion: String,
        genre: String,
        searchTerm: String,
        rankInGenre: Int? = nil,
        searchPopularityInGenre: Int? = nil,
        searchPopularity1to100: Int? = nil,
        searchPopularity1to5: Int? = nil
    ) {
        self.month = month
        self.week = week
        self.countryOrRegion = countryOrRegion
        self.genre = genre
        self.searchTerm = searchTerm
        self.rankInGenre = rankInGenre
        self.searchPopularityInGenre = searchPopularityInGenre
        self.searchPopularity1to100 = searchPopularity1to100
        self.searchPopularity1to5 = searchPopularity1to5
    }
}

public struct AppleAdsPopularityResponse: Decodable, Sendable {
    public struct ResultContainer: Decodable, Sendable {
        public let rows: [AppleAdsPopularityRow]?
    }

    public struct ResponsePagination: Decodable, Sendable {
        public let offset: Int?
        public let pageSize: Int?
        public let totalCount: Int?
    }

    public let result: ResultContainer?
    public let pagination: ResponsePagination?

    public var rows: [AppleAdsPopularityRow] { result?.rows ?? [] }
}

/// `GET /v1/acls` - one entry per ad account the token can access.
public struct AppleAdsAcl: Decodable, Sendable {
    public struct AdAccount: Decodable, Sendable {
        public let id: Int64
        public let name: String?
        public let orgId: Int64?
    }

    public let adAccount: AdAccount
    public let roles: [String]?
}

/// Apple Ads list responses arrive wrapped as `{"data": [...]}`.
struct AppleAdsListEnvelope<T: Decodable>: Decodable {
    let data: [T]?
}

// MARK: - Month window

public enum AppleAdsMonthWindow {
    /// The `monthsBack`-th complete calendar month before `now`, as an
    /// inclusive `YYYY-MM-DD` start/end pair in UTC. `monthsBack == 1` is the
    /// most recent complete month. Monthly reports appear some days after a
    /// month closes, so callers fall back one further month when a window
    /// returns no rows.
    public static func window(monthsBack: Int, now: Date = .now) -> (start: String, end: String)? {
        var calendar = Calendar(identifier: .gregorian)
        guard let utc = TimeZone(identifier: "UTC") else { return nil }
        calendar.timeZone = utc
        guard
            let currentMonthStart = calendar.dateInterval(of: .month, for: now)?.start,
            let start = calendar.date(byAdding: .month, value: -monthsBack, to: currentMonthStart),
            let nextStart = calendar.date(byAdding: .month, value: 1, to: start),
            let end = calendar.date(byAdding: .day, value: -1, to: nextStart)
        else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = utc
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return (formatter.string(from: start), formatter.string(from: end))
    }
}
