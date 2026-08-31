import Foundation
import SwiftData

public enum WeeklyReportStatus: String, Codable, CaseIterable {
    case generated, approved, dismissed
}

public enum AIProvider: String, Codable, CaseIterable {
    case foundationModels = "foundation_models"
    case anthropic
    /// Deterministic generation with no model involved. Recording this
    /// truthfully matters: a report must not claim an AI provider it didn't use.
    case orbionHeuristic = "orbion_heuristic"
}

@Model
public final class WeeklyASOReport {
    @Attribute(.unique) public var id: UUID
    public var weekStartDate: Date
    public var weekEndDate: Date
    public var statusRaw: String
    public var reportJSON: Data
    public var reportMarkdown: String
    public var aiProviderRaw: String
    public var aiCostUSD: Decimal?
    public var generatedAt: Date

    public var app: TrackedApp?

    public var status: WeeklyReportStatus {
        get { WeeklyReportStatus(rawValue: statusRaw) ?? .generated }
        set { statusRaw = newValue.rawValue }
    }

    public var aiProvider: AIProvider {
        get { AIProvider(rawValue: aiProviderRaw) ?? .foundationModels }
        set { aiProviderRaw = newValue.rawValue }
    }

    public init(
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
