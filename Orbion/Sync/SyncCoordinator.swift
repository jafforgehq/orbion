//
//  SyncCoordinator.swift
//  Orbion
//
//  Orchestrates the daily refresh: rank tracking, metadata snapshots, reviews.
//  Ported from src/inngest/dispatch.ts (runImportApp, runManualRankCheck, etc.)
//

import Foundation
import SwiftData
import OSLog

enum SyncStep: String, Sendable, CaseIterable {
    case rankTracking = "Checking rankings"
    case metadata = "Snapshotting metadata"
    case reviews = "Fetching reviews"
    case popularity = "Refreshing keyword popularity"
}

@Observable
@MainActor
final class SyncProgress {
    var isRunning = false
    var currentStep: SyncStep?
    var processedCount = 0
    var totalCount = 0
    var lastError: String?
    var lastCompletedAt: Date?
}

@MainActor
final class SyncCoordinator {
    static let shared = SyncCoordinator()

    let progress = SyncProgress()

    private let log = Logger(subsystem: "app.orbion", category: "sync")
    private let lookup = iTunesLookupClient.shared
    private let search = iTunesSearchClient.shared
    private let reviews = iTunesReviewsClient.shared

    /// Imports a new app: lookup, persist, and seed an initial metadata snapshot.
    func importApp(input: AppStoreInput, fallbackCountry: String, into context: ModelContext) async throws -> TrackedApp {
        let country = (input.country ?? fallbackCountry).lowercased()
        let (result, raw) = try await lookup.lookup(appStoreId: input.appStoreId, country: country)

        let app = TrackedApp(
            appStoreId: String(result.trackId),
            bundleId: result.bundleId,
            name: result.trackName,
            developerName: result.artistName,
            developerId: result.artistId.map(String.init),
            appStoreUrl: result.trackViewUrl.flatMap(URL.init(string:)),
            iconUrl: URL(string: result.artworkUrl512 ?? result.artworkUrl100 ?? result.artworkUrl60 ?? ""),
            primaryGenre: result.primaryGenreName,
            secondaryGenre: result.genres?.dropFirst().first,
            price: result.price.map { Decimal($0) },
            currency: result.currency,
            averageRating: result.averageUserRating.map { Decimal($0) },
            ratingCount: result.userRatingCount,
            version: result.version,
            country: country,
            rawJSON: raw
        )
        context.insert(app)

        // Seed an initial metadata snapshot.
        let normalized = MetadataDiffer.normalize(result)
        let snapshot = AppMetadataSnapshot(
            externalAppStoreId: String(result.trackId),
            country: country,
            name: normalized.name,
            subtitle: nil,
            appDescription: normalized.appDescription,
            releaseNotes: normalized.releaseNotes,
            version: normalized.version,
            iconUrl: normalized.iconUrl,
            screenshotUrls: normalized.screenshotUrls,
            averageRating: normalized.averageRating.map { Decimal($0) },
            ratingCount: normalized.ratingCount,
            price: normalized.price.map { Decimal($0) },
            currency: normalized.currency,
            rawJSON: raw,
            contentHash: MetadataDiffer.contentHash(normalized),
            app: app
        )
        context.insert(snapshot)

        // Seed paused keyword suggestions so the user can review and activate them.
        for suggestion in KeywordSuggester.suggest(forApp: app) {
            let keyword = TrackedKeyword(
                keyword: suggestion.keyword,
                country: country,
                status: .paused,
                addedManually: false,
                notes: "Suggested: \(suggestion.reason)",
                app: app
            )
            context.insert(keyword)
        }

        try? context.save()
        return app
    }

