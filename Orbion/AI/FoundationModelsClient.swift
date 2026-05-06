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

@available(macOS 26, *)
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

    // MARK: - Review reply drafting

    func draftReviewReply(prompt: String) async throws -> FMReviewReply {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMReviewReply.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - Metadata rewriting

    func rewriteMetadata(prompt: String) async throws -> FMMetadataRewrite {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMMetadataRewrite.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - Review keyword extraction

    func extractKeywordsFromReviews(prompt: String) async throws -> FMReviewKeywords {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMReviewKeywords.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - Research insights

    func researchInsights(prompt: String) async throws -> FMResearchInsights {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMResearchInsights.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - Dashboard signal narrative

    func signalNarrative(prompt: String) async throws -> FMSignalNarrative {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMSignalNarrative.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - Competitor strengths/weaknesses

    func competitorIntel(prompt: String) async throws -> FMCompetitorIntel {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMCompetitorIntel.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - Top review action

    func topReviewAction(prompt: String) async throws -> FMTopReviewAction {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMTopReviewAction.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - ASO score rationale

    func asoScoreRationale(prompt: String) async throws -> FMASORationale {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMASORationale.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    // MARK: - First-app onboarding hints

    func firstAppHints(prompt: String) async throws -> FMFirstAppHints {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: FMFirstAppHints.self)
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

@available(macOS 26, *)
@Generable
struct FMWeeklyPlan: Sendable {
    @Guide(description: "2-3 sentence executive summary, plain language. No marketing fluff.")
    let executiveSummary: String

    @Guide(description: "Up to 4 bullet items: keywords or signals that improved this week. Empty if no clear wins.")
    let wins: [String]

    @Guide(description: "Up to 4 bullet items: keywords or signals that regressed.")
    let losses: [String]

    @Guide(description: "Up to 3 observations about competitor moves or metadata changes.")
    let competitorObservations: [String]

    @Guide(description: "Up to 5 actionable keyword opportunities, each with rationale and a confidence label.")
    let keywordOpportunities: [FMKeywordOpportunity]

    @Guide(description: "A single recommended metadata test (subtitle, description, screenshots, etc.) - null if no test is justified.")
    let recommendedMetadataTest: FMMetadataTest?

    @Guide(description: "Three concrete next actions ordered by expected impact.")
    let nextActions: [String]
}

@available(macOS 26, *)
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

@available(macOS 26, *)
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

@available(macOS 26, *)
@Generable
enum FMConfidence: String, Sendable {
    case high, medium, low
}

@available(macOS 26, *)
@Generable
struct FMReviewClustering: Sendable {
    @Guide(description: "3-7 distinct themes mentioned across the input reviews. Skip themes mentioned in fewer than 3 reviews unless they describe crashes or data loss.")
    let themes: [FMReviewTheme]
}

@available(macOS 26, *)
@Generable
struct FMReviewTheme: Sendable {
    @Guide(description: "2-4 word lowercase descriptive label, e.g. \"slow loading\", \"missing dark mode\".")
    let label: String

    @Guide(description: "complaint, praise, or feature_request.")
    let sentiment: FMSentiment

    @Guide(description: "How many of the input reviews mention this theme.")
    let reviewCount: Int

    @Guide(description: "1-3 verbatim quotes from the input reviews. Each ≤140 characters.")
    let sampleQuotes: [String]
}

@available(macOS 26, *)
@Generable
enum FMSentiment: String, Sendable {
    case complaint, praise, featureRequest
}

@available(macOS 26, *)
@Generable
struct FMKeywordSuggestions: Sendable {
    @Guide(description: "12-20 seed keyword suggestions for the app, mixing category, use_case, feature, branded, and competitor intents.")
    let suggestions: [FMKeywordSuggestion]
}

@available(macOS 26, *)
@Generable
struct FMReviewReply: Sendable {
    @Guide(description: "A short reply to the review, ≤300 characters. Acknowledge the user's specific point. For 1-2 stars, apologize once and offer a concrete next step (contact email, fixed in next release, etc). For 4-5 stars, thank them sincerely and reference what they liked. Never sound like a template. No emojis, no exclamation chains.")
    let reply: String
}

@available(macOS 26, *)
@Generable
struct FMMetadataRewrite: Sendable {
    @Guide(description: "3-5 candidate strings for the requested field, ranked best-first. Each must obey the field's character limit (subtitle 30, title 30, keywords 100, description 4000). Each must include at least 2 of the target keywords naturally. No keyword stuffing.")
    let candidates: [FMMetadataCandidate]
}

@available(macOS 26, *)
@Generable
struct FMMetadataCandidate: Sendable {
    @Guide(description: "The candidate string for the field.")
    let text: String
    @Guide(description: "Which target keywords this candidate explicitly contains.")
    let keywordsCovered: [String]
    @Guide(description: "One short sentence on why this candidate is a strong fit.")
    let rationale: String
}

@available(macOS 26, *)
@Generable
struct FMReviewKeywords: Sendable {
    @Guide(description: "8-15 keyword phrases pulled from how users describe the app's features, problems, and use cases. Lowercase, 1-4 words each. Avoid generic adjectives ('amazing'). Skip the app's brand name.")
    let keywords: [FMReviewKeyword]
}

@available(macOS 26, *)
@Generable
struct FMReviewKeyword: Sendable {
    @Guide(description: "The keyword as users would type it into App Store search, lowercase.")
    let keyword: String
    @Guide(description: "Why this matters: e.g., 'mentioned by 12 users describing the core use case' or 'recurring feature request'.")
    let reason: String
    @Guide(description: "How many distinct reviews mention this concept.")
    let mentionCount: Int
}

@available(macOS 26, *)
@Generable
struct FMResearchInsights: Sendable {
    @Guide(description: "5-8 long-tail keyword variants the user could realistically rank for given the SERP. Each keyword 2-5 words, lowercase, distinct from the original. Avoid generic words alone.")
    let longTailVariants: [FMLongTailVariant]

    @Guide(description: "2-3 sentences identifying positioning angles the top 10 isn't covering. Concrete and specific (e.g., 'no app targets short 5-min sessions for ADHD users'). Not generic encouragement.")
    let positioningAngle: String
}

@available(macOS 26, *)
@Generable
struct FMLongTailVariant: Sendable {
    @Guide(description: "The variant keyword as a user would type it into App Store search. Lowercase, 2-5 words.")
    let keyword: String
    @Guide(description: "One short sentence on why this variant is winnable given the current top 10.")
    let rationale: String
}

@available(macOS 26, *)
@Generable
struct FMSignalNarrative: Sendable {
    @Guide(description: "A 2-3 sentence narrative that summarizes today's most important rank movements like a news brief. Reference specific keywords, ranks, and 7-day context. No generic encouragement.")
    let narrative: String
}

@available(macOS 26, *)
@Generable
struct FMCompetitorIntel: Sendable {
    @Guide(description: "3 specific things this competitor does well. Each item references concrete metadata (their subtitle wording, keyword choices, screenshot strategy). One short sentence each.")
    let strengths: [String]
    @Guide(description: "3 specific gaps in this competitor's listing - angles or keywords they're not covering that the user could win. One short sentence each.")
    let weaknesses: [String]
}

@available(macOS 26, *)
@Generable
struct FMTopReviewAction: Sendable {
    @Guide(description: "The single highest-leverage 1-week action implied by the review themes. One short imperative sentence ≤180 characters. Reference the actual theme labels and counts. Skip platitudes.")
    let action: String
}

@available(macOS 26, *)
@Generable
struct FMASORationale: Sendable {
    @Guide(description: "One-paragraph plain-language summary of the user's current ASO health. Reference the actual score categories that scored low. ≤300 characters.")
    let summary: String
    @Guide(description: "3 ordered next steps to lift the score, each completable in <30 minutes. Specific, not generic.")
    let nextSteps: [String]
}

@available(macOS 26, *)
@Generable
struct FMFirstAppHints: Sendable {
    @Guide(description: "3 concrete next actions for an indie developer who just added their first app. Each action specific and actionable in <30 minutes. Skip generic advice ('update screenshots'). Reference the user's actual app name, category, and SERP position when possible.")
    let actions: [FMFirstAppAction]
}

@available(macOS 26, *)
@Generable
struct FMFirstAppAction: Sendable {
    @Guide(description: "Short imperative action title, e.g., 'Add `meditation timer` to your subtitle'.")
    let title: String
    @Guide(description: "1-2 sentence rationale grounded in the data - what changed, what's missing, what's the leverage.")
    let rationale: String
}

@available(macOS 26, *)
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
    func draftReviewReply(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func rewriteMetadata(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func extractKeywordsFromReviews(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func researchInsights(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func firstAppHints(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func signalNarrative(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func competitorIntel(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func topReviewAction(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    func asoScoreRationale(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
}

#endif
