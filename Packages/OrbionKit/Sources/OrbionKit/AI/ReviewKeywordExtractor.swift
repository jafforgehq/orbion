//
//  ReviewKeywordExtractor.swift
//  Orbion
//
//  Pulls keyword candidates out of how users actually describe an app's
//  features, problems, and use cases in their reviews. Often diverges from
//  the developer's marketing vocabulary - and surfaces real search intent.
//

import Foundation

public struct ReviewKeywordCandidate: Identifiable, Hashable, Sendable {
    public let id = UUID()
    public let keyword: String
    public let reason: String
    public let mentionCount: Int
}

@MainActor
public enum ReviewKeywordExtractor {
    public enum ExtractError: Error, LocalizedError {
        case unavailable(reason: String)
        case notEnoughReviews(have: Int, need: Int)
        case generationFailed(String)

        public var errorDescription: String? {
            switch self {
            case .unavailable(let r): return "Apple Intelligence isn't available: \(r)"
            case .notEnoughReviews(let have, let need): return "Need at least \(need) reviews to extract keywords (have \(have)). Run a sync first."
            case .generationFailed(let m): return m
            }
        }
    }

    private static let minimumReviews = 8
    private static let maxReviewsPerCall = 60

    /// Heuristic-first: phrase mining over review text always works;
    /// Foundation Models produces cleaner concept-level candidates when
    /// available.
    public static func extract(forApp app: TrackedApp) async throws -> [ReviewKeywordCandidate] {
        guard app.ownershipStatus.permitsReviewCollection else {
            throw ReviewAccessError.ownershipNotConfirmed
        }
        let reviews = app.reviews.sorted { $0.submittedAt > $1.submittedAt }
        if reviews.count < minimumReviews {
            throw ExtractError.notEnoughReviews(have: reviews.count, need: minimumReviews)
        }
        let already = Set(app.trackedKeywords.filter { $0.status != .deleted && $0.country == app.country }.map { $0.keyword.lowercased() })

        if #available(macOS 26, *) {
            #if canImport(FoundationModels)
            let trimmed = Array(reviews.prefix(maxReviewsPerCall))
            let prompt = buildPrompt(reviews: trimmed, app: app)
            if let result = try? await FoundationModelsClient.shared.extractKeywordsFromReviews(prompt: prompt) {
                let candidates = result.keywords
                    .map {
                        ReviewKeywordCandidate(
                            keyword: $0.keyword.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
                            reason: $0.reason,
                            mentionCount: $0.mentionCount
                        )
                    }
                    .filter { !$0.keyword.isEmpty && !already.contains($0.keyword) }
                if !candidates.isEmpty { return candidates }
            }
            #endif
        }

        return ReviewKeywordHeuristics.extract(
            reviews: reviews.prefix(maxReviewsPerCall).map { (title: $0.title, body: $0.body) },
            appName: app.name,
            excluding: already
        )
    }

    private static func buildPrompt(reviews: [Review], app: TrackedApp) -> String {
        var lines: [String] = []
        lines.append("Extract keyword candidates from these App Store reviews of \(app.name).")
        if let genre = app.primaryGenre { lines.append("App category: \(genre).") }
        lines.append("")
        lines.append("Goal: surface phrases users themselves use when describing what the app does, what they like, what frustrates them, and how they discovered it. These are real search-intent signals - often different from how the developer describes the app.")
        lines.append("")
        lines.append("Rules:")
        lines.append("- 8-15 keywords, lowercase, 1-4 words each.")
        lines.append("- Skip the brand name '\(app.name)' itself.")
        lines.append("- Skip generic adjectives ('amazing', 'great', 'best').")
        lines.append("- Prefer feature/use-case phrases ('offline downloads', 'sleep tracker', 'commute audio') over generic words.")
        lines.append("- Include `mentionCount` = approx number of distinct reviews referencing the concept.")
        lines.append("")
        lines.append("Reviews (rating | title | body):")
        for r in reviews {
            let title = r.title ?? ""
            let body = String(r.body.prefix(200))
            lines.append("★\(r.rating) | \(title) | \(body)")
        }
        return lines.joined(separator: "\n")
    }
}
