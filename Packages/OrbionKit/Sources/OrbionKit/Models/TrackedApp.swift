import Foundation
import SwiftData

public enum AppOwnershipStatus: String, Codable, CaseIterable, Sendable {
    case unverified
    case userConfirmed = "user_confirmed"
    case appStoreConnectVerified = "app_store_connect_verified"

    public var permitsReviewCollection: Bool { self != .unverified }

    public var displayName: String {
        switch self {
        case .unverified: "Not confirmed"
        case .userConfirmed: "Confirmed by you"
        case .appStoreConnectVerified: "Verified with App Store Connect"
        }
    }
}

@Model
public final class TrackedApp {
    @Attribute(.unique) public var id: UUID
    public var appStoreId: String
    public var bundleId: String?
    public var name: String
    public var developerName: String?
    public var developerId: String?
    public var appStoreUrl: URL?
    public var iconUrl: URL?
    public var primaryGenre: String?
    public var secondaryGenre: String?
    public var price: Decimal?
    public var currency: String?
    public var averageRating: Decimal?
    public var ratingCount: Int?
    public var version: String?
    public var country: String
    public var ownershipStatusRaw: String = AppOwnershipStatus.unverified.rawValue
    public var rawJSON: Data?
    public var createdAt: Date
    public var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \TrackedKeyword.app)
    public var trackedKeywords: [TrackedKeyword] = []

    @Relationship(deleteRule: .cascade, inverse: \Competitor.app)
    public var competitors: [Competitor] = []

    @Relationship(deleteRule: .cascade, inverse: \AppMetadataSnapshot.app)
    public var metadataSnapshots: [AppMetadataSnapshot] = []

    @Relationship(deleteRule: .cascade, inverse: \WeeklyASOReport.app)
    public var weeklyReports: [WeeklyASOReport] = []

    @Relationship(deleteRule: .cascade, inverse: \ReviewTheme.app)
    public var reviewThemes: [ReviewTheme] = []

    /// Convenience back-reference. Rankings are cascade-deleted via TrackedKeyword.rankings;
    /// keeping this as `.nullify` avoids a second cascade path that confuses
    /// SwiftData's batch-delete (mandatory-inverse constraint trigger).
    @Relationship(deleteRule: .nullify, inverse: \KeywordRanking.app)
    public var rankings: [KeywordRanking] = []

    @Relationship(deleteRule: .cascade, inverse: \Review.app)
    public var reviews: [Review] = []

    @Relationship(deleteRule: .cascade, inverse: \PendingMetadataChange.app)
    public var pendingChanges: [PendingMetadataChange] = []

    public var ownershipStatus: AppOwnershipStatus {
        get { AppOwnershipStatus(rawValue: ownershipStatusRaw) ?? .unverified }
        set { ownershipStatusRaw = newValue.rawValue }
    }

    public init(
        id: UUID = UUID(),
        appStoreId: String,
        bundleId: String? = nil,
        name: String,
        developerName: String? = nil,
        developerId: String? = nil,
        appStoreUrl: URL? = nil,
        iconUrl: URL? = nil,
        primaryGenre: String? = nil,
        secondaryGenre: String? = nil,
        price: Decimal? = nil,
        currency: String? = nil,
        averageRating: Decimal? = nil,
        ratingCount: Int? = nil,
        version: String? = nil,
        country: String,
        ownershipStatus: AppOwnershipStatus = .unverified,
        rawJSON: Data? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.appStoreId = appStoreId
        self.bundleId = bundleId
        self.name = name
        self.developerName = developerName
        self.developerId = developerId
        self.appStoreUrl = appStoreUrl
        self.iconUrl = iconUrl
        self.primaryGenre = primaryGenre
        self.secondaryGenre = secondaryGenre
        self.price = price
        self.currency = currency
        self.averageRating = averageRating
        self.ratingCount = ratingCount
        self.version = version
        self.country = country
        self.ownershipStatusRaw = ownershipStatus.rawValue
        self.rawJSON = rawJSON
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Weekly plan eligibility

public struct WeeklyPlanEligibility {
    public let canGenerate: Bool
    /// Human-readable list of what's missing. Empty when canGenerate == true.
    public let missing: [String]

    public var reason: String {
        if missing.isEmpty { return "Ready to generate." }
        return "Need: " + missing.joined(separator: ", ") + "."
    }
}

extension TrackedApp {
    /// Single source of truth for whether a weekly plan can be generated for
    /// this app. Used by both the WeeklyPlan tab's eligibility text and the
    /// Overview tab's quick-action button (so the button doesn't post a
    /// notification that nothing can act on).
    public var weeklyPlanEligibility: WeeklyPlanEligibility {
        let activeKeywords = trackedKeywords.filter { $0.status == .active }.count
        let activeCompetitors = competitors.filter { $0.status == .active }.count
        let rankingDays = Set(rankings.map { Calendar.current.startOfDay(for: $0.checkedAt) }).count
        var missing: [String] = []
        if activeKeywords < 3 { missing.append("at least 3 active keywords (have \(activeKeywords))") }
        if rankingDays < 2 { missing.append("2 days of observed-position data (have \(rankingDays))") }
        if activeCompetitors < 3 { missing.append("3 competitors (have \(activeCompetitors))") }
        return WeeklyPlanEligibility(canGenerate: missing.isEmpty, missing: missing)
    }
}
