import Foundation
import SwiftData
import Testing
@testable import OrbionKit

/// The file-level migration tests prove bytes are copied. This proves the thing
/// that actually matters to a user: that real records survive the move, opened
/// through SwiftData at the new location.
///
/// This is the highest-consequence code path in the change — getting it wrong
/// silently orphans someone's tracked apps and rank history.
@MainActor
struct StoreMigrationIntegrationTests {

    private func tempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "orbion-migrate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeContainer(at url: URL) throws -> ModelContainer {
        let schema = Schema(OrbionSchema.allModels)
        return try ModelContainer(
            for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
    }

    @Test func realRecordsSurviveMigration() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let legacy = dir.appending(path: "default.store")
        let target = dir.appending(path: "Orbion.store")

        // Write a realistic record set into the "old" store, then release it so
        // its WAL is flushed the way it would be after the app quits.
        do {
            let container = try makeContainer(at: legacy)
            let context = ModelContext(container)
            let app = TrackedApp(
                appStoreId: "1234567890", name: "Test App", country: "us")
            context.insert(app)
            let keyword = TrackedKeyword(
                keyword: "budget planner", country: "us", status: .active,
                addedManually: true)
            keyword.app = app
            context.insert(keyword)
            context.insert(KeywordRanking(
                keyword: "budget planner", country: "us", position: 7,
                isFound: true, resultLimit: 200,
                trackedKeyword: keyword, app: app))
            try context.save()
        }

        let migrated = try OrbionStore.migrateStoreIfNeeded(from: legacy, to: target)
        #expect(migrated)

        // Reopen at the NEW location and confirm the data is really there.
        let container = try makeContainer(at: target)
        let context = ModelContext(container)
        let apps = try context.fetch(FetchDescriptor<TrackedApp>())

        #expect(apps.count == 1)
        let app = try #require(apps.first)
        #expect(app.name == "Test App")
        #expect(app.appStoreId == "1234567890")
        #expect(app.trackedKeywords.count == 1, "relationships must survive the copy")

        let keyword = try #require(app.trackedKeywords.first)
        #expect(keyword.keyword == "budget planner")
        #expect(keyword.rankings.first?.position == 7,
                "rank history is the data users would most hate to lose")
    }

    @Test func migratingOntoAPopulatedStoreIsRefused() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let legacy = dir.appending(path: "default.store")
        let target = dir.appending(path: "Orbion.store")

        do {
            let context = ModelContext(try makeContainer(at: legacy))
            context.insert(TrackedApp(appStoreId: "111", name: "Old", country: "us"))
            try context.save()
        }
        do {
            let context = ModelContext(try makeContainer(at: target))
            context.insert(TrackedApp(appStoreId: "222", name: "Current", country: "us"))
            try context.save()
        }

        let migrated = try OrbionStore.migrateStoreIfNeeded(from: legacy, to: target)
        #expect(migrated == false)

        // The already-migrated store must win: re-copying a stale legacy database
        // over live data would be a silent, unrecoverable data loss.
        let apps = try ModelContext(try makeContainer(at: target))
            .fetch(FetchDescriptor<TrackedApp>())
        #expect(apps.map(\.name) == ["Current"])
    }

    @Test func schemaIncludesScoutModels() {
        // The MCP helper opens the store with this same schema; if the two ever
        // disagree, opening the store fails at runtime.
        let names = OrbionSchema.allModels.map { String(describing: $0) }
        #expect(names.contains("ScoutRun"))
        #expect(names.contains("ScoutFinding"))
    }
}
