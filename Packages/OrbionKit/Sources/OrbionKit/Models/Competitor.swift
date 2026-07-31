import Foundation
import SwiftData

public enum CompetitorStatus: String, Codable, CaseIterable {
    case active
    case ignored
}

@Model
public final class Competitor {
    @Attribute(.unique) public var id: UUID
    public var externalAppStoreId: String
    public var country: String
    public var name: String?
    public var developerName: String?
    public var iconUrl: URL?
    public var competitorScore: Decimal
    public var statusRaw: String
    public var primaryGenre: String?
    public var ratingCount: Int?
    public var rawJSON: Data?
    public var createdAt: Date
    public var updatedAt: Date

    public var app: TrackedApp?

    // Competitors share children (overlaps, snapshots, themes, reviews) with
    // TrackedApp. Each child row references at most one of these parents, but
    // SwiftData's batch-delete optimizer can't reason about that and
    // constraint-triggers on duplicate cascade paths. Keep TrackedApp / the
    // tracked-keyword side as the cascade owner; nullify here.
    @Relationship(deleteRule: .nullify, inverse: \CompetitorKeywordOverlap.competitor)
    public var overlaps: [CompetitorKeywordOverlap] = []

    @Relationship(deleteRule: .nullify, inverse: \AppMetadataSnapshot.competitor)
    public var metadataSnapshots: [AppMetadataSnapshot] = []

    @Relationship(deleteRule: .nullify, inverse: \ReviewTheme.competitor)
    public var reviewThemes: [ReviewTheme] = []

    @Relationship(deleteRule: .nullify, inverse: \Review.competitor)
    public var reviews: [Review] = []

    public var status: CompetitorStatus {
        get { CompetitorStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    public init(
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
public final class CompetitorKeywordOverlap {
    @Attribute(.unique) public var id: UUID
    public var latestPosition: Int
    public var bestPosition: Int
    public var appearancesCount: Int
    public var lastSeenAt: Date

    public var competitor: Competitor?
    public var trackedKeyword: TrackedKeyword?

    public init(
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
