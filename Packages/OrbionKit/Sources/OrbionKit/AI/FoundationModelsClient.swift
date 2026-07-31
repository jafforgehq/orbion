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
public final class FoundationModelsClient {
    public static let shared = FoundationModelsClient()

    public enum FMError: Error, LocalizedError {
        case unavailable(reason: String)
        case generationFailed(underlying: Error)

        public var errorDescription: String? {
            switch self {
            case .unavailable(let reason):
                return "Foundation Models unavailable: \(reason)"
            case .generationFailed(let e):
                return "Foundation Models generation failed: \(e.localizedDescription)"
            }
        }
    }

    /// Returns nil if FM is available, otherwise a human-readable reason.
    public func unavailabilityReason() -> String? {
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

    /// Single funnel for every typed generation call. Checks availability,
    /// runs the session, and uniformly wraps errors as `FMError`.
    private func respond<T>(_ prompt: String, as _: T.Type = T.self) async throws -> T
    where T: Generable & Sendable {
        if let reason = unavailabilityReason() {
            throw FMError.unavailable(reason: reason)
        }
        let session = LanguageModelSession()
        do {
            let response = try await session.respond(to: prompt, generating: T.self)
            return response.content
        } catch {
            throw FMError.generationFailed(underlying: error)
        }
    }

    public func generateWeeklyPlan(prompt: String) async throws -> FMWeeklyPlan {
        try await respond(prompt)
    }

    public func clusterReviews(prompt: String) async throws -> FMReviewClustering {
        try await respond(prompt)
    }

    public func draftReviewReply(prompt: String) async throws -> FMReviewReply {
        try await respond(prompt)
    }

    public func rewriteMetadata(prompt: String) async throws -> FMMetadataRewrite {
        try await respond(prompt)
    }

    public func extractKeywordsFromReviews(prompt: String) async throws -> FMReviewKeywords {
        try await respond(prompt)
    }

    public func researchInsights(prompt: String) async throws -> FMResearchInsights {
        try await respond(prompt)
    }

    public func signalNarrative(prompt: String) async throws -> FMSignalNarrative {
        try await respond(prompt)
    }

    public func competitorIntel(prompt: String) async throws -> FMCompetitorIntel {
        try await respond(prompt)
    }

    public func topReviewAction(prompt: String) async throws -> FMTopReviewAction {
        try await respond(prompt)
    }

    public func asoScoreRationale(prompt: String) async throws -> FMASORationale {
        try await respond(prompt)
    }

    public func firstAppHints(prompt: String) async throws -> FMFirstAppHints {
        try await respond(prompt)
    }

    public func suggestKeywords(prompt: String) async throws -> FMKeywordSuggestions {
        try await respond(prompt)
    }
}

// MARK: - @Generable response types

@available(macOS 26, *)
@Generable
public struct FMWeeklyPlan: Sendable {
    @Guide(description: "2-3 sentence executive summary, plain language. No marketing fluff.")
    public let executiveSummary: String

    @Guide(description: "Up to 4 bullet items: keywords or signals that improved this week. Empty if no clear wins.")
    public let wins: [String]

    @Guide(description: "Up to 4 bullet items: keywords or signals that regressed.")
    public let losses: [String]

    @Guide(description: "Up to 3 observations about competitor moves or metadata changes.")
    public let competitorObservations: [String]

    @Guide(description: "Up to 5 actionable keyword opportunities, each with rationale and a confidence label.")
    public let keywordOpportunities: [FMKeywordOpportunity]

    @Guide(description: "A single recommended metadata test (subtitle, description, screenshots, etc.) - null if no test is justified.")
    public let recommendedMetadataTest: FMMetadataTest?

    @Guide(description: "Three concrete next actions ordered by expected impact.")
    public let nextActions: [String]
}

@available(macOS 26, *)
@Generable
public struct FMKeywordOpportunity: Sendable {
    @Guide(description: "The exact keyword as the user is or should be tracking it.")
    public let keyword: String

    @Guide(description: "Why this keyword is a good opportunity right now.")
    public let reason: String

    @Guide(description: "Concrete action the user should take to capture it.")
    public let recommendedAction: String

