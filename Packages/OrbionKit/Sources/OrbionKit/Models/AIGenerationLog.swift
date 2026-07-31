import Foundation
import SwiftData

public enum AIGenerationType: String, Codable, CaseIterable {
    case weeklyPlan = "weekly_plan"
    case keywordSuggestions = "keyword_suggestions"
    case reviewClustering = "review_clustering"
}

@Model
public final class AIGenerationLog {
    @Attribute(.unique) public var id: UUID
    public var generationTypeRaw: String
    public var provider: String
    public var model: String
    public var input: Data
    public var output: Data
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var costUSD: Decimal?
    public var createdAt: Date

    public var app: TrackedApp?

    public var generationType: AIGenerationType {
        get { AIGenerationType(rawValue: generationTypeRaw) ?? .weeklyPlan }
        set { generationTypeRaw = newValue.rawValue }
    }

    public init(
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
