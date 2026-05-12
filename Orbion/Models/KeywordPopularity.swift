import Foundation
import SwiftData

enum PopularityProvider: String, Codable, CaseIterable, Sendable {
    case orbionDemandIndex = "orbion_demand_index"

    var displayName: String {
        switch self {
        case .orbionDemandIndex: return "Orbion Demand Index"
        }
    }

    var shortBadge: String {
        switch self {
        case .orbionDemandIndex: return "DI"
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
        get { PopularityProvider(rawValue: providerRaw) ?? .orbionDemandIndex }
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
        provider: PopularityProvider = .orbionDemandIndex,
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
