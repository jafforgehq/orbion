//
//  ReviewClusterer.swift
//  Orbion
//
//  Clusters reviews into themes. v1 uses a heuristic keyword-bucket approach
//  that works without AI; Phase 5 swaps in Foundation Models on-device clustering
//  via the same API surface (`@Generable ReviewClusteringResult`).
//

import Foundation
import SwiftData

@MainActor
public final class ReviewClusterer {
    public static let shared = ReviewClusterer()

    private struct ThemeBucket {
        let label: String
        let sentiment: ReviewSentiment
        let signals: [String]   // lowercased substrings; if any appears in a review body, the review belongs to this theme
    }

    /// Hand-curated theme dictionary. The Foundation Models swap will replace this with on-device clustering.
    private static let themeBuckets: [ThemeBucket] = [
        .init(label: "crashes", sentiment: .complaint, signals: ["crash", "freezes", "freeze", "won't open"]),
        .init(label: "slow loading", sentiment: .complaint, signals: ["slow", "loads slow", "laggy", "loading takes"]),
        .init(label: "battery drain", sentiment: .complaint, signals: ["battery", "drains battery"]),
        .init(label: "missing dark mode", sentiment: .featureRequest, signals: ["dark mode", "dark theme"]),
        .init(label: "iCloud sync issues", sentiment: .complaint, signals: ["icloud", "sync", "doesn't sync", "won't sync"]),
        .init(label: "expensive subscription", sentiment: .complaint, signals: ["expensive", "too much money", "overpriced", "subscription cost"]),
        .init(label: "love the design", sentiment: .praise, signals: ["beautiful", "love the design", "great design", "clean ui", "polished"]),
        .init(label: "great customer support", sentiment: .praise, signals: ["customer support", "responsive support", "helpful support"]),
        .init(label: "missing features", sentiment: .featureRequest, signals: ["wish it had", "needs to add", "should add", "would be great if", "missing feature"]),
        .init(label: "ads too aggressive", sentiment: .complaint, signals: ["too many ads", "ads everywhere", "ad-heavy"]),
        .init(label: "highly recommend", sentiment: .praise, signals: ["highly recommend", "love this app", "best app", "absolutely love"]),
        .init(label: "Apple Watch support", sentiment: .featureRequest, signals: ["apple watch", "watch app"]),
        .init(label: "iPad UI issues", sentiment: .complaint, signals: ["ipad layout", "ipad version", "doesn't fit ipad"]),
        .init(label: "widget requests", sentiment: .featureRequest, signals: ["widget", "lock screen widget", "home screen widget"]),
        .init(label: "shortcut support", sentiment: .featureRequest, signals: ["shortcut", "siri shortcut"]),
    ]

    public func clusterIfNeeded(forApp app: TrackedApp, in context: ModelContext) async throws {
        guard app.ownershipStatus.permitsReviewCollection else {
            throw ReviewAccessError.ownershipNotConfirmed
        }
        try await cluster(reviews: app.reviews, app: app, competitor: nil, in: context)
    }

