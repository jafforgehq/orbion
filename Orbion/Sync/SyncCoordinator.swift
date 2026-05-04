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

        // Seed keyword suggestions using the deterministic heuristic. FM
        // suggestion is async + can take 5–10s when Apple Intelligence is
        // active — blocks the AddApp dialog. The heuristic produces a solid
        // baseline instantly; users can add more via the FM-powered
        // "Suggested from reviews" panel after the first sync.
        for suggestion in KeywordSuggester.suggest(forApp: app) {
            let keyword = TrackedKeyword(
                keyword: suggestion.keyword,
                country: country,
                status: suggestion.relevance >= 0.5 ? .active : .paused,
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
        } catch {
            log.error("Daily refresh failed: \(error.localizedDescription, privacy: .public)")
            progress.lastError = error.localizedDescription
        }

        try? UserSettingsRepository.update(in: context) { $0.lastSyncedAt = .now }
    }

    private func rankTrackingSweep(context: ModelContext) async throws {
        progress.currentStep = .rankTracking

        let notificationsOn = (UserSettingsRepository.current(in: context)).notificationsEnabled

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
                    // Compare against the most recent previous ranking for
                    // this keyword to detect crashes BEFORE inserting the new
                    // row (so .first on the sorted list returns the prior).
                    let previous = keyword.rankings
                        .sorted { $0.checkedAt > $1.checkedAt }
                        .first { $0.position != nil }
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
                    if notificationsOn,
                       let prev = previous?.position,
                       let now = rank.position,
                       now - prev >= 20 {
                        await NotificationManager.shared.notifyRankCrash(
                            keyword: keyword.keyword,
                            appName: app.name,
                            fromPosition: prev,
                            toPosition: now
                        )
                    }
                    await CompetitorDiscovery.updateOverlaps(forKeyword: keyword, results: results, in: context)
                }
                try? context.save()
            } catch {
                log.error("Rank sweep failed for \(first.keyword): \(error.localizedDescription, privacy: .public)")
            }
            progress.processedCount += 1
        }
    }

    /// Auto-discovered competitors fan out per active keyword × top-50 SERP =
    /// often hundreds of rows. We don't need to snapshot every long-tail one;
    /// the gap analyzer + competitor tab already use the top-N by score.
    private static let maxCompetitorMetadataPerApp = 30

    private func metadataSnapshotSweep(context: ModelContext) async throws {
        progress.currentStep = .metadata
        progress.processedCount = 0

        let appsDescriptor = FetchDescriptor<TrackedApp>()
        let apps = (try? context.fetch(appsDescriptor)) ?? []

        // For each app, take only the top-N competitors by score for metadata
        // snapshotting. Bounds total iTunes calls per sweep regardless of how
        // many SERP-discovered competitors accumulate over time.
        var competitors: [Competitor] = []
        for app in apps {
            let top = app.competitors
                .filter { $0.status == .active }
                .sorted { (NSDecimalNumber(decimal: $0.competitorScore).doubleValue) > (NSDecimalNumber(decimal: $1.competitorScore).doubleValue) }
                .prefix(Self.maxCompetitorMetadataPerApp)
            competitors.append(contentsOf: top)
        }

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

        // Detect what's interesting about the change so we can summarize it
        // in the notification (only the first time we see this hash, only when
        // the user has notifications enabled, and only if there's a previous
        // snapshot to compare against).
        let notificationsOn = UserSettingsRepository.current(in: context).notificationsEnabled
        if notificationsOn, let last, last.contentHash != hash {
            var changes: [String] = []
            if last.name != normalized.name { changes.append("name") }
            if last.appDescription != normalized.appDescription { changes.append("description") }
            if last.releaseNotes != normalized.releaseNotes { changes.append("release notes") }
            if last.version != normalized.version { changes.append("version") }
            if !changes.isEmpty,
               let app = comp.app {
                let what = "Updated " + changes.joined(separator: ", ")
                await NotificationManager.shared.notifyCompetitorChange(
                    competitorName: comp.name ?? comp.externalAppStoreId,
                    appName: app.name,
                    what: what
                )
            }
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

    /// Refreshes Apple Search Ads popularity for any active keyword whose
    /// latest sample is older than 7 days. Quietly skips when ASA isn't
    /// connected.
    private func popularitySweep(context: ModelContext) async {
        progress.currentStep = .popularity
        progress.processedCount = 0

        let bundle: SearchAdsCredentialsBundle
        do {
            bundle = try SearchAdsCredentials.bundle(in: context)
        } catch {
            return
        }

        let staleCutoff = Date().addingTimeInterval(-7 * 86_400)
        let allActive = (try? context.fetch(FetchDescriptor<TrackedKeyword>(
            predicate: #Predicate { $0.statusRaw == "active" }
        ))) ?? []

        let stale = allActive.filter { keyword in
            let latest = keyword.popularitySamples
                .filter { $0.providerRaw == PopularityProvider.appleSearchAds.rawValue }
                .max(by: { $0.fetchedAt < $1.fetchedAt })
            return latest == nil || latest!.fetchedAt < staleCutoff
        }
        progress.totalCount = stale.count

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
                if case SearchAdsError.oauthFailed = error {
                    SearchAdsCredentials.disconnect(in: context)
                }
                break
            }
            progress.processedCount += chunk.count
        }
    }

    private func fetchReviews(forApp app: TrackedApp, country: String, in context: ModelContext) async throws {
        let appId = app.id
        let appStoreIdValue = app.appStoreId

        // Existing source IDs to dedupe — covers both RSS and ASC reviews
        // (the source IDs differ but dedupe still works because ASC IDs are
        // namespaced as well).
        var existingFetch = FetchDescriptor<Review>(
            predicate: #Predicate { $0.app?.id == appId && $0.externalAppStoreId == appStoreIdValue && $0.country == country }
        )
        existingFetch.fetchLimit = 5000
        let existing = (try? context.fetch(existingFetch)) ?? []
        let existingIds = Set(existing.map(\.sourceReviewId))

        var newOneStars = 0
        let fetched = try await reviews.fetchRecent(appStoreId: app.appStoreId, country: country, pageCount: 5)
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
            if review.rating == 1 { newOneStars += 1 }
        }
        try? context.save()

        if newOneStars > 0,
           UserSettingsRepository.current(in: context).notificationsEnabled {
            await NotificationManager.shared.notifyOneStarReviews(count: newOneStars, appName: app.name)
        }
    }
}
