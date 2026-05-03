//
//  PlanLimits.swift
//  Orbion
//
//  Ported from src/lib/plan-limits/quotas.ts (with Orbion's tier structure: free | pro).
//

import Foundation

struct PlanQuotas: Sendable {
    let appsTracked: Int
    let keywordsTracked: Int
    let competitorsPerApp: Int
    let rankHistoryDays: Int
    let metadataSnapshots: Bool
    let competitorReviews: Bool
    let weeklyAIPlan: Bool
    let unlimitedExperiments: Bool
    let deepLLocalization: Bool
    let cloudAIFallback: Bool

    static let unlimited = Int.max
}

enum PlanLimits {
    static func quotas(for status: SubscriptionStatus) -> PlanQuotas {
        switch status {
        case .free:
            return PlanQuotas(
                appsTracked: 1,
                keywordsTracked: 5,
                competitorsPerApp: 5,
                rankHistoryDays: 30,
                metadataSnapshots: false,
                competitorReviews: false,
                weeklyAIPlan: false,
                unlimitedExperiments: false,
                deepLLocalization: false,
                cloudAIFallback: false
            )
        case .pro, .lifetime:
            return PlanQuotas(
                appsTracked: PlanQuotas.unlimited,
                keywordsTracked: PlanQuotas.unlimited,
                competitorsPerApp: PlanQuotas.unlimited,
                rankHistoryDays: PlanQuotas.unlimited,
                metadataSnapshots: true,
                competitorReviews: true,
                weeklyAIPlan: true,
                unlimitedExperiments: true,
                deepLLocalization: true,
                cloudAIFallback: true
            )
        }
    }
}

enum PlanGateError: LocalizedError {
    case appsLimitReached(limit: Int)
    case keywordsLimitReached(limit: Int)
    case competitorsLimitReached(limit: Int)
    case proRequired(feature: String)

    var errorDescription: String? {
        switch self {
        case .appsLimitReached(let limit):
            return "You've reached your plan limit of \(limit) tracked app\(limit == 1 ? "" : "s"). Upgrade to Pro for unlimited apps."
        case .keywordsLimitReached(let limit):
            return "You've reached your plan limit of \(limit) tracked keyword\(limit == 1 ? "" : "s"). Upgrade to Pro for unlimited keywords."
        case .competitorsLimitReached(let limit):
            return "You've reached your plan limit of \(limit) competitors. Upgrade to Pro for unlimited."
        case .proRequired(let feature):
            return "\(feature) is a Pro feature. Upgrade to unlock."
        }
    }
}
