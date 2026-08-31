import Foundation
import SwiftData

@Model
public final class UserSettings {
    /// Fixed UUID so there is exactly one settings row.
    public static let singletonID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    @Attribute(.unique) public var id: UUID
    public var primaryCountry: String
    public var preferredAIProviderRaw: String
    public var hasAnthropicAPIKey: Bool
    public var notificationsEnabled: Bool
    public var lastSyncedAt: Date?
    public var lastSyncAttemptAt: Date?
    public var lastSyncIssueSummary: String?
    public var retainRawSourcePayloads: Bool = true
    public var rawPayloadRetentionDays: Int = 30
    public var reviewRetentionDays: Int = 365
    public var aiGenerationRetentionDays: Int = 90
    /// How long observation history (search-response snapshots, position
    /// observations, popularity samples, chart snapshots) is kept. 0 = keep
    /// indefinitely. Without this bound the database grows by hundreds of
    /// thousands of rows per year.
    public var observationRetentionDays: Int = 365
    /// JSON-encoded `AppleAdsSweepState` - when the Apple Ads popularity sweep
    /// last attempted each storefront.
    public var appleAdsSweepStateJSON: Data?
    /// When the 7-day free trial started (first launch). Nil on stores created
    /// before monetization shipped - those get stamped on next launch, so
    /// existing users start a fresh trial rather than being locked out.
    public var trialStartedAt: Date?
    public var onboardingCompleted: Bool
    /// Whether the `orbion-mcp` helper may read tracked apps out of the shared
    /// database on behalf of an AI client.
    ///
    /// Defaults to false: connecting an MCP server is not consent to hand your
    /// tracked-app data to it, and the two decisions are made in different places
    /// (a client config file vs. this app). Research and Scout tools are
    /// unaffected — they fetch public data and read nothing local.
    public var allowMCPDataAccess: Bool = false

    public var preferredAIProvider: AIProvider {
        get { AIProvider(rawValue: preferredAIProviderRaw) ?? .foundationModels }
        set { preferredAIProviderRaw = newValue.rawValue }
    }

    public init(
        id: UUID = UserSettings.singletonID,
        primaryCountry: String = "us",
        preferredAIProvider: AIProvider = .foundationModels,
        hasAnthropicAPIKey: Bool = false,
        notificationsEnabled: Bool = true,
        lastSyncedAt: Date? = nil,
        lastSyncAttemptAt: Date? = nil,
        lastSyncIssueSummary: String? = nil,
        retainRawSourcePayloads: Bool = true,
        rawPayloadRetentionDays: Int = 30,
        reviewRetentionDays: Int = 365,
        aiGenerationRetentionDays: Int = 90,
        onboardingCompleted: Bool = false
    ) {
        self.id = id
        self.primaryCountry = primaryCountry
        self.preferredAIProviderRaw = preferredAIProvider.rawValue
        self.hasAnthropicAPIKey = hasAnthropicAPIKey
        self.notificationsEnabled = notificationsEnabled
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncAttemptAt = lastSyncAttemptAt
        self.lastSyncIssueSummary = lastSyncIssueSummary
        self.retainRawSourcePayloads = retainRawSourcePayloads
        self.rawPayloadRetentionDays = rawPayloadRetentionDays
        self.reviewRetentionDays = reviewRetentionDays
        self.aiGenerationRetentionDays = aiGenerationRetentionDays
        self.onboardingCompleted = onboardingCompleted
    }
}
