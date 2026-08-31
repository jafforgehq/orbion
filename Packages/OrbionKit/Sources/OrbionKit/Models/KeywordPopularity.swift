import Foundation
import SwiftData

public enum PopularityProvider: String, Codable, CaseIterable, Sendable {
    case serpCompetitionSignal = "orbion_serp_competition_signal"
    /// Apple's own relative search-popularity index (1-100) from the Apple Ads
    /// Platform API's search-term popularity report, fetched with the user's
    /// own credentials. Relative popularity, not search volume; terms outside
    /// Apple's coverage have no sample at all.
    case appleAdsPopularity = "apple_ads_search_popularity"

    public var displayName: String {
        switch self {
        case .serpCompetitionSignal: return "SERP Competition Signal"
        case .appleAdsPopularity: return "Apple Ads Popularity"
        }
    }

    public var shortBadge: String {
        switch self {
        case .serpCompetitionSignal: return "SERP"
        case .appleAdsPopularity: return "ADS"
        }
    }
}

@Model
public final class KeywordPopularity {
    @Attribute(.unique) public var id: UUID
    public var keyword: String
    public var country: String
    public var popularityScore: Int
    public var bidLow: Decimal?
    public var bidHigh: Decimal?
    public var fetchedAt: Date
    public var providerRaw: String
    /// The period the source data describes, when it differs from `fetchedAt`.
    /// Apple Ads popularity is a monthly report, so this holds "YYYY-MM" -
    /// showing `fetchedAt` alone would present month-old data as fresh.
    public var sourcePeriod: String?

    public var trackedKeyword: TrackedKeyword?

    public var provider: PopularityProvider {
        get {
            // Keep existing local history readable after the public label was
            // corrected. It was never Apple demand or search-volume data.
            if providerRaw == "orbion_demand_index" { return .serpCompetitionSignal }
            return PopularityProvider(rawValue: providerRaw) ?? .serpCompetitionSignal
        }
        set { providerRaw = newValue.rawValue }
    }

    public init(
        id: UUID = UUID(),
        keyword: String,
        country: String,
        popularityScore: Int,
        bidLow: Decimal? = nil,
        bidHigh: Decimal? = nil,
        fetchedAt: Date = .now,
        provider: PopularityProvider = .serpCompetitionSignal,
        sourcePeriod: String? = nil,
        trackedKeyword: TrackedKeyword? = nil
    ) {
        self.id = id
        self.keyword = keyword
        self.country = country
        self.popularityScore = popularityScore
        self.bidLow = bidLow
        self.bidHigh = bidHigh
        self.fetchedAt = fetchedAt
        self.providerRaw = provider.rawValue
        self.sourcePeriod = sourcePeriod
        self.trackedKeyword = trackedKeyword
    }
}