    public func cluster(reviews: [Review], app: TrackedApp?, competitor: Competitor?, in context: ModelContext) async throws {
        if competitor != nil {
            throw ReviewAccessError.competitorReviewAnalysisUnavailable
        }
        if let app, !app.ownershipStatus.permitsReviewCollection {
            throw ReviewAccessError.ownershipNotConfirmed
        }
        guard reviews.count >= 5 else { return }

        // Wipe existing themes for this owner.
        let existing: [ReviewTheme]
        if let app {
            let appId = app.id
            existing = (try? context.fetch(FetchDescriptor<ReviewTheme>(predicate: #Predicate { $0.app?.id == appId }))) ?? []
        } else if let competitor {
            let cid = competitor.id
            existing = (try? context.fetch(FetchDescriptor<ReviewTheme>(predicate: #Predicate { $0.competitor?.id == cid }))) ?? []
        } else {
            existing = []
        }
        for old in existing { context.delete(old) }

        // Try Foundation Models first, fall back to keyword buckets.
        let themesProduced = await clusterWithFoundationModels(
            reviews: reviews,
            app: app,
            competitor: competitor,
            in: context
        )
        if themesProduced { return }
        clusterWithBuckets(reviews: reviews, app: app, competitor: competitor, in: context)
        try? context.save()
    }

    /// Returns true on success; false if FM is unavailable so callers fall back.
    private func clusterWithFoundationModels(
        reviews: [Review],
        app: TrackedApp?,
        competitor: Competitor?,
        in context: ModelContext
    ) async -> Bool {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else { return false }
        // Batch in chunks of 30 to stay within FM's context window.
        var aggregate: [String: (sentiment: ReviewSentiment, count: Int, samples: [String], lastSeen: Date, reviews: [Review])] = [:]
        for batch in reviews.chunked(into: 30) {
            let prompt = buildClusteringPrompt(reviews: batch)
            let result: FMReviewClustering
            do {
                result = try await FoundationModelsClient.shared.clusterReviews(prompt: prompt)
            } catch {
                return false
            }
            for theme in result.themes {
                let label = theme.label.lowercased()
                let sentiment: ReviewSentiment = {
                    switch theme.sentiment {
                    case .complaint: return .complaint
                    case .praise: return .praise
                    case .featureRequest: return .featureRequest
                    }
                }()
                let lastSeen = batch.map(\.submittedAt).max() ?? .now
                if var existing = aggregate[label] {
                    existing.count += theme.reviewCount
                    existing.samples.append(contentsOf: theme.sampleQuotes)
                    existing.samples = Array(existing.samples.prefix(5))
                    existing.lastSeen = max(existing.lastSeen, lastSeen)
                    aggregate[label] = existing
                } else {
                    aggregate[label] = (sentiment, theme.reviewCount, theme.sampleQuotes, lastSeen, batch)
                }
            }
        }
        guard !aggregate.isEmpty else { return false }
        for (label, value) in aggregate {
            let theme = ReviewTheme(
                label: label,
                sentiment: value.sentiment,
                sampleQuotes: value.samples,
                reviewCount: value.count,
                lastSeenAt: value.lastSeen,
                app: app,
                competitor: competitor
            )
            context.insert(theme)
        }
        try? context.save()
        return true
        #else
        return false
        #endif
    }

    private func buildClusteringPrompt(reviews: [Review]) -> String {
        var lines: [String] = []
        lines.append("Cluster these App Store reviews into 3-7 distinct themes. Skip any theme mentioned in fewer than 3 reviews unless it describes a crash or data loss.")
        lines.append("Reviews (rating | title | body):")
        for review in reviews {
            let title = review.title ?? ""
            let body = String(review.body.prefix(200))
            lines.append("★\(review.rating) | \(title) | \(body)")
        }
        return lines.joined(separator: "\n")
    }

    private func clusterWithBuckets(
        reviews: [Review],
        app: TrackedApp?,
        competitor: Competitor?,
        in context: ModelContext
    ) {
        for bucket in Self.themeBuckets {
            var matched: [Review] = []
            for review in reviews {
                let haystack = (review.title ?? "").lowercased() + " " + review.body.lowercased()
                if bucket.signals.contains(where: { haystack.contains($0) }) {
                    matched.append(review)
                }
            }
            guard matched.count >= 3 else { continue }
            let samples = matched.prefix(3).compactMap { rev -> String in
                String(rev.body.prefix(140))
            }
            let theme = ReviewTheme(
                label: bucket.label,
                sentiment: bucket.sentiment,
                sampleQuotes: Array(samples),
                reviewCount: matched.count,
                lastSeenAt: matched.map(\.submittedAt).max() ?? .now,
                app: app,
                competitor: competitor
            )
            context.insert(theme)
            for review in matched { review.theme = theme }
        }
    }
}
