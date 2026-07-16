import Foundation

struct AppleChartHistoryPoint: Identifiable, Equatable {
    let snapshotID: UUID
    let observedAt: Date
    let feedUpdatedAt: Date?
    let position: Int

    var id: UUID { snapshotID }
}

enum AppleChartTrackedEvent: Equatable {
    case entered(appStoreID: String, appName: String, position: Int)
    case exited(appStoreID: String, appName: String, previousPosition: Int)
    case moved(appStoreID: String, appName: String, previousPosition: Int, currentPosition: Int)
}

enum AppleChartAnalytics {
    static func history(
        appStoreID: String,
        country: String,
        kind: AppleChartKind,
        snapshots: [AppleChartSnapshot]
    ) -> [AppleChartHistoryPoint] {
        snapshots
            .filter { $0.country == country && $0.chartKind == kind }
            .compactMap { snapshot in
                guard let entry = snapshot.entries.first(where: { $0.externalAppStoreId == appStoreID }) else {
                    return nil
                }
                return AppleChartHistoryPoint(
                    snapshotID: snapshot.id,
                    observedAt: snapshot.fetchedAt,
                    feedUpdatedAt: snapshot.feedUpdatedAt,
                    position: entry.position
                )
            }
            .sorted { $0.observedAt < $1.observedAt }
    }

    static func trackedEvents(
        previous: AppleChartSnapshot?,
        current: AppleChartSnapshot,
        trackedApps: [TrackedApp],
        significantMovement: Int = 5
    ) -> [AppleChartTrackedEvent] {
        guard let previous else { return [] }
        let previousPositions = Dictionary(uniqueKeysWithValues: previous.entries.map {
            ($0.externalAppStoreId, $0.position)
        })
        let currentPositions = Dictionary(uniqueKeysWithValues: current.entries.map {
            ($0.externalAppStoreId, $0.position)
        })

        return trackedApps.compactMap { app in
            let old = previousPositions[app.appStoreId]
            let new = currentPositions[app.appStoreId]
            switch (old, new) {
            case (nil, let position?):
                return .entered(appStoreID: app.appStoreId, appName: app.name, position: position)
            case (let position?, nil):
                return .exited(appStoreID: app.appStoreId, appName: app.name, previousPosition: position)
            case (let old?, let new?) where abs(old - new) >= significantMovement:
                return .moved(
                    appStoreID: app.appStoreId,
                    appName: app.name,
                    previousPosition: old,
                    currentPosition: new
                )
            default:
                return nil
            }
        }
    }
}