    /// Single-keyword rank check for a single app. Used by "Check now".
    func checkRank(for keyword: TrackedKeyword, in context: ModelContext) async throws -> KeywordRanking {
        guard let app = keyword.app else {
            throw NSError(domain: "Orbion", code: 1, userInfo: [NSLocalizedDescriptionKey: "Keyword has no associated app"])
        }
        let (results, raw) = try await search.search(term: keyword.keyword, country: keyword.country)
        let rank = iTunesSearchClient.findAppRank(in: results, targetAppStoreId: app.appStoreId)

        let appIds = results.map { String($0.trackId) }
        let snapshot = SerpSnapshot(
            keyword: keyword.keyword,
            country: keyword.country,
            resultLimit: 200,
            resultAppIds: appIds,
            resultHash: Hashing.sha256(joining: appIds),
            rawJSON: raw
        )
        context.insert(snapshot)

        // Persist top-N results for downstream competitor discovery.
        for (index, item) in results.prefix(50).enumerated() {
            let serpResult = SerpResult(
                externalAppStoreId: String(item.trackId),
                position: index + 1,
                name: item.trackName,
                developerName: item.artistName,
                iconUrl: URL(string: item.artworkUrl100 ?? item.artworkUrl60 ?? ""),
                averageRating: item.averageUserRating.map { Decimal($0) },
                ratingCount: item.userRatingCount,
                snapshot: snapshot
            )
            context.insert(serpResult)
        }

        let ranking = KeywordRanking(
            keyword: keyword.keyword,
            country: keyword.country,
            position: rank.position,
            isFound: rank.isFound,
            resultLimit: rank.resultLimit,
            trackedKeyword: keyword,
            app: app
        )
        context.insert(ranking)

        await CompetitorDiscovery.updateOverlaps(forKeyword: keyword, results: results, in: context)
        try? context.save()
        return ranking
    }

    /// Daily refresh — fans out one search per unique (keyword, country) pair.
    func runDailyRefresh(context: ModelContext) async {
        progress.isRunning = true
        progress.lastError = nil
        progress.processedCount = 0
        defer {
            progress.isRunning = false
            progress.currentStep = nil
            progress.lastCompletedAt = .now
        }

        do {
            try await rankTrackingSweep(context: context)
            try await metadataSnapshotSweep(context: context)
            try await reviewSweep(context: context)
            await popularitySweep(context: context)
            await demandIndexSweep(context: context)
            await redditSignalSweep(context: context)
        } catch {
            log.error("Daily refresh failed: \(error.localizedDescription, privacy: .public)")
            progress.lastError = error.localizedDescription
        }

        try? UserSettingsRepository.update(in: context) { $0.lastSyncedAt = .now }
    }

    private func rankTrackingSweep(context: ModelContext) async throws {
        progress.currentStep = .rankTracking

        let descriptor = FetchDescriptor<TrackedKeyword>(
            predicate: #Predicate { $0.statusRaw == "active" }
        )
        let keywords = (try? context.fetch(descriptor)) ?? []

        // Group by (keyword, country) so multiple apps tracking the same keyword share one search.
        let grouped = Dictionary(grouping: keywords) { "\($0.keyword)|\($0.country)" }
        progress.totalCount = grouped.count
        progress.processedCount = 0

        for (_, group) in grouped {
            guard let first = group.first else { continue }
            do {
                let (results, raw) = try await search.search(term: first.keyword, country: first.country)
                let appIds = results.map { String($0.trackId) }
                let snapshot = SerpSnapshot(
                    keyword: first.keyword,
                    country: first.country,
                    resultLimit: 200,
                    resultAppIds: appIds,
                    resultHash: Hashing.sha256(joining: appIds),
                    rawJSON: raw
                )
                context.insert(snapshot)
                for (index, item) in results.prefix(50).enumerated() {
                    context.insert(SerpResult(
                        externalAppStoreId: String(item.trackId),
                        position: index + 1,
                        name: item.trackName,
                        developerName: item.artistName,
                        iconUrl: URL(string: item.artworkUrl100 ?? item.artworkUrl60 ?? ""),
                        averageRating: item.averageUserRating.map { Decimal($0) },
                        ratingCount: item.userRatingCount,
                        snapshot: snapshot
                    ))
                }
                for keyword in group {
                    guard let app = keyword.app else { continue }
                    let rank = iTunesSearchClient.findAppRank(in: results, targetAppStoreId: app.appStoreId)
                    let ranking = KeywordRanking(
                        keyword: keyword.keyword,
                        country: keyword.country,
                        position: rank.position,
                        isFound: rank.isFound,
                        resultLimit: rank.resultLimit,
                        trackedKeyword: keyword,
                        app: app
                    )
                    context.insert(ranking)
                    await CompetitorDiscovery.updateOverlaps(forKeyword: keyword, results: results, in: context)
                }
                try? context.save()
            } catch {
                log.error("Rank sweep failed for \(first.keyword): \(error.localizedDescription, privacy: .public)")
            }
            progress.processedCount += 1
        }
    }

