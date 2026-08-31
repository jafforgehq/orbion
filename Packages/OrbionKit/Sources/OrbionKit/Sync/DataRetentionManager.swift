//
//  DataRetentionManager.swift
//  Orbion
//
//  Keeps normalized historical observations while bounding the raw response,
//  review, and generated-text data that can be more sensitive to retain.
//

import Foundation
import SwiftData

@MainActor
public enum DataRetentionManager {
    public struct Summary: Equatable {
        public var rawPayloadsCleared = 0
        public var reviewsDeleted = 0
        public var aiLogsDeleted = 0
        public var observationsDeleted = 0

        public var hasChanges: Bool {
            rawPayloadsCleared > 0 || reviewsDeleted > 0 || aiLogsDeleted > 0
                || observationsDeleted > 0
        }
    }

    public static func payload(_ raw: Data, settings: UserSettings) -> Data? {
        settings.retainRawSourcePayloads ? raw : nil
    }

    @discardableResult
    public static func prune(in context: ModelContext, settings: UserSettings, now: Date = .now) -> Summary {
        var summary = Summary()

        let rawCutoff = now.addingTimeInterval(-Double(max(0, settings.rawPayloadRetentionDays)) * 86_400)
        let retainPayloads = settings.retainRawSourcePayloads

        let apps = (try? context.fetch(FetchDescriptor<TrackedApp>())) ?? []
        // The top-level payload is captured on import; `updatedAt` changes for
        // normalized metadata refreshes and is not the age of this raw data.
        for app in apps where app.rawJSON != nil && (!retainPayloads || app.createdAt < rawCutoff) {
            app.rawJSON = nil
            summary.rawPayloadsCleared += 1
        }

        let metadata = (try? context.fetch(FetchDescriptor<AppMetadataSnapshot>())) ?? []
        for snapshot in metadata where snapshot.rawJSON != nil && (!retainPayloads || snapshot.fetchedAt < rawCutoff) {
            snapshot.rawJSON = nil
            summary.rawPayloadsCleared += 1
        }

        let serp = (try? context.fetch(FetchDescriptor<SerpSnapshot>())) ?? []
        for snapshot in serp where snapshot.rawJSON != nil && (!retainPayloads || snapshot.fetchedAt < rawCutoff) {
            snapshot.rawJSON = nil
            summary.rawPayloadsCleared += 1
        }

        let charts = (try? context.fetch(FetchDescriptor<AppleChartSnapshot>())) ?? []
        for snapshot in charts where snapshot.rawJSON != nil && (!retainPayloads || snapshot.fetchedAt < rawCutoff) {
            snapshot.rawJSON = nil
            summary.rawPayloadsCleared += 1
        }

        if settings.reviewRetentionDays > 0 {
            let cutoff = now.addingTimeInterval(-Double(settings.reviewRetentionDays) * 86_400)
            let reviews = (try? context.fetch(FetchDescriptor<Review>())) ?? []
            for review in reviews where review.submittedAt < cutoff {
                context.delete(review)
                summary.reviewsDeleted += 1
            }
        }

        if settings.aiGenerationRetentionDays > 0 {
            let cutoff = now.addingTimeInterval(-Double(settings.aiGenerationRetentionDays) * 86_400)
            let logs = (try? context.fetch(FetchDescriptor<AIGenerationLog>())) ?? []
            for log in logs where log.createdAt < cutoff {
                context.delete(log)
                summary.aiLogsDeleted += 1
            }
        }

        summary.observationsDeleted = pruneObservations(in: context, settings: settings, now: now)

        if summary.hasChanges { try? context.save() }
        return summary
    }

    /// Deletes observation history older than `observationRetentionDays`.
    ///
    /// These are the tables that actually grow: every sync inserts one
    /// SerpSnapshot + up to 50 SerpResult rows per (keyword, country), one
    /// KeywordRanking per keyword, popularity samples, and chart snapshots.
    /// Without a bound that is hundreds of thousands of rows per year.
    /// Fetches are predicated on the cutoff so this never loads whole tables.
    /// Children (SerpResult, AppleChartEntry) cascade from their snapshots.
    private static func pruneObservations(
        in context: ModelContext, settings: UserSettings, now: Date
    ) -> Int {
        var deleted = 0

        // Orphaned popularity samples from the pre-cascade era are unreachable
        // from any UI; remove them regardless of the retention setting.
        let orphans = (try? context.fetch(FetchDescriptor<KeywordPopularity>(
            predicate: #Predicate { $0.trackedKeyword == nil }
        ))) ?? []
        for orphan in orphans {
            context.delete(orphan)
            deleted += 1
        }

        guard settings.observationRetentionDays > 0 else { return deleted }
        let cutoff = now.addingTimeInterval(-Double(settings.observationRetentionDays) * 86_400)

        let serp = (try? context.fetch(FetchDescriptor<SerpSnapshot>(
            predicate: #Predicate { $0.fetchedAt < cutoff }
        ))) ?? []
        for snapshot in serp {
            context.delete(snapshot)
            deleted += 1
        }

        let rankings = (try? context.fetch(FetchDescriptor<KeywordRanking>(
            predicate: #Predicate { $0.checkedAt < cutoff }
        ))) ?? []
        for ranking in rankings {
            context.delete(ranking)
            deleted += 1
        }

        let popularity = (try? context.fetch(FetchDescriptor<KeywordPopularity>(
            predicate: #Predicate { $0.fetchedAt < cutoff }
        ))) ?? []
        for sample in popularity {
            context.delete(sample)
            deleted += 1
        }

        let charts = (try? context.fetch(FetchDescriptor<AppleChartSnapshot>(
            predicate: #Predicate { $0.fetchedAt < cutoff }
        ))) ?? []
        for snapshot in charts {
            context.delete(snapshot)
            deleted += 1
        }

        return deleted
    }
}
