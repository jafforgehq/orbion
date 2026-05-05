//
//  Models.swift
//  Orbion
//
//  SwiftData persistence layer. Ported from src/db/schema.ts.
//

import Foundation
import SwiftData

// MARK: - TrackedApp

@Model
final class TrackedApp {
    @Attribute(.unique) var id: UUID
    var appStoreId: String
    var bundleId: String?
    var name: String
    var developerName: String?
    var developerId: String?
    var appStoreUrl: URL?
    var iconUrl: URL?
    var primaryGenre: String?
    var secondaryGenre: String?
    var price: Decimal?
    var currency: String?
    var averageRating: Decimal?
    var ratingCount: Int?
    var version: String?
    var country: String
    var rawJSON: Data?
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \TrackedKeyword.app)
    var trackedKeywords: [TrackedKeyword] = []

    @Relationship(deleteRule: .cascade, inverse: \Competitor.app)
    var competitors: [Competitor] = []

    @Relationship(deleteRule: .cascade, inverse: \AppMetadataSnapshot.app)
    var metadataSnapshots: [AppMetadataSnapshot] = []

    @Relationship(deleteRule: .cascade, inverse: \WeeklyASOReport.app)
    var weeklyReports: [WeeklyASOReport] = []

    @Relationship(deleteRule: .cascade, inverse: \ReviewTheme.app)
    var reviewThemes: [ReviewTheme] = []

    /// Convenience back-reference. Rankings are cascade-deleted via TrackedKeyword.rankings;
    /// keeping this as `.nullify` avoids a second cascade path that confuses
    /// SwiftData's batch-delete (mandatory-inverse constraint trigger).
    @Relationship(deleteRule: .nullify, inverse: \KeywordRanking.app)
    var rankings: [KeywordRanking] = []

    @Relationship(deleteRule: .cascade, inverse: \Review.app)
    var reviews: [Review] = []

    @Relationship(deleteRule: .cascade, inverse: \PendingMetadataChange.app)
    var pendingChanges: [PendingMetadataChange] = []

    init(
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
        self.rawJSON = rawJSON
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - TrackedKeyword

enum KeywordStatus: String, Codable, CaseIterable {
    case active
    case paused
    case deleted
}

@Model
final class TrackedKeyword {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var statusRaw: String
    var addedManually: Bool
    var notes: String?
    var createdAt: Date
    var updatedAt: Date

    var app: TrackedApp?

    @Relationship(deleteRule: .cascade, inverse: \KeywordRanking.trackedKeyword)
    var rankings: [KeywordRanking] = []

    @Relationship(deleteRule: .nullify, inverse: \KeywordPopularity.trackedKeyword)
    var popularitySamples: [KeywordPopularity] = []

    @Relationship(deleteRule: .cascade, inverse: \CompetitorKeywordOverlap.trackedKeyword)
    var overlaps: [CompetitorKeywordOverlap] = []

    var status: KeywordStatus {
        get { KeywordStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        keyword: String,
        country: String,
        status: KeywordStatus = .active,
        addedManually: Bool = true,
        notes: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        app: TrackedApp? = nil
    ) {
        self.id = id
        self.keyword = keyword.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        self.country = country.lowercased()
        self.statusRaw = status.rawValue
        self.addedManually = addedManually
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.app = app
    }
}

// MARK: - KeywordRanking

@Model
final class KeywordRanking {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var position: Int?
    var isFound: Bool
    var resultLimit: Int
    var checkedAt: Date

    var trackedKeyword: TrackedKeyword?
    var app: TrackedApp?

    init(
        id: UUID = UUID(),
        keyword: String,
        country: String,
        position: Int?,
        isFound: Bool,
        resultLimit: Int = 200,
        checkedAt: Date = .now,
        trackedKeyword: TrackedKeyword? = nil,
        app: TrackedApp? = nil
    ) {
        self.id = id
        self.keyword = keyword
        self.country = country
        self.position = position
        self.isFound = isFound
        self.resultLimit = resultLimit
        self.checkedAt = checkedAt
        self.trackedKeyword = trackedKeyword
        self.app = app
    }
}

// MARK: - KeywordPopularity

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

// MARK: - SerpSnapshot + SerpResult

@Model
final class SerpSnapshot {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var platform: String
    var resultLimit: Int
    var resultAppIds: [String]
    var resultHash: String
    var rawJSON: Data?
    var fetchedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \SerpResult.snapshot)
    var results: [SerpResult] = []

    init(
        id: UUID = UUID(),
        keyword: String,
        country: String,
        platform: String = "ios",
        resultLimit: Int = 200,
        resultAppIds: [String],
        resultHash: String,
        rawJSON: Data? = nil,
        fetchedAt: Date = .now
    ) {
        self.id = id
        self.keyword = keyword
        self.country = country
        self.platform = platform
        self.resultLimit = resultLimit
        self.resultAppIds = resultAppIds
        self.resultHash = resultHash
        self.rawJSON = rawJSON
        self.fetchedAt = fetchedAt
    }
}

@Model
final class SerpResult {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var position: Int
    var name: String?
    var developerName: String?
    var iconUrl: URL?
    var averageRating: Decimal?
    var ratingCount: Int?

    var snapshot: SerpSnapshot?

    init(
        id: UUID = UUID(),
        externalAppStoreId: String,
        position: Int,
        name: String? = nil,
        developerName: String? = nil,
        iconUrl: URL? = nil,
        averageRating: Decimal? = nil,
        ratingCount: Int? = nil,
        snapshot: SerpSnapshot? = nil
    ) {
        self.id = id
        self.externalAppStoreId = externalAppStoreId
        self.position = position
        self.name = name
        self.developerName = developerName
        self.iconUrl = iconUrl
        self.averageRating = averageRating
        self.ratingCount = ratingCount
        self.snapshot = snapshot
    }
}

// MARK: - Competitor + Overlap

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

// MARK: - AppMetadataSnapshot

@Model
final class AppMetadataSnapshot {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var platform: String
    var country: String
    var name: String?
    var subtitle: String?
    var appDescription: String?
    var keywordsField: String?
    var releaseNotes: String?
    var version: String?
    var iconUrl: URL?
    var screenshotUrls: [URL]
    var averageRating: Decimal?
    var ratingCount: Int?
    var price: Decimal?
    var currency: String?
    var rawJSON: Data?
    var contentHash: String
    var fetchedAt: Date

    var app: TrackedApp?
    var competitor: Competitor?

    init(
        id: UUID = UUID(),
        externalAppStoreId: String,
        platform: String = "ios",
        country: String,
        name: String? = nil,
        subtitle: String? = nil,
        appDescription: String? = nil,
        keywordsField: String? = nil,
        releaseNotes: String? = nil,
        version: String? = nil,
        iconUrl: URL? = nil,
        screenshotUrls: [URL] = [],
        averageRating: Decimal? = nil,
        ratingCount: Int? = nil,
        price: Decimal? = nil,
        currency: String? = nil,
        rawJSON: Data? = nil,
        contentHash: String,
        fetchedAt: Date = .now,
        app: TrackedApp? = nil,
        competitor: Competitor? = nil
    ) {
        self.id = id
        self.externalAppStoreId = externalAppStoreId
        self.platform = platform
        self.country = country
        self.name = name
        self.subtitle = subtitle
        self.appDescription = appDescription
        self.keywordsField = keywordsField
        self.releaseNotes = releaseNotes
        self.version = version
        self.iconUrl = iconUrl
        self.screenshotUrls = screenshotUrls
        self.averageRating = averageRating
        self.ratingCount = ratingCount
        self.price = price
        self.currency = currency
        self.rawJSON = rawJSON
        self.contentHash = contentHash
        self.fetchedAt = fetchedAt
        self.app = app
        self.competitor = competitor
    }
}

// MARK: - Review

@Model
final class Review {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var country: String
    var sourceReviewId: String
    var title: String?
    var body: String
    var rating: Int
    var authorName: String?
    var appVersion: String?
    var submittedAt: Date
    var fetchedAt: Date

    var app: TrackedApp?
    var competitor: Competitor?
    var theme: ReviewTheme?

    init(
        id: UUID = UUID(),
        externalAppStoreId: String,
        country: String,
        sourceReviewId: String,
        title: String? = nil,
        body: String,
        rating: Int,
        authorName: String? = nil,
        appVersion: String? = nil,
        submittedAt: Date,
        fetchedAt: Date = .now,
        app: TrackedApp? = nil,
        competitor: Competitor? = nil,
        theme: ReviewTheme? = nil
    ) {
        self.id = id
        self.externalAppStoreId = externalAppStoreId
        self.country = country
        self.sourceReviewId = sourceReviewId
        self.title = title
        self.body = body
        self.rating = rating
        self.authorName = authorName
        self.appVersion = appVersion
        self.submittedAt = submittedAt
        self.fetchedAt = fetchedAt
        self.app = app
        self.competitor = competitor
        self.theme = theme
    }
}

// MARK: - ReviewTheme

enum ReviewSentiment: String, Codable, CaseIterable {
    case complaint
    case praise
    case featureRequest = "feature_request"
}

@Model
final class ReviewTheme {
    @Attribute(.unique) var id: UUID
    var label: String
    var sentimentRaw: String
    var sampleQuotes: [String]
    var reviewCount: Int
    var lastSeenAt: Date

    var app: TrackedApp?
    var competitor: Competitor?

    @Relationship(deleteRule: .nullify, inverse: \Review.theme)
    var reviews: [Review] = []

    var sentiment: ReviewSentiment {
        get { ReviewSentiment(rawValue: sentimentRaw) ?? .complaint }
        set { sentimentRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        label: String,
        sentiment: ReviewSentiment,
        sampleQuotes: [String] = [],
        reviewCount: Int = 0,
        lastSeenAt: Date = .now,
        app: TrackedApp? = nil,
        competitor: Competitor? = nil
    ) {
        self.id = id
        self.label = label
        self.sentimentRaw = sentiment.rawValue
        self.sampleQuotes = sampleQuotes
        self.reviewCount = reviewCount
        self.lastSeenAt = lastSeenAt
        self.app = app
        self.competitor = competitor
    }
}

// MARK: - WeeklyASOReport

enum WeeklyReportStatus: String, Codable, CaseIterable {
    case generated, approved, dismissed
}

enum AIProvider: String, Codable, CaseIterable {
    case foundationModels = "foundation_models"
    case anthropic
}

@Model
final class WeeklyASOReport {
    @Attribute(.unique) var id: UUID
    var weekStartDate: Date
    var weekEndDate: Date
    var statusRaw: String
    var reportJSON: Data
    var reportMarkdown: String
    var aiProviderRaw: String
    var aiCostUSD: Decimal?
    var generatedAt: Date

    var app: TrackedApp?

    var status: WeeklyReportStatus {
        get { WeeklyReportStatus(rawValue: statusRaw) ?? .generated }
        set { statusRaw = newValue.rawValue }
    }

    var aiProvider: AIProvider {
        get { AIProvider(rawValue: aiProviderRaw) ?? .foundationModels }
        set { aiProviderRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        weekStartDate: Date,
        weekEndDate: Date,
        status: WeeklyReportStatus = .generated,
        reportJSON: Data,
        reportMarkdown: String,
        aiProvider: AIProvider = .foundationModels,
        aiCostUSD: Decimal? = nil,
        generatedAt: Date = .now,
        app: TrackedApp? = nil
    ) {
        self.id = id
        self.weekStartDate = weekStartDate
        self.weekEndDate = weekEndDate
        self.statusRaw = status.rawValue
        self.reportJSON = reportJSON
        self.reportMarkdown = reportMarkdown
        self.aiProviderRaw = aiProvider.rawValue
        self.aiCostUSD = aiCostUSD
        self.generatedAt = generatedAt
        self.app = app
    }
}

// MARK: - AIGenerationLog

enum AIGenerationType: String, Codable, CaseIterable {
    case weeklyPlan = "weekly_plan"
    case keywordSuggestions = "keyword_suggestions"
    case reviewClustering = "review_clustering"
}

@Model
final class AIGenerationLog {
    @Attribute(.unique) var id: UUID
    var generationTypeRaw: String
    var provider: String
    var model: String
    var input: Data
    var output: Data
    var inputTokens: Int?
    var outputTokens: Int?
    var costUSD: Decimal?
    var createdAt: Date

    var app: TrackedApp?

    var generationType: AIGenerationType {
        get { AIGenerationType(rawValue: generationTypeRaw) ?? .weeklyPlan }
        set { generationTypeRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        generationType: AIGenerationType,
        provider: String,
        model: String,
        input: Data,
        output: Data,
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        costUSD: Decimal? = nil,
        createdAt: Date = .now,
        app: TrackedApp? = nil
    ) {
        self.id = id
        self.generationTypeRaw = generationType.rawValue
        self.provider = provider
        self.model = model
        self.input = input
        self.output = output
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.costUSD = costUSD
        self.createdAt = createdAt
        self.app = app
    }
}

// MARK: - UserSettings (singleton)

@Model
final class UserSettings {
    /// Fixed UUID so there is exactly one settings row.
    static let singletonID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    @Attribute(.unique) var id: UUID
    var primaryCountry: String
    var preferredAIProviderRaw: String
    var hasAnthropicAPIKey: Bool
    var notificationsEnabled: Bool
    var lastSyncedAt: Date?
    var onboardingCompleted: Bool

    var preferredAIProvider: AIProvider {
        get { AIProvider(rawValue: preferredAIProviderRaw) ?? .foundationModels }
        set { preferredAIProviderRaw = newValue.rawValue }
    }

    init(
        id: UUID = UserSettings.singletonID,
        primaryCountry: String = "us",
        preferredAIProvider: AIProvider = .foundationModels,
        hasAnthropicAPIKey: Bool = false,
        notificationsEnabled: Bool = true,
        lastSyncedAt: Date? = nil,
        onboardingCompleted: Bool = false
    ) {
        self.id = id
        self.primaryCountry = primaryCountry
        self.preferredAIProviderRaw = preferredAIProvider.rawValue
        self.hasAnthropicAPIKey = hasAnthropicAPIKey
        self.notificationsEnabled = notificationsEnabled
        self.lastSyncedAt = lastSyncedAt
        self.onboardingCompleted = onboardingCompleted
    }
}

// MARK: - Weekly plan eligibility

struct WeeklyPlanEligibility {
    let canGenerate: Bool
    /// Human-readable list of what's missing. Empty when canGenerate == true.
    let missing: [String]

    var reason: String {
        if missing.isEmpty { return "Ready to generate." }
        return "Need: " + missing.joined(separator: ", ") + "."
    }
}

extension TrackedApp {
    /// Single source of truth for whether a weekly plan can be generated for
    /// this app. Used by both the WeeklyPlan tab's eligibility text and the
    /// Overview tab's quick-action button (so the button doesn't post a
    /// notification that nothing can act on).
    var weeklyPlanEligibility: WeeklyPlanEligibility {
        let activeKeywords = trackedKeywords.filter { $0.status == .active }.count
        let activeCompetitors = competitors.filter { $0.status == .active }.count
        let rankingDays = Set(rankings.map { Calendar.current.startOfDay(for: $0.checkedAt) }).count
        var missing: [String] = []
        if activeKeywords < 3 { missing.append("at least 3 active keywords (have \(activeKeywords))") }
        if rankingDays < 2 { missing.append("2 days of rank data (have \(rankingDays))") }
        if activeCompetitors < 3 { missing.append("3 competitors (have \(activeCompetitors))") }
        return WeeklyPlanEligibility(canGenerate: missing.isEmpty, missing: missing)
    }
}

// MARK: - PendingMetadataChange (Prove loop)

/// A metadata candidate the user copied from the Rewriter sheet. We capture
/// baseline ranks at copy-time so we can score what the rewrite did once the
/// change ships and the next sync cycle picks it up.
///
/// Adoption detection auto-runs only for fields iTunes Lookup actually returns
/// (title via trackName, description). Subtitle and keywords-field rewrites
/// require the user to mark them shipped manually - Apple doesn't expose those.
@Model
final class PendingMetadataChange {
    @Attribute(.unique) var id: UUID
    /// One of: "title", "subtitle", "keywords", "description". Stored as String
    /// to mirror the SwiftData-friendly pattern used elsewhere (statusRaw etc.).
    var fieldRaw: String
    var candidateText: String
    /// Lowercased keywords this rewrite targets. Outcome is scored against these.
    var targetKeywords: [String]
    /// JSON-encoded `[String: Int?]` keyword → rank position at copy time.
    /// `nil` rank = not found in top-200 (we still score the delta).
    var baselineRanksJSON: Data
    var copiedAt: Date
    var adoptedAt: Date?
    /// JSON-encoded `OutcomeReport`. Populated once we have ≥7 days of post-
    /// adoption rank data.
    var outcomeJSON: Data?
    /// User dismissed the wins-ledger row for this change.
    var dismissed: Bool
    /// Last verdict we sent a push for. Prevents re-notifying on every sync
    /// once the verdict is established (or if it flips back briefly).
    var notifiedVerdictRaw: String?
    /// Set once we've nudged the user about a non-auto-detectable rewrite
    /// (subtitle/keywords) that's been pending >7 days. One nudge per change.
    var nudgedAt: Date?

    var app: TrackedApp?

    var field: MetadataChangeField {
        get { MetadataChangeField(rawValue: fieldRaw) ?? .subtitle }
        set { fieldRaw = newValue.rawValue }
    }

    /// Whether this field is auto-detectable from iTunes data. False for
    /// subtitle and keywords - those need a manual "Mark as shipped" tap.
    var fieldIsAutoDetectable: Bool { field.isAutoDetectable }

    init(
        id: UUID = UUID(),
        field: MetadataChangeField,
        candidateText: String,
        targetKeywords: [String],
        baselineRanksJSON: Data,
        copiedAt: Date = .now,
        adoptedAt: Date? = nil,
        outcomeJSON: Data? = nil,
        dismissed: Bool = false,
        notifiedVerdictRaw: String? = nil,
        nudgedAt: Date? = nil,
        app: TrackedApp? = nil
    ) {
        self.id = id
        self.fieldRaw = field.rawValue
        self.candidateText = candidateText
        self.targetKeywords = targetKeywords.map { $0.lowercased() }
        self.baselineRanksJSON = baselineRanksJSON
        self.copiedAt = copiedAt
        self.adoptedAt = adoptedAt
        self.outcomeJSON = outcomeJSON
        self.dismissed = dismissed
        self.notifiedVerdictRaw = notifiedVerdictRaw
        self.nudgedAt = nudgedAt
        self.app = app
    }
}

enum MetadataChangeField: String, Codable, CaseIterable, Sendable {
    case title, subtitle, keywords, description

    var displayName: String {
        switch self {
        case .title: return "Title"
        case .subtitle: return "Subtitle"
        case .keywords: return "Keywords"
        case .description: return "Description"
        }
    }

    var isAutoDetectable: Bool {
        switch self {
        case .title, .description: return true
        case .subtitle, .keywords: return false
        }
    }
}

/// Encoded into `PendingMetadataChange.outcomeJSON`. Computed by OutcomeScorer
/// once a change has been adopted for ≥7 days. Verdict is based on average
/// delta across `targetKeywords` - negative delta = improved rank.
struct OutcomeReport: Codable, Sendable {
    enum Verdict: String, Codable, Sendable { case worked, inconclusive, regressed }

    /// Per-window snapshot. `avgDelta` is mean rank change across all target
    /// keywords (negative = improved). `keywordsImproved` counts how many target
    /// keywords moved up by at least 1 position.
    struct Window: Codable, Sendable {
        let days: Int
        let avgDelta: Double
        let keywordsImproved: Int
        let keywordsTotal: Int
    }

    let computedAt: Date
    let windows: [Window]
    /// Verdict picked from the latest available window (28 if available, else
    /// 14, else 7). Threshold: ≤ -3 → worked, ≥ +3 → regressed, else inconclusive.
    let verdict: Verdict
    /// Best single keyword/delta pair across the latest window - for the "Best:
    /// 'foo' +6" line in the wins ledger.
    let bestKeyword: String?
    let bestDelta: Int?
}

// MARK: - KeywordResearchSnapshot

@Model
final class KeywordResearchSnapshot {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var verdictRaw: String
    var verdictReason: String
    var resultJSON: Data
    var savedName: String?
    var pinned: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        keyword: String,
        country: String,
        verdictRaw: String,
        verdictReason: String,
        resultJSON: Data,
        savedName: String? = nil,
        pinned: Bool = false,
        createdAt: Date = .now
    ) {
        self.id = id
        self.keyword = keyword
        self.country = country
        self.verdictRaw = verdictRaw
        self.verdictReason = verdictReason
        self.resultJSON = resultJSON
        self.savedName = savedName
        self.pinned = pinned
        self.createdAt = createdAt
    }
}

// MARK: - Schema convenience

enum OrbionSchema {
    static let allModels: [any PersistentModel.Type] = [
        TrackedApp.self,
        TrackedKeyword.self,
        KeywordRanking.self,
        KeywordPopularity.self,
        SerpSnapshot.self,
        SerpResult.self,
        Competitor.self,
        CompetitorKeywordOverlap.self,
        AppMetadataSnapshot.self,
        Review.self,
        ReviewTheme.self,
        WeeklyASOReport.self,
        AIGenerationLog.self,
        UserSettings.self,
        KeywordResearchSnapshot.self,
        PendingMetadataChange.self,
    ]
}
