import Foundation
import SwiftData

public struct AppleChartRecordingResult {
    public let snapshot: AppleChartSnapshot
    public let previous: AppleChartSnapshot?
    public let inserted: Bool
}

@MainActor
public enum AppleChartRecorder {
    @discardableResult
    public static func record(
        _ feed: AppleChartFeed,
        in context: ModelContext,
        settings: UserSettings
    ) throws -> AppleChartSnapshot {
        try recordWithResult(feed, in: context, settings: settings).snapshot
    }

    public static func recordWithResult(
        _ feed: AppleChartFeed,
        in context: ModelContext,
        settings: UserSettings
    ) throws -> AppleChartRecordingResult {
        let country = feed.country
        let kindRaw = feed.kind.rawValue
        var descriptor = FetchDescriptor<AppleChartSnapshot>(
            predicate: #Predicate { $0.country == country && $0.chartKindRaw == kindRaw }
        )
        descriptor.sortBy = [SortDescriptor(\.fetchedAt, order: .reverse)]
        descriptor.fetchLimit = 1

        if let latest = try context.fetch(descriptor).first {
            let existingIDs = latest.entries
                .sorted { $0.position < $1.position }
                .map(\.externalAppStoreId)
            let incomingIDs = feed.entries
                .sorted { $0.position < $1.position }
                .map(\.appStoreId)
            if existingIDs == incomingIDs,
               latest.feedUpdatedAt == feed.updatedAt {
                return AppleChartRecordingResult(snapshot: latest, previous: nil, inserted: false)
            }
        }

        let previous = try context.fetch(descriptor).first

        let snapshot = AppleChartSnapshot(
            country: feed.country,
            chartKind: feed.kind,
            sourceURL: feed.sourceURL,
            feedUpdatedAt: feed.updatedAt,
            rawJSON: DataRetentionManager.payload(feed.raw, settings: settings)
        )
        context.insert(snapshot)

        for item in feed.entries {
            context.insert(AppleChartEntry(
                externalAppStoreId: item.appStoreId,
                position: item.position,
                name: item.name,
                developerName: item.developerName,
                artworkURL: item.artworkURL,
                appStoreURL: item.appStoreURL,
                releaseDate: item.releaseDate,
                snapshot: snapshot
            ))
        }
        try context.save()
        return AppleChartRecordingResult(snapshot: snapshot, previous: previous, inserted: true)
    }

    public static func notifyTrackedChangesIfNeeded(
        _ result: AppleChartRecordingResult,
        trackedApps: [TrackedApp],
        settings: UserSettings
    ) async {
        guard result.inserted, settings.notificationsEnabled else { return }
        let events = AppleChartAnalytics.trackedEvents(
            previous: result.previous,
            current: result.snapshot,
            trackedApps: trackedApps
        )
        for event in events {
            await NotificationManager.shared.notifyAppleChartEvent(
                event,
                chartName: result.snapshot.chartKind.displayName,
                country: result.snapshot.country,
                observationID: result.snapshot.id
            )
        }
    }
}