    private func metadataSnapshotSweep(context: ModelContext) async throws {
        progress.currentStep = .metadata
        progress.processedCount = 0

        let appsDescriptor = FetchDescriptor<TrackedApp>()
        let apps = (try? context.fetch(appsDescriptor)) ?? []
        let competitorDescriptor = FetchDescriptor<Competitor>(
            predicate: #Predicate { $0.statusRaw == "active" }
        )
        let competitors = (try? context.fetch(competitorDescriptor)) ?? []

        progress.totalCount = apps.count + competitors.count

        for app in apps {
            try? await snapshotMetadata(forApp: app, in: context)
            progress.processedCount += 1
        }
        for comp in competitors {
            try? await snapshotMetadata(forCompetitor: comp, in: context)
            progress.processedCount += 1
        }
    }

    private func snapshotMetadata(forApp app: TrackedApp, in context: ModelContext) async throws {
        let (result, raw) = try await lookup.lookup(appStoreId: app.appStoreId, country: app.country)
        let normalized = MetadataDiffer.normalize(result)
        let hash = MetadataDiffer.contentHash(normalized)

        // Skip if hash matches the most recent snapshot AND it's < 20 hours old.
        let appId = app.id
        var fetch = FetchDescriptor<AppMetadataSnapshot>(
            predicate: #Predicate { $0.app?.id == appId }
        )
        fetch.sortBy = [SortDescriptor(\.fetchedAt, order: .reverse)]
        fetch.fetchLimit = 1
        let last = try? context.fetch(fetch).first
        if let last, last.contentHash == hash, last.fetchedAt > Date().addingTimeInterval(-20 * 3600) {
            return
        }

        let snap = AppMetadataSnapshot(
            externalAppStoreId: app.appStoreId,
            country: app.country,
            name: normalized.name,
            appDescription: normalized.appDescription,
            releaseNotes: normalized.releaseNotes,
            version: normalized.version,
            iconUrl: normalized.iconUrl,
            screenshotUrls: normalized.screenshotUrls,
            averageRating: normalized.averageRating.map { Decimal($0) },
            ratingCount: normalized.ratingCount,
            price: normalized.price.map { Decimal($0) },
            currency: normalized.currency,
            rawJSON: raw,
            contentHash: hash,
            app: app
        )
        context.insert(snap)

        // Update top-level app fields too.
        app.name = result.trackName
        app.iconUrl = normalized.iconUrl
        app.version = result.version
        app.averageRating = result.averageUserRating.map { Decimal($0) }
        app.ratingCount = result.userRatingCount
        app.updatedAt = .now
        try? context.save()
    }

