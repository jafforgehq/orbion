//
//  CompetitorDiscovery.swift
//  Orbion
//
//  After a SERP is fetched, update CompetitorKeywordOverlap rows for the top 50
//  results and recompute Competitor.competitorScore. Mirrors the algorithm in
//  src/inngest/dispatch.ts (runManualRankCheck overlap loop).
//

import Foundation
import SwiftData

public enum CompetitorDiscovery {
    public static func updateOverlaps(forKeyword keyword: TrackedKeyword, results: [ItunesAppResult], in context: ModelContext) async {
        guard let app = keyword.app else { return }
        let appAppStoreId = app.appStoreId
        let country = keyword.country
        let appId = app.id
        let primaryGenre = app.primaryGenre

        for (index, item) in results.prefix(50).enumerated() {
            let externalId = String(item.trackId)
            // Skip the user's own app.
            if externalId == appAppStoreId { continue }

            // Find or create competitor.
            var compFetch = FetchDescriptor<Competitor>(
                predicate: #Predicate {
                    $0.app?.id == appId
                        && $0.externalAppStoreId == externalId
                        && $0.country == country
                }
            )
            compFetch.fetchLimit = 1
            let existing = (try? context.fetch(compFetch))?.first
            let competitor: Competitor
            if let existing {
                competitor = existing
                competitor.name = item.trackName
                competitor.developerName = item.artistName
                competitor.iconUrl = URL(string: item.artworkUrl100 ?? item.artworkUrl60 ?? "")
                competitor.ratingCount = item.userRatingCount
                competitor.primaryGenre = item.primaryGenreName
                competitor.updatedAt = .now
            } else {
                competitor = Competitor(
                    externalAppStoreId: externalId,
                    country: country,
                    name: item.trackName,
                    developerName: item.artistName,
                    iconUrl: URL(string: item.artworkUrl100 ?? item.artworkUrl60 ?? ""),
                    primaryGenre: item.primaryGenreName,
                    ratingCount: item.userRatingCount,
                    app: app
                )
                context.insert(competitor)
            }

            // Find or create overlap row.
            let competitorId = competitor.id
            let trackedKeywordId = keyword.id
            var overlapFetch = FetchDescriptor<CompetitorKeywordOverlap>(
                predicate: #Predicate {
                    $0.competitor?.id == competitorId
                        && $0.trackedKeyword?.id == trackedKeywordId
                }
            )
            overlapFetch.fetchLimit = 1
            let position = index + 1
            if let overlap = (try? context.fetch(overlapFetch))?.first {
                overlap.latestPosition = position
                overlap.bestPosition = min(overlap.bestPosition, position)
                overlap.appearancesCount += 1
                overlap.lastSeenAt = .now
            } else {
                let overlap = CompetitorKeywordOverlap(
                    latestPosition: position,
                    bestPosition: position,
                    appearancesCount: 1,
                    competitor: competitor,
                    trackedKeyword: keyword
                )
                context.insert(overlap)
            }
        }

        // Recompute scores for all competitors of this app.
        let appsCompetitors = (try? context.fetch(FetchDescriptor<Competitor>(
            predicate: #Predicate { $0.app?.id == appId }
        ))) ?? []
        for comp in appsCompetitors {
            let overlaps = comp.overlaps
            let sharedKeywordCount = overlaps.count
            let top10 = overlaps.filter { $0.latestPosition <= 10 }.count
            let top50 = overlaps.filter { $0.latestPosition <= 50 }.count
            let sameCategory = comp.primaryGenre != nil && comp.primaryGenre == primaryGenre
            let score = CompetitorScorer.score(.init(
                sharedKeywordCount: sharedKeywordCount,
                top10Count: top10,
                top50Count: top50,
                sameCategory: sameCategory,
                ratingCount: comp.ratingCount
            ))
            comp.competitorScore = Decimal(score)
        }
    }
}
