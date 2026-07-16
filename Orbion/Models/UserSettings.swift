import Foundation
import SwiftData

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
    var lastSyncAttemptAt: Date?
    var lastSyncIssueSummary: String?
    var retainRawSourcePayloads: Bool = true
    var rawPayloadRetentionDays: Int = 30
    var reviewRetentionDays: Int = 365
    var aiGenerationRetentionDays: Int = 90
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