    private func snapshotMetadata(forCompetitor comp: Competitor, in context: ModelContext) async throws {
        let (result, raw) = try await lookup.lookup(appStoreId: comp.externalAppStoreId, country: comp.country)
        let normalized = MetadataDiffer.normalize(result)
        let hash = MetadataDiffer.contentHash(normalized)

        let compId = comp.id
        var fetch = FetchDescriptor<AppMetadataSnapshot>(
            predicate: #Predicate { $0.competitor?.id == compId }
        )
        fetch.sortBy = [SortDescriptor(\.fetchedAt, order: .reverse)]
        fetch.fetchLimit = 1
        let last = try? context.fetch(fetch).first
        if let last, last.contentHash == hash, last.fetchedAt > Date().addingTimeInterval(-20 * 3600) {
            return
        }

        let snap = AppMetadataSnapshot(
            externalAppStoreId: comp.externalAppStoreId,
            country: comp.country,
            name: normalized.name,
            appDescription: normalized.appDescription,
            releaseNotes: normalized.releaseNotes,
            version: normalized.version,
            iconUrl: normalized.iconUrl,
            screenshotUrls: normalized.screenshotUrls,
            averageRating: normalized.averageRating.map { Decimal($0) },
            ratingCount: normalized.ratingCount,
            price: normalized.price.map { Decimal($0) },
            currency: normalized.currency,
            rawJSON: raw,
            contentHash: hash,
            competitor: comp
        )
        context.insert(snap)
        comp.name = result.trackName
        comp.iconUrl = normalized.iconUrl
        comp.ratingCount = result.userRatingCount
        comp.updatedAt = .now
        try? context.save()
    }

