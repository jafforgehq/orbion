import Foundation
import SwiftData

enum CompetitorStatus: String, Codable, CaseIterable {
    case active
    case ignored
}

@Model
final class Competitor {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var country: String
    var name: String?
    var developerName: String?
    var iconUrl: URL?
    var competitorScore: Decimal
    var statusRaw: String
    var primaryGenre: String?
    var ratingCount: Int?
    var rawJSON: Data?
    var createdAt: Date
    var updatedAt: Date

    var app: TrackedApp?

    // Competitors share children (overlaps, snapshots, themes, reviews) with
    // TrackedApp. Each child row references at most one of these parents, but
    // SwiftData's batch-delete optimizer can't reason about that and
    // constraint-triggers on duplicate cascade paths. Keep TrackedApp / the
    // tracked-keyword side as the cascade owner; nullify here.
    @Relationship(deleteRule: .nullify, inverse: \CompetitorKeywordOverlap.competitor)
    var overlaps: [CompetitorKeywordOverlap] = []

    @Relationship(deleteRule: .nullify, inverse: \AppMetadataSnapshot.competitor)
    var metadataSnapshots: [AppMetadataSnapshot] = []

    @Relationship(deleteRule: .nullify, inverse: \ReviewTheme.competitor)
    var reviewThemes: [ReviewTheme] = []

    @Relationship(deleteRule: .nullify, inverse: \Review.competitor)
    var reviews: [Review] = []

    var status: CompetitorStatus {
        get { CompetitorStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        externalAppStoreId: String,
        country: String,
        name: String? = nil,
        developerName: String? = nil,
        iconUrl: URL? = nil,
        competitorScore: Decimal = 0,
        status: CompetitorStatus = .active,
        primaryGenre: String? = nil,
        ratingCount: Int? = nil,
        rawJSON: Data? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        app: TrackedApp? = nil
    ) {
        self.id = id
        self.externalAppStoreId = externalAppStoreId
        self.country = country
        self.name = name
        self.developerName = developerName
        self.iconUrl = iconUrl
        self.competitorScore = competitorScore
        self.statusRaw = status.rawValue
        self.primaryGenre = primaryGenre
        self.ratingCount = ratingCount
        self.rawJSON = rawJSON
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.app = app
    }
}

@Model
final class CompetitorKeywordOverlap {
    @Attribute(.unique) var id: UUID
    var latestPosition: Int
    var bestPosition: Int
    var appearancesCount: Int
    var lastSeenAt: Date

    var competitor: Competitor?
    var trackedKeyword: TrackedKeyword?

    init(
        id: UUID = UUID(),
        latestPosition: Int,
        bestPosition: Int,
        appearancesCount: Int = 1,
        lastSeenAt: Date = .now,
        competitor: Competitor? = nil,
        trackedKeyword: TrackedKeyword? = nil
    ) {
        self.id = id
        self.latestPosition = latestPosition
        self.bestPosition = bestPosition
        self.appearancesCount = appearancesCount
        self.lastSeenAt = lastSeenAt
        self.competitor = competitor
        self.trackedKeyword = trackedKeyword
    }
}
