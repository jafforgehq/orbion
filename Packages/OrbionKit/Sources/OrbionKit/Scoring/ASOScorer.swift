//
//  ASOScorer.swift
//  Orbion
//
//  Composite 0-100 health metric for a tracked app's ASO. Pure deterministic
//  function over the data Orbion already collects - no API calls. Used by
//  OverviewTab as a single number plus a per-category breakdown.
//

import Foundation

public struct ASOScoreSection: Sendable, Identifiable {
    public let id = UUID()
    public let title: String
    public let earned: Int
    public let max: Int
    public let detail: String
    public var ratio: Double { max == 0 ? 0 : Double(earned) / Double(max) }
}

public struct ASOScoreResult: Sendable {
    public let overall: Int            // 0-100
    public let sections: [ASOScoreSection]
    public let lowestSection: ASOScoreSection?
}

public enum ASOScorer {
    /// Each section's `max` adds up to 100. Tweak weights here to rebalance.
    public static let weights: (titleKeywords: Int, descriptionDensity: Int, top10Coverage: Int, ratings: Int, localization: Int)
        = (25, 20, 25, 15, 15)

    public static func score(for app: TrackedApp) -> ASOScoreResult {
        let titleSection = titleKeywordSection(app: app)
        let descSection = descriptionDensitySection(app: app)
        let coverageSection = top10CoverageSection(app: app)
        let ratingsSection = ratingsSection(app: app)
        let localizationSection = localizationSection(app: app)

        let sections = [titleSection, descSection, coverageSection, ratingsSection, localizationSection]
        let total = sections.reduce(0) { $0 + $1.earned }
        let lowest = sections.min { $0.ratio < $1.ratio }

        return ASOScoreResult(overall: total, sections: sections, lowestSection: lowest)
    }

    // MARK: - Sections

    private static func titleKeywordSection(app: TrackedApp) -> ASOScoreSection {
        let activeKeywords = app.trackedKeywords
            .filter { $0.status == .active }
            .map { $0.keyword.lowercased() }
        guard !activeKeywords.isEmpty else {
            return ASOScoreSection(
                title: "Title keyword presence",
                earned: 0, max: weights.titleKeywords,
                detail: "No active keywords yet - track a few first."
            )
        }
        let titleLower = app.name.lowercased()
        let present = activeKeywords.filter { titleLower.contains($0) }.count
        // Reward up to top-3 keywords in title (more is unlikely + sketchy).
        let cappedPresent = min(present, 3)
        let ratio = Double(cappedPresent) / 3.0
        let earned = Int((ratio * Double(weights.titleKeywords)).rounded())
        let detail: String
        if present == 0 {
            detail = "None of your tracked keywords appear in the app title."
        } else {
            detail = "\(present) tracked keyword\(present == 1 ? "" : "s") found in the title."
        }
        return ASOScoreSection(
            title: "Title keyword presence",
            earned: earned, max: weights.titleKeywords,
            detail: detail
        )
    }

    private static func descriptionDensitySection(app: TrackedApp) -> ASOScoreSection {
        let activeKeywords = app.trackedKeywords
            .filter { $0.status == .active }
            .map { $0.keyword.lowercased() }
        let snapshot = app.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }.first
        guard let descLower = snapshot?.appDescription?.lowercased(), !descLower.isEmpty else {
            return ASOScoreSection(
                title: "Description keyword density",
                earned: 0, max: weights.descriptionDensity,
                detail: "No description in latest snapshot - wait for a sync to pull it."
            )
        }
        guard !activeKeywords.isEmpty else {
            return ASOScoreSection(
                title: "Description keyword density",
                earned: 0, max: weights.descriptionDensity,
                detail: "No active keywords yet - track a few first."
            )
        }
        let present = activeKeywords.filter { descLower.contains($0) }.count
        let ratio = min(1.0, Double(present) / Double(activeKeywords.count))
        let earned = Int((ratio * Double(weights.descriptionDensity)).rounded())
        return ASOScoreSection(
            title: "Description keyword density",
            earned: earned, max: weights.descriptionDensity,
            detail: "\(present) of \(activeKeywords.count) tracked keywords appear in the description."
        )
    }

    private static func top10CoverageSection(app: TrackedApp) -> ASOScoreSection {
        let active = app.trackedKeywords.filter { $0.status == .active }
        guard !active.isEmpty else {
            return ASOScoreSection(
                title: "Top-10 coverage",
                earned: 0, max: weights.top10Coverage,
                detail: "No active keywords yet."
            )
        }
        let inTop10 = active.filter { kw in
            guard let latest = kw.rankings.sorted(by: { $0.checkedAt > $1.checkedAt }).first,
                  let pos = latest.position else { return false }
            return pos <= 10
        }.count
        let ratio = Double(inTop10) / Double(active.count)
        let earned = Int((ratio * Double(weights.top10Coverage)).rounded())
        return ASOScoreSection(
            title: "Top-10 coverage",
            earned: earned, max: weights.top10Coverage,
            detail: "\(inTop10) of \(active.count) tracked keywords were observed in the first 10 Apple Search results."
        )
    }

    private static func ratingsSection(app: TrackedApp) -> ASOScoreSection {
        let ratingCount = app.ratingCount ?? 0
        let avg = app.averageRating.map { NSDecimalNumber(decimal: $0).doubleValue } ?? 0
        // Volume scoring: log-scale, full credit at 10k+ ratings.
        let volumeScore: Double
        if ratingCount >= 10_000 { volumeScore = 1.0 }
        else if ratingCount >= 1_000 { volumeScore = 0.8 }
        else if ratingCount >= 100 { volumeScore = 0.5 }
        else if ratingCount >= 10 { volumeScore = 0.25 }
        else { volumeScore = 0.0 }
        // Quality scoring: 4.5+ = full credit, 4.0-4.5 = 0.7, etc.
        let qualityScore: Double
        if avg >= 4.5 { qualityScore = 1.0 }
        else if avg >= 4.0 { qualityScore = 0.7 }
        else if avg >= 3.5 { qualityScore = 0.4 }
        else if avg >= 3.0 { qualityScore = 0.2 }
        else { qualityScore = 0.0 }
        let blended = (volumeScore * 0.6 + qualityScore * 0.4)
        let earned = Int((blended * Double(weights.ratings)).rounded())
        let detail = "\(ratingCount.formatted()) ratings · \(String(format: "%.1f", avg)) average."
        return ASOScoreSection(
            title: "Ratings strength",
            earned: earned, max: weights.ratings,
            detail: detail
        )
    }

    private static func localizationSection(app: TrackedApp) -> ASOScoreSection {
        // Use the unique countries we have rank data for as a proxy for
        // localization breadth (we don't have ASC API access to true locales).
        let trackedCountries = Set(app.trackedKeywords
            .filter { $0.status != .deleted }
            .map { $0.country.lowercased() })
        let count = trackedCountries.count
        // Full credit at 5+ markets - beyond that is mostly diminishing returns
        // for an indie dev.
        let cappedCount = min(count, 5)
        let ratio = Double(cappedCount) / 5.0
        let earned = Int((ratio * Double(weights.localization)).rounded())
        let detail: String
        if count <= 1 {
            detail = "Tracking only \(count) storefront - adding 2-3 more provides broader international observations."
        } else {
            detail = "Tracking \(count) market\(count == 1 ? "" : "s")."
        }
        return ASOScoreSection(
            title: "Market breadth",
            earned: earned, max: weights.localization,
            detail: detail
        )
    }
}
