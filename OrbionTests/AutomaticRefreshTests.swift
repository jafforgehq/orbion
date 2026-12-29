import Foundation
import SwiftData
import Testing
@testable import Orbion
import OrbionKit

@MainActor
struct AutomaticRefreshTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private var settings: UserSettings { UserSettingsRepository.current(in: context) }

    init() throws {
        let schema = Schema(OrbionSchema.allModels)
        container = try ModelContainer(for: schema, configurations:
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    private func addApp() throws {
        context.insert(TrackedApp(appStoreId: "1", name: "Test", country: "us"))
        try context.save()
    }

    @Test func dailyWakeAndActivationOnlyRunOnce() async throws {
        try addApp()
        settings.lastSyncedAt = start
        let due = start.addingTimeInterval(86_400)
        var count = 0
        let scheduler = AutomaticRefresh(context: context) { _ in
            count += 1
            await Task.yield()
            settings.lastSyncedAt = due
            settings.lastSyncAttemptAt = due
        }
        await scheduler.check(now: due - 1, enabled: true)
        #expect(count == 0)
        async let timer: Void = scheduler.check(now: due, enabled: true)
        async let wake: Void = scheduler.check(now: due, enabled: true)
        _ = await (timer, wake)
        await scheduler.check(now: due + 600, enabled: true)
        #expect(count == 1)
        await scheduler.check(now: due + 3 * 86_400, enabled: true)
        #expect(count == 2)
    }

    @Test func launchManualSyncAndFailureCooldown() async throws {
        try addApp()
        var count = 0
        let scheduler = AutomaticRefresh(context: context) { _ in count += 1 }
        settings.lastSyncedAt = start
        await scheduler.check(launch: true, now: start + 7199, enabled: true)
        #expect(count == 0)
        await scheduler.check(launch: true, now: start + 7200, enabled: true)
        #expect(count == 1)
        settings.lastSyncAttemptAt = start + 7200
        await scheduler.check(now: start + 7201, enabled: true)
        await scheduler.check(launch: true, now: start + 7201, enabled: true)
        #expect(count == 1)
        await scheduler.check(now: start + 14400, enabled: true)
        #expect(count == 2)
        settings.lastSyncedAt = start + 14400
        await scheduler.check(now: start + 86_400, enabled: true)
        #expect(count == 2)
    }

    @Test func emptyStoreOptOutAndFirstRun() async throws {
        var count = 0
        let scheduler = AutomaticRefresh(context: context) { _ in count += 1 }
        await scheduler.check(launch: true, enabled: true)
        try addApp()
        await scheduler.check(launch: true, enabled: false)
        #expect(count == 0)
        await scheduler.check(launch: true, enabled: true)
        #expect(count == 1)
    }
}
