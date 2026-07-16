import Foundation
import SwiftData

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
        AppleChartSnapshot.self,
        AppleChartEntry.self,
    ]
}
