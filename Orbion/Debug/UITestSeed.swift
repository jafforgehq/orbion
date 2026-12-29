#if DEBUG
import Foundation
import SwiftData
import OrbionKit

@MainActor
enum UITestSeed {
    static func populateCharts(in context: ModelContext) throws {
        guard try context.fetchCount(FetchDescriptor<AppleChartSnapshot>()) == 0 else { return }

        // Keep the deterministic fixture from being immediately replaced by
        // the launch-time live sync when the tracked test app is inserted.
        let settings = UserSettingsRepository.current(in: context)
        settings.onboardingCompleted = true
        settings.lastSyncedAt = .now
        // Simulate an existing installation whose old trial expired.
        settings.trialStartedAt = .distantPast

        context.insert(TrackedApp(
            appStoreId: "10001",
            name: "Chart Test App 1",
            developerName: "Test Developer 1",
            country: "us"
        ))

        let priorSnapshot = AppleChartSnapshot(
            country: "us",
            chartKind: .topFree,
            sourceURL: URL(string: "https://rss.marketingtools.apple.com/api/v2/us/apps/top-free/50/apps.json")!,
            feedUpdatedAt: Date().addingTimeInterval(-86_400),
            fetchedAt: Date().addingTimeInterval(-86_400)
        )
        context.insert(priorSnapshot)
        for position in 1...50 {
            context.insert(AppleChartEntry(
                externalAppStoreId: String(10_000 + position),
                position: position == 1 ? 6 : position,
                name: "Chart Test App \(position)",
                developerName: "Test Developer \(position)",
                appStoreURL: URL(string: "https://apps.apple.com/us/app/id\(10_000 + position)"),
                snapshot: priorSnapshot
            ))
        }

        let snapshot = AppleChartSnapshot(
            country: "us",
            chartKind: .topFree,
            sourceURL: URL(string: "https://rss.marketingtools.apple.com/api/v2/us/apps/top-free/50/apps.json")!,
            feedUpdatedAt: .now,
            fetchedAt: .now
        )
        context.insert(snapshot)

        for position in 1...50 {
            context.insert(AppleChartEntry(
                externalAppStoreId: String(10_000 + position),
                position: position,
                name: "Chart Test App \(position)",
                developerName: "Test Developer \(position)",
                appStoreURL: URL(string: "https://apps.apple.com/us/app/id\(10_000 + position)"),
                snapshot: snapshot
            ))
        }
        try context.save()
    }
}
#endif
