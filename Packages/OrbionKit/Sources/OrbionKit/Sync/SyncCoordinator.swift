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

public enum SyncStep: String, Sendable, CaseIterable {
    case storage = "Saving observations"
    case rankTracking = "Checking observed positions"
    case metadata = "Snapshotting metadata"
    case reviews = "Fetching reviews"
    case appleCharts = "Recording official Apple charts"
    case appleAdsPopularity = "Fetching Apple Ads popularity"
}

public struct SyncIssue: Identifiable, Sendable {
    public let id = UUID()
    public let step: SyncStep
    public let subject: String
    public let message: String
}

@Observable
@MainActor
public final class SyncProgress {
    public var isRunning = false
    public var currentStep: SyncStep?
    public var processedCount = 0
    public var totalCount = 0
    public var lastError: String?
    public var lastCompletedAt: Date?
    public var issues: [SyncIssue] = []

    public var hasIssues: Bool { !issues.isEmpty }

    public var issueSummary: String? {
        guard !issues.isEmpty else { return nil }
        let plural = issues.count == 1 ? "issue" : "issues"
        let details = issues.prefix(3)
            .map { "\($0.subject): \($0.message)" }
            .joined(separator: "; ")
        let remaining = issues.count > 3 ? "; plus \(issues.count - 3) more" : ""
        return "Sync completed with \(issues.count) collection \(plural). \(details)\(remaining). Existing observations for those sources may be older."
    }
}

@MainActor
public final class SyncCoordinator {
    public static let shared = SyncCoordinator()

    public let progress = SyncProgress()

    private let log = Logger(subsystem: "app.orbion", category: "sync")
    private let lookup = iTunesLookupClient.shared
    private let search = iTunesSearchClient.shared
    private let reviews = iTunesReviewsClient.shared
    private let appleCharts = AppleChartsClient.shared

    /// Imports a new app: lookup, persist, and seed an initial metadata snapshot.
    public func importApp(
        input: AppStoreInput,
        fallbackCountry: String,
        ownershipStatus: AppOwnershipStatus = .unverified,
        into context: ModelContext
    ) async throws -> TrackedApp {
        let country = (input.country ?? fallbackCountry).lowercased()
        let (result, raw) = try await lookup.lookup(appStoreId: input.appStoreId, country: country)
        let settings = UserSettingsRepository.current(in: context)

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
            ownershipStatus: ownershipStatus,
            rawJSON: DataRetentionManager.payload(raw, settings: settings)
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
            rawJSON: DataRetentionManager.payload(raw, settings: settings),
            contentHash: MetadataDiffer.contentHash(normalized),
            app: app
        )
        context.insert(snapshot)

        // Seed keyword suggestions using the deterministic heuristic. FM
        // suggestion is async + can take 5-10s when Apple Intelligence is
        // active - blocks the AddApp dialog. The heuristic produces a solid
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

