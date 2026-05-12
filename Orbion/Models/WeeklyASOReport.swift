import Foundation
import SwiftData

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