    /// Hits Reddit's public search for each active keyword and stores the
    /// recommendation-intent mention count as a popularity sample. Refreshes
    /// every 7 days per keyword. Throttled with a 1-second pause between calls
    /// to stay polite with Reddit's unauthenticated rate limits.
    private func redditSignalSweep(context: ModelContext) async {
        let staleCutoff = Date().addingTimeInterval(-7 * 86_400)
        let active = (try? context.fetch(FetchDescriptor<TrackedKeyword>(
            predicate: #Predicate { $0.statusRaw == "active" }
        ))) ?? []

        let stale = active.filter { keyword in
            let latest = keyword.popularitySamples
                .filter { $0.providerRaw == PopularityProvider.redditSignal.rawValue }
                .max(by: { $0.fetchedAt < $1.fetchedAt })
            return latest == nil || latest!.fetchedAt < staleCutoff
        }

        for keyword in stale {
            let query = RedditDemandSignalAggregator.recommendationQuery(for: keyword.keyword)
            do {
                let count = try await RedditClient.shared.searchCount(query: query, windowDays: 90)
                let score = RedditDemandSignalAggregator.score(mentions: count)
                let row = KeywordPopularity(
                    keyword: keyword.keyword,
                    country: keyword.country,
                    popularityScore: score,
                    fetchedAt: .now,
                    provider: .redditSignal,
                    trackedKeyword: keyword
                )
                context.insert(row)
                try? context.save()
            } catch {
                log.notice("Reddit signal lookup failed for \(keyword.keyword, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
            // Rate-limit politely: ~1 req/sec.
            try? await Task.sleep(nanoseconds: 1_100_000_000)
        }
    }

    /// Computes Orbion's SERP-derived Demand Index for every active keyword
    /// after the latest rank sweep. Free, country-agnostic — works wherever
    /// iTunes Search works.
    private func demandIndexSweep(context: ModelContext) async {
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        let active = (try? context.fetch(FetchDescriptor<TrackedKeyword>(
            predicate: #Predicate { $0.statusRaw == "active" }
        ))) ?? []

        for keyword in active {
            // Skip if we already scored within the last 24h.
            if let latest = keyword.popularitySamples
                .filter({ $0.providerRaw == PopularityProvider.orbionDemandIndex.rawValue })
                .max(by: { $0.fetchedAt < $1.fetchedAt }),
               latest.fetchedAt > cutoff
            {
                continue
            }
            let kwString = keyword.keyword
            let countryString = keyword.country
            var fetch = FetchDescriptor<SerpSnapshot>(
                predicate: #Predicate { $0.keyword == kwString && $0.country == countryString }
            )
            fetch.sortBy = [SortDescriptor(\.fetchedAt, order: .reverse)]
            fetch.fetchLimit = 1
            guard let snapshot = try? context.fetch(fetch).first, !snapshot.results.isEmpty else { continue }

            let breakdown = DemandIndexScorer.score(keyword: keyword.keyword, results: snapshot.results)
            let row = KeywordPopularity(
                keyword: keyword.keyword,
                country: keyword.country,
                popularityScore: breakdown.total,
                fetchedAt: .now,
                provider: .orbionDemandIndex,
                trackedKeyword: keyword
            )
            context.insert(row)
        }
        try? context.save()
    }

    /// Refreshes Apple Search Ads popularity for any tracked keyword whose latest
    /// sample is older than 7 days (or has none). Apple updates popularity daily;
    /// 7-day cache keeps us well under their rate limits while staying fresh.
    private func popularitySweep(context: ModelContext) async {
        progress.currentStep = .popularity
        progress.processedCount = 0

        let bundle: SearchAdsCredentialsBundle
        do {
            bundle = try SearchAdsCredentials.bundle(in: context)
        } catch {
            // Not connected → quietly skip.
            return
        }

        let staleCutoff = Date().addingTimeInterval(-7 * 86_400)
        let allActive = (try? context.fetch(FetchDescriptor<TrackedKeyword>(
            predicate: #Predicate { $0.statusRaw == "active" }
        ))) ?? []

        let stale = allActive.filter { keyword in
            let latest = keyword.popularitySamples.max(by: { $0.fetchedAt < $1.fetchedAt })
            return latest == nil || latest!.fetchedAt < staleCutoff
        }
        progress.totalCount = stale.count

        // Batch by 50; the API doesn't document a strict cap but stays generous well under that.
        for chunk in stale.chunked(into: 50) {
            let request = chunk.map { kw in
                PopularityKeyword(
                    text: kw.keyword,
                    countryCode: kw.country.uppercased(),
                    languageCode: nil
                )
            }
            do {
                let rows = try await SearchAdsClient.shared.popularity(keywords: request, credentials: bundle)
                for (kw, row) in zip(chunk, rows) {
                    guard let popularity = row.popularity else { continue }
                    let bidLow = row.bidAmount?.amount.flatMap { Decimal(string: $0) }
                    let popularityRow = KeywordPopularity(
                        keyword: kw.keyword,
                        country: kw.country,
                        popularityScore: popularity,
                        bidLow: bidLow,
                        bidHigh: bidLow,
                        provider: .appleSearchAds,
                        trackedKeyword: kw
                    )
                    context.insert(popularityRow)
                }
                try? context.save()
            } catch {
                log.error("Popularity batch failed: \(error.localizedDescription, privacy: .public)")
                // If the credentials are no longer valid, mark disconnected so the UI shows the banner.
                if case SearchAdsError.oauthFailed = error {
                    SearchAdsCredentials.disconnect(in: context)
                }
                break
            }
            progress.processedCount += chunk.count
        }
    }

    private func reviewSweep(context: ModelContext) async throws {
        progress.currentStep = .reviews
        progress.processedCount = 0

        let apps = (try? context.fetch(FetchDescriptor<TrackedApp>())) ?? []
        progress.totalCount = apps.count

        for app in apps {
            try? await fetchReviews(forApp: app, country: app.country, in: context)
            progress.processedCount += 1
        }
    }

    private func fetchReviews(forApp app: TrackedApp, country: String, in context: ModelContext) async throws {
        let fetched = try await reviews.fetchRecent(appStoreId: app.appStoreId, country: country, pageCount: 5)
        let appId = app.id

        // Existing source IDs to dedupe.
        let appStoreIdValue = app.appStoreId
        var existingFetch = FetchDescriptor<Review>(
            predicate: #Predicate { $0.app?.id == appId && $0.externalAppStoreId == appStoreIdValue && $0.country == country }
        )
        existingFetch.fetchLimit = 1000
        let existing = (try? context.fetch(existingFetch)) ?? []
        let existingIds = Set(existing.map(\.sourceReviewId))

        for review in fetched where !existingIds.contains(review.sourceReviewId) {
            context.insert(Review(
                externalAppStoreId: app.appStoreId,
                country: country,
                sourceReviewId: review.sourceReviewId,
                title: review.title,
                body: review.body,
                rating: review.rating,
                authorName: review.authorName,
                appVersion: review.appVersion,
                submittedAt: review.submittedAt,
                app: app
            ))
        }
        try? context.save()
    }
}