        try context.save()
        return app
    }

    /// Single-keyword rank check for a single app. Used by "Check now".
    public func checkRank(for keyword: TrackedKeyword, in context: ModelContext) async throws -> KeywordRanking {
        guard let app = keyword.app else {
            throw NSError(domain: "Orbion", code: 1, userInfo: [NSLocalizedDescriptionKey: "Keyword has no associated app"])
        }
        let (results, raw) = try await search.search(term: keyword.keyword, country: keyword.country)
        let rank = iTunesSearchClient.findAppRank(in: results, targetAppStoreId: app.appStoreId)

        let appIds = results.map { String($0.trackId) }
        let settings = UserSettingsRepository.current(in: context)
        let snapshot = SerpSnapshot(
            keyword: keyword.keyword,
            country: keyword.country,
            resultLimit: 200,
            resultAppIds: appIds,
            resultHash: Hashing.sha256(joining: appIds),
            rawJSON: DataRetentionManager.payload(raw, settings: settings)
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
        try context.save()
        return ranking
    }

    /// Daily refresh - fans out one search per unique (keyword, country) pair.
    public func runDailyRefresh(context: ModelContext) async {
        // Re-entrancy guard. Every entry point funnels here (⌘R, launch
        // auto-sync, Sync Now buttons, post-import kick), and only some of the
        // buttons disable themselves while a sync runs. Overlapping runs would
        // insert duplicate snapshot/ranking rows for the same instant and race
        // on the shared progress object, so the guard lives here rather than
        // at N call sites. isRunning is only mutated on the main actor, and
        // there is no suspension between the check and the set.
        guard !progress.isRunning else { return }
        progress.isRunning = true
        progress.lastError = nil
        progress.issues = []
        progress.processedCount = 0
        let startedAt = Date()
        defer {
            progress.isRunning = false
            progress.currentStep = nil
            progress.lastCompletedAt = .now
        }

        do {
            progress.currentStep = .storage
            try UserSettingsRepository.update(in: context) {
                $0.lastSyncAttemptAt = startedAt
                $0.lastSyncIssueSummary = nil
            }
            try await rankTrackingSweep(context: context)
            try await metadataSnapshotSweep(context: context)
            // After every metadata snapshot, check whether any pending rewrite
            // candidates have been adopted on the live App Store listing.
            await AdoptionDetector.detectAdoptions(in: context)
            try await reviewSweep(context: context)
            await appleChartSweep(context: context)
            progress.currentStep = .rankTracking
            try await serpCompetitionSweep(context: context)
            try await appleAdsPopularitySweep(context: context)
            // Score outcomes last - after we have the freshest ranks, the
            // 7/14/28-day windows reflect post-adoption movement accurately.
            await OutcomeScorer.score(in: context)
        } catch {
            recordIssue(step: progress.currentStep ?? .metadata, subject: "Sync", error: error)
            progress.lastError = error.localizedDescription
        }

        let settings = UserSettingsRepository.current(in: context)
        _ = DataRetentionManager.prune(in: context, settings: settings)
        let completedAt = Date.now
        let previousSuccess = settings.lastSyncedAt
        settings.lastSyncAttemptAt = completedAt
        settings.lastSyncIssueSummary = progress.issueSummary
        if !progress.hasIssues { settings.lastSyncedAt = completedAt }
        do {
            try context.save()
        } catch {
            // A failed commit must not delay the next attempt by a whole day.
            settings.lastSyncedAt = previousSuccess
            recordIssue(step: .storage, subject: "Local database", error: error)
            settings.lastSyncIssueSummary = progress.issueSummary
        }
        progress.lastError = progress.issueSummary
    }

    private func recordIssue(step: SyncStep, subject: String, error: Error) {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        log.error("\(step.rawValue, privacy: .public) failed for \(subject, privacy: .public): \(message, privacy: .public)")
        progress.issues.append(SyncIssue(step: step, subject: subject, message: message))
    }

    private func rankTrackingSweep(context: ModelContext) async throws {
        progress.currentStep = .rankTracking

        let notificationsOn = (UserSettingsRepository.current(in: context)).notificationsEnabled

        let descriptor = FetchDescriptor<TrackedKeyword>(
            predicate: #Predicate { $0.statusRaw == "active" }
        )
        let keywords = try context.fetch(descriptor)

        // Group by (keyword, country) so multiple apps tracking the same keyword share one search.
        let grouped = Dictionary(grouping: keywords) { "\($0.keyword)|\($0.country)" }
        progress.totalCount = grouped.count
        progress.processedCount = 0

        for (_, group) in grouped {
            guard let first = group.first else { continue }
            do {
                let (results, raw) = try await search.search(term: first.keyword, country: first.country)
                let appIds = results.map { String($0.trackId) }
                let settings = UserSettingsRepository.current(in: context)
                let snapshot = SerpSnapshot(
                    keyword: first.keyword,
                    country: first.country,
                    resultLimit: 200,
                    resultAppIds: appIds,
                    resultHash: Hashing.sha256(joining: appIds),
                    rawJSON: DataRetentionManager.payload(raw, settings: settings)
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
                try context.save()
            } catch {
                recordIssue(step: .rankTracking, subject: "\(first.keyword) (\(first.country.uppercased()))", error: error)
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
        let apps = try context.fetch(appsDescriptor)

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
            do {
                try await snapshotMetadata(forApp: app, in: context)
            } catch {
                recordIssue(step: .metadata, subject: app.name, error: error)
            }
            progress.processedCount += 1
        }
        for comp in competitors {
            do {
                try await snapshotMetadata(forCompetitor: comp, in: context)
            } catch {
                recordIssue(step: .metadata, subject: comp.name ?? comp.externalAppStoreId, error: error)
            }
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
        let last = try context.fetch(fetch).first
        if let last, last.contentHash == hash, last.fetchedAt > Date().addingTimeInterval(-20 * 3600) {
            return
        }

        // If the user has connected App Store Connect, pull subtitle and the
        // keywords field too - iTunes Lookup doesn't expose those, but they're
        // the two fields the PROVE loop needs in order to auto-confirm
        // subtitle/keywords rewrites without the manual "Mark as shipped" tap.
        var ascSubtitle: String?
        var ascKeywords: String?
        if ASCCredentials.isConfigured {
            if let asc = await ASCMetadataFetcher.fetchLocalized(
                appStoreId: app.appStoreId,
                country: app.country
            ) {
                ascSubtitle = asc.subtitle
                ascKeywords = asc.keywords
            }
        }

        let snap = AppMetadataSnapshot(
            externalAppStoreId: app.appStoreId,
            country: app.country,
            name: normalized.name,
            subtitle: ascSubtitle,
            appDescription: normalized.appDescription,
            keywordsField: ascKeywords,
            releaseNotes: normalized.releaseNotes,
            version: normalized.version,
            iconUrl: normalized.iconUrl,
            screenshotUrls: normalized.screenshotUrls,
            averageRating: normalized.averageRating.map { Decimal($0) },
            ratingCount: normalized.ratingCount,
            price: normalized.price.map { Decimal($0) },
            currency: normalized.currency,
            rawJSON: DataRetentionManager.payload(raw, settings: UserSettingsRepository.current(in: context)),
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
        try context.save()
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
        let last = try context.fetch(fetch).first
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
            rawJSON: DataRetentionManager.payload(raw, settings: UserSettingsRepository.current(in: context)),
            contentHash: hash,
            competitor: comp
        )
        context.insert(snap)
        comp.name = result.trackName
        comp.iconUrl = normalized.iconUrl
        comp.ratingCount = result.userRatingCount
        comp.updatedAt = .now
        try context.save()
    }

    /// Computes a transparent SERP competition signal from an observed Apple
    /// Search response. It is not search volume, market demand, or revenue.
    private func serpCompetitionSweep(context: ModelContext) async throws {
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        let active = try context.fetch(FetchDescriptor<TrackedKeyword>(
            predicate: #Predicate { $0.statusRaw == "active" }
        ))

        for keyword in active {
            // Skip if we already scored within the last 24h.
            if let latest = keyword.popularitySamples
                .filter({ $0.provider == .serpCompetitionSignal })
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
            guard let snapshot = try context.fetch(fetch).first, !snapshot.results.isEmpty else { continue }

            let breakdown = SERPCompetitionScorer.score(keyword: keyword.keyword, results: snapshot.results)
            let row = KeywordPopularity(
                keyword: keyword.keyword,
                country: keyword.country,
                popularityScore: breakdown.total,
                fetchedAt: .now,
                provider: .serpCompetitionSignal,
                trackedKeyword: keyword
            )
            context.insert(row)
        }
        try context.save()
    }

    /// Looks tracked keywords up in Apple's monthly search-term popularity
    /// report, fetched with the user's own Apple Ads credentials. Optional:
    /// silently skipped when no credentials are connected (Apple Ads accounts
    /// are not available in every country). Keywords Apple doesn't cover get
    /// no sample - absence means "below Apple's coverage", not zero.
    private func appleAdsPopularitySweep(context: ModelContext) async throws {
        guard AppleAdsCredentials.isConfigured else { return }
        progress.currentStep = .appleAdsPopularity

        let active = try context.fetch(FetchDescriptor<TrackedKeyword>(
            predicate: #Predicate { $0.statusRaw == "active" }
        ))
        guard !active.isEmpty else { return }

        let byCountry = Dictionary(grouping: active, by: \.country)
        progress.totalCount = byCountry.count
        progress.processedCount = 0

        var sweepState = AppleAdsSweepState.load(in: context)

        for (country, keywords) in byCountry {
            defer { progress.processedCount += 1 }

            // The report is monthly; re-attempting weekly keeps a new month's
            // numbers reasonably current without re-downloading a table that
            // cannot have changed. The skip is keyed on the last *attempt* -
            // not on samples existing - because keywords below Apple's
            // coverage never produce a sample, and keying on samples would
            // re-download the full storefront table on every sync forever.
            // A keyword added since the last attempt re-triggers the fetch so
            // new keywords don't wait out the week.
            let weekAgo = Date().addingTimeInterval(-7 * 86_400)
            if let lastAttempt = sweepState.lastAttemptByCountry[country],
               lastAttempt > weekAgo,
               !keywords.contains(where: { $0.createdAt > lastAttempt })
            {
                continue
            }
            sweepState.lastAttemptByCountry[country] = .now
            sweepState.save(in: context)

            do {
                let table = try await AppleAdsClient.shared.popularityTable(country: country)
                guard !table.isEmpty else { continue }
                for keyword in keywords {
                    guard let entry = table.entry(forKeyword: keyword.keyword) else { continue }
                    context.insert(KeywordPopularity(
                        keyword: keyword.keyword,
                        country: keyword.country,
                        popularityScore: entry.searchPopularity1to100,
                        fetchedAt: .now,
                        provider: .appleAdsPopularity,
                        sourcePeriod: entry.month,
                        trackedKeyword: keyword
                    ))
                }
                try context.save()
            } catch is CancellationError {
                return
            } catch {
                recordIssue(step: .appleAdsPopularity, subject: country.uppercased(), error: error)
            }
        }
    }

    private func reviewSweep(context: ModelContext) async throws {
        progress.currentStep = .reviews
        progress.processedCount = 0

        let apps = try context.fetch(FetchDescriptor<TrackedApp>())
            .filter { $0.ownershipStatus.permitsReviewCollection }
        progress.totalCount = apps.count

        for app in apps {
            do {
                try await fetchReviews(forApp: app, country: app.country, in: context)
            } catch {
                recordIssue(step: .reviews, subject: app.name, error: error)
            }
            progress.processedCount += 1
        }
    }

    /// Records Apple's own ordered chart responses for the primary storefront.
    /// Each chart is isolated so one unavailable feed is reported as a partial
    /// sync issue without discarding the other chart or existing history.
    private func appleChartSweep(context: ModelContext) async {
        progress.currentStep = .appleCharts
        progress.processedCount = 0
        progress.totalCount = AppleChartKind.allCases.count

        let settings = UserSettingsRepository.current(in: context)
        let country = settings.primaryCountry
        let trackedApps = (try? context.fetch(FetchDescriptor<TrackedApp>())) ?? []
        for kind in AppleChartKind.allCases {
            do {
                let feed = try await appleCharts.fetch(country: country, kind: kind)
                let result = try AppleChartRecorder.recordWithResult(feed, in: context, settings: settings)
                await AppleChartRecorder.notifyTrackedChangesIfNeeded(
                    result,
                    trackedApps: trackedApps,
                    settings: settings
                )
            } catch {
                recordIssue(step: .appleCharts, subject: "\(country.uppercased()) \(kind.displayName)", error: error)
            }
            progress.processedCount += 1
        }
    }

    private func fetchReviews(forApp app: TrackedApp, country: String, in context: ModelContext) async throws {
        let appId = app.id
        let appStoreIdValue = app.appStoreId

        // Existing source IDs to dedupe - covers both RSS and ASC reviews
        // (the source IDs differ but dedupe still works because ASC IDs are
        // namespaced as well).
        var existingFetch = FetchDescriptor<Review>(
            predicate: #Predicate { $0.app?.id == appId && $0.externalAppStoreId == appStoreIdValue && $0.country == country }
        )
        existingFetch.fetchLimit = 5000
        let existing = try context.fetch(existingFetch)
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
        try context.save()

        if newOneStars > 0,
           UserSettingsRepository.current(in: context).notificationsEnabled {
            await NotificationManager.shared.notifyOneStarReviews(count: newOneStars, appName: app.name)
        }
    }
}