    @Guide(description: "Confidence: high, medium, or low.")
    public let confidence: FMConfidence
}

@available(macOS 26, *)
@Generable
public struct FMMetadataTest: Sendable {
    @Guide(description: "What metadata field to change: title, subtitle, description, keywords, promo_text, what_is_new.")
    public let changeType: String

    @Guide(description: "The current text on that field, if known. Empty string if unknown.")
    public let beforeText: String

    @Guide(description: "The proposed new text.")
    public let afterText: String

    @Guide(description: "Why this test is worth running.")
    public let reason: String

    @Guide(description: "Tracked keywords this change is supposed to move.")
    public let targetKeywords: [String]
}

@available(macOS 26, *)
@Generable
public enum FMConfidence: String, Sendable {
    case high, medium, low
}

@available(macOS 26, *)
@Generable
public struct FMReviewClustering: Sendable {
    @Guide(description: "3-7 distinct themes mentioned across the input reviews. Skip themes mentioned in fewer than 3 reviews unless they describe crashes or data loss.")
    public let themes: [FMReviewTheme]
}

@available(macOS 26, *)
@Generable
public struct FMReviewTheme: Sendable {
    @Guide(description: "2-4 word lowercase descriptive label, e.g. \"slow loading\", \"missing dark mode\".")
    public let label: String

    @Guide(description: "complaint, praise, or feature_request.")
    public let sentiment: FMSentiment

    @Guide(description: "How many of the input reviews mention this theme.")
    public let reviewCount: Int

    @Guide(description: "1-3 verbatim quotes from the input reviews. Each ≤140 characters.")
    public let sampleQuotes: [String]
}

@available(macOS 26, *)
@Generable
public enum FMSentiment: String, Sendable {
    case complaint, praise, featureRequest
}

@available(macOS 26, *)
@Generable
public struct FMKeywordSuggestions: Sendable {
    @Guide(description: "12-20 seed keyword suggestions for the app, mixing category, use_case, feature, branded, and competitor intents.")
    public let suggestions: [FMKeywordSuggestion]
}

@available(macOS 26, *)
@Generable
public struct FMReviewReply: Sendable {
    @Guide(description: "A short reply to the review, ≤300 characters. Acknowledge the user's specific point. For 1-2 stars, apologize once and offer a concrete next step (contact email, fixed in next release, etc). For 4-5 stars, thank them sincerely and reference what they liked. Never sound like a template. No emojis, no exclamation chains.")
    public let reply: String
}

@available(macOS 26, *)
@Generable
public struct FMMetadataRewrite: Sendable {
    @Guide(description: "3-5 candidate strings for the requested field, ranked best-first. Each must obey the field's character limit (subtitle 30, title 30, keywords 100, description 4000). Each must include at least 2 of the target keywords naturally. No keyword stuffing.")
    public let candidates: [FMMetadataCandidate]
}

@available(macOS 26, *)
@Generable
public struct FMMetadataCandidate: Sendable {
    @Guide(description: "The candidate string for the field.")
    public let text: String
    @Guide(description: "Which target keywords this candidate explicitly contains.")
    public let keywordsCovered: [String]
    @Guide(description: "One short sentence on why this candidate is a strong fit.")
    public let rationale: String
}

@available(macOS 26, *)
@Generable
public struct FMReviewKeywords: Sendable {
    @Guide(description: "8-15 keyword phrases pulled from how users describe the app's features, problems, and use cases. Lowercase, 1-4 words each. Avoid generic adjectives ('amazing'). Skip the app's brand name.")
    public let keywords: [FMReviewKeyword]
}

@available(macOS 26, *)
@Generable
public struct FMReviewKeyword: Sendable {
    @Guide(description: "The keyword as users would type it into App Store search, lowercase.")
    public let keyword: String
    @Guide(description: "Why this matters: e.g., 'mentioned by 12 users describing the core use case' or 'recurring feature request'.")
    public let reason: String
    @Guide(description: "How many distinct reviews mention this concept.")
    public let mentionCount: Int
}

@available(macOS 26, *)
@Generable
public struct FMResearchInsights: Sendable {
    @Guide(description: "5-8 long-tail keyword variants worth investigating from the observed Apple Search response. Each keyword 2-5 words, lowercase, distinct from the original. Do not claim demand or future ranking. Avoid generic words alone.")
    public let longTailVariants: [FMLongTailVariant]

