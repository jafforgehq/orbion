import Foundation
import SwiftData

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
