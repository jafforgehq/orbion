import Foundation
import SwiftData

public enum PopularityProvider: String, Codable, CaseIterable, Sendable {
    case serpCompetitionSignal = "orbion_serp_competition_signal"

    public var displayName: String {
        switch self {
        case .serpCompetitionSignal: return "SERP Competition Signal"
        }
    }

    public var shortBadge: String {
        switch self {
        case .serpCompetitionSignal: return "SERP"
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
        self.trackedKeyword = trackedKeyword
    }
}