    @Guide(description: "2-3 sentences identifying positioning angles the top 10 isn't covering. Concrete and specific (e.g., 'no app targets short 5-min sessions for ADHD users'). Not generic encouragement.")
    public let positioningAngle: String
}

@available(macOS 26, *)
@Generable
public struct FMLongTailVariant: Sendable {
    @Guide(description: "The variant keyword as a user would type it into App Store search. Lowercase, 2-5 words.")
    public let keyword: String
    @Guide(description: "One short sentence on why this variant is winnable given the current top 10.")
    public let rationale: String
}

@available(macOS 26, *)
@Generable
public struct FMSignalNarrative: Sendable {
    @Guide(description: "A 2-3 sentence narrative that summarizes today's most important observed Apple Search position movements like a news brief. Reference specific keywords, time-stamped positions, and 7-day context. No generic encouragement.")
    public let narrative: String
}

@available(macOS 26, *)
@Generable
public struct FMCompetitorIntel: Sendable {
    @Guide(description: "3 specific things this competitor does well. Each item references concrete metadata (their subtitle wording, keyword choices, screenshot strategy). One short sentence each.")
    public let strengths: [String]
    @Guide(description: "3 specific gaps in this competitor's listing - angles or keywords they're not covering that the user could win. One short sentence each.")
    public let weaknesses: [String]
}

@available(macOS 26, *)
@Generable
public struct FMTopReviewAction: Sendable {
    @Guide(description: "The single highest-leverage 1-week action implied by the review themes. One short imperative sentence ≤180 characters. Reference the actual theme labels and counts. Skip platitudes.")
    public let action: String
}

@available(macOS 26, *)
@Generable
public struct FMASORationale: Sendable {
    @Guide(description: "One-paragraph plain-language summary of the user's current ASO health. Reference the actual score categories that scored low. ≤300 characters.")
    public let summary: String
    @Guide(description: "3 ordered next steps to lift the score, each completable in <30 minutes. Specific, not generic.")
    public let nextSteps: [String]
}

@available(macOS 26, *)
@Generable
public struct FMFirstAppHints: Sendable {
    @Guide(description: "3 concrete next actions for an indie developer who just added their first app. Each action specific and actionable in <30 minutes. Skip generic advice ('update screenshots'). Reference the user's actual app name, category, and SERP position when possible.")
    public let actions: [FMFirstAppAction]
}

@available(macOS 26, *)
@Generable
public struct FMFirstAppAction: Sendable {
    @Guide(description: "Short imperative action title, e.g., 'Add `meditation timer` to your subtitle'.")
    public let title: String
    @Guide(description: "1-2 sentence rationale grounded in the data - what changed, what's missing, what's the leverage.")
    public let rationale: String
}

@available(macOS 26, *)
@Generable
public struct FMKeywordSuggestion: Sendable {
    @Guide(description: "The keyword, lowercased.")
    public let keyword: String

    @Guide(description: "Intent: category, use_case, feature, branded, competitor.")
    public let intent: String

    @Guide(description: "Relevance 0..1 expressed as a number with one decimal.")
    public let relevance: Double

    @Guide(description: "One-sentence rationale.")
    public let reason: String
}

#else  // FoundationModels not available in this SDK

@MainActor
public final class FoundationModelsClient {
    public static let shared = FoundationModelsClient()

    public enum FMError: Error, LocalizedError {
        case unavailable(reason: String)
        public var errorDescription: String? { "Foundation Models framework not present in this SDK." }
    }

    public func unavailabilityReason() -> String? { "FoundationModels framework not present in this SDK." }
    public func generateWeeklyPlan(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func clusterReviews(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func suggestKeywords(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func draftReviewReply(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func rewriteMetadata(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func extractKeywordsFromReviews(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func researchInsights(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func firstAppHints(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func signalNarrative(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func competitorIntel(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func topReviewAction(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
    public func asoScoreRationale(prompt: String) async throws -> Never { throw FMError.unavailable(reason: "missing-sdk") }
}

#endif
