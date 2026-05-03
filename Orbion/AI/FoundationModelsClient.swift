//
//  FoundationModelsClient.swift
//  Orbion
//
//  On-device LLM via Apple's FoundationModels framework. Used for the weekly
//  plan, review clustering, and keyword suggestions when Apple Intelligence is
//  available. The heuristic generators in AI/* fall back to deterministic
//  output when this client throws .unavailable.
//

import Foundation

#if canImport(FoundationModels)
import FoundationModels

@MainActor
final class FoundationModelsClient {
    static let shared = FoundationModelsClient()

    enum FMError: Error, LocalizedError {
        case unavailable(reason: String)
        case generationFailed(underlying: Error)

        var errorDescription: String? {
            switch self {
            case .unavailable(let reason):
                return "Foundation Models unavailable: \(reason)"
            case .generationFailed(let e):
                return "Foundation Models generation failed: \(e.localizedDescription)"
            }
        }
    }

    /// Returns nil if FM is available, otherwise a human-readable reason.
    func unavailabilityReason() -> String? {
        let availability = SystemLanguageModel.default.availability
        switch availability {
        case .available:
            return nil
        case .unavailable(let reason):
            return Self.describe(reason)
        @unknown default:
            return "Unknown availability state"
        }
    }

    private static func describe(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible: return "Device isn't eligible for Apple Intelligence."
        case .appleIntelligenceNotEnabled: return "Apple Intelligence isn't enabled in Settings."
        case .modelNotReady: return "Model is still downloading."
        @unknown default: return "Unknown reason."
        }
    }

    // MARK: - Weekly plan

    func generateWeeklyPlan(prompt: String) async throws -> FMWeeklyPlan {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMWeeklyPlan.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - Review clustering

    func clusterReviews(prompt: String) async throws -> FMReviewClustering {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMReviewClustering.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - Keyword suggestions

    func suggestKeywords(prompt: String) async throws -> FMKeywordSuggestions {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMKeywordSuggestions.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }
}

// MARK: - @Generable response types

@Generable
struct FMWeeklyPlan: Sendable {
    @Guide(description: "2–3 sentence executive summary, plain language. No marketing fluff.")
    let executiveSummary: String

    @Guide(description: "Up to 4 bullet items: keywords or signals that improved this week. Empty if no clear wins.")
    let wins: [String]

    @Guide(description: "Up to 4 bullet items: keywords or signals that regressed.")
    let losses: [String]

    @Guide(description: "Up to 3 observations about competitor moves or metadata changes.")
    let competitorObservations: [String]

    @Guide(description: "Up to 5 actionable keyword opportunities, each with rationale and a confidence label.")
    let keywordOpportunities: [FMKeywordOpportunity]

    @Guide(description: "A single recommended metadata test (subtitle, description, screenshots, etc.) — null if no test is justified.")
    let recommendedMetadataTest: FMMetadataTest?

    @Guide(description: "Three concrete next actions ordered by expected impact.")
    let nextActions: [String]
}

@Generable
struct FMKeywordOpportunity: Sendable {
    @Guide(description: "The exact keyword as the user is or should be tracking it.")
    let keyword: String

    @Guide(description: "Why this keyword is a good opportunity right now.")
    let reason: String

    @Guide(description: "Concrete action the user should take to capture it.")
    let recommendedAction: String

    @Guide(description: "Confidence: high, medium, or low.")
    let confidence: FMConfidence
}

@Generable
struct FMMetadataTest: Sendable {
    @Guide(description: "What metadata field to change: title, subtitle, description, keywords, promo_text, what_is_new.")
    let changeType: String

    @Guide(description: "The current text on that field, if known. Empty string if unknown.")
    let beforeText: String

    @Guide(description: "The proposed new text.")
    let afterText: String

    @Guide(description: "Why this test is worth running.")
    let reason: String

    @Guide(description: "Tracked keywords this change is supposed to move.")
    let targetKeywords: [String]
}

@Generable
enum FMConfidence: String, Sendable {
    case high, medium, low
}

@Generable
struct FMReviewClustering: Sendable {
    @Guide(description: "3–7 distinct themes mentioned across the input reviews. Skip themes mentioned in fewer than 3 reviews unless they describe crashes or data loss.")
    let themes: [FMReviewTheme]
}

@Generable
struct FMReviewTheme: Sendable {
    @Guide(description: "2–4 word lowercase descriptive label, e.g. \"slow loading\", \"missing dark mode\".")
    let label: String

    @Guide(description: "complaint, praise, or feature_request.")
    let sentiment: FMSentiment

    @Guide(description: "How many of the input reviews mention this theme.")
    let reviewCount: Int

    @Guide(description: "1-3 verbatim quotes from the input reviews. Each ≤140 characters.")
    let sampleQuotes: [String]
}

@Generable
enum FMSentiment: String, Sendable {
    case complaint, praise, featureRequest
}

@Generable
struct FMKeywordSuggestions: Sendable {
    @Guide(description: "12–20 seed keyword suggestions for the app, mixing category, use_case, feature, branded, and competitor intents.")
    let suggestions: [FMKeywordSuggestion]
}

@Generable
struct FMKeywordSuggestion: Sendable {
    @Guide(description: "The keyword, lowercased.")
    let keyword: String

    @Guide(description: "Intent: category, use_case, feature, branded, competitor.")
    let intent: String

    @Guide(description: "Relevance 0..1 expressed as a number with one decimal.")
    let relevance: Double

    @Guide(description: "One-sentence rationale.")
    let reason: String
}

#else  // FoundationModels not available in this SDK

@MainActor
final class FoundationModelsClient {
    static let shared = FoundationModelsClient()

    enum FMError: Error, LocalizedError {
        case unavailable(reason: String)
        var errorDescription: String? { "Foundation Models framework not present in this SDK." }
    }

    func unavailabilityReason() -> String? { "FoundationModels framework not present in this SDK." }
    func generateWeeklyPlan(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func clusterReviews(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func suggestKeywords(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
}

#endif
