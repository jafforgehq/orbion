import Foundation
import SwiftData

enum PopularityProvider: String, Codable, CaseIterable, Sendable {
    case serpCompetitionSignal = "orbion_serp_competition_signal"

    var displayName: String {
        switch self {
        case .serpCompetitionSignal: return "SERP Competition Signal"
        }
    }

    var shortBadge: String {
        switch self {
        case .serpCompetitionSignal: return "SERP"
        }
    }
}

@Model
final class KeywordPopularity {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var popularityScore: Int
    var bidLow: Decimal?
    var bidHigh: Decimal?
    var fetchedAt: Date
    var providerRaw: String

    var trackedKeyword: TrackedKeyword?

    var provider: PopularityProvider {
        get {
            // Keep existing local history readable after the public label was
            // corrected. It was never Apple demand or search-volume data.
            if providerRaw == "orbion_demand_index" { return .serpCompetitionSignal }
            return PopularityProvider(rawValue: providerRaw) ?? .serpCompetitionSignal
        }
        set { providerRaw = newValue.rawValue }
    }

    init(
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
