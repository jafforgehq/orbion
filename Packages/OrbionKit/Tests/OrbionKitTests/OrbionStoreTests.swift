import Foundation
import Testing
@testable import OrbionKit

/// The store migration copies a user's live database. These cover the cases
/// where getting it wrong loses data: dropping the -wal (which holds committed
/// but un-checkpointed pages), or re-running over an already-migrated store.
struct OrbionStoreTests {

    private func makeTempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "orbionstore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func migration_copiesAllThreeSQLiteFiles() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let legacy = dir.appending(path: "default.store")
        let target = dir.appending(path: "Orbion.store")
        for (suffix, body) in [("", "main"), ("-shm", "shm"), ("-wal", "wal")] {
            try body.write(to: URL(fileURLWithPath: legacy.path + suffix),
                           atomically: true, encoding: .utf8)
        }

        let migrated = try OrbionStore.migrateStoreIfNeeded(from: legacy, to: target)

        #expect(migrated)
        for (suffix, body) in [("", "main"), ("-shm", "shm"), ("-wal", "wal")] {
            let copied = try String(contentsOf: URL(fileURLWithPath: target.path + suffix),
                                    encoding: .utf8)
            #expect(copied == body, "\(suffix.isEmpty ? ".store" : suffix) did not survive migration")
        }
    }

    @Test func migration_leavesLegacyStoreInPlace() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let legacy = dir.appending(path: "default.store")
        let target = dir.appending(path: "Orbion.store")
        try "main".write(to: legacy, atomically: true, encoding: .utf8)

        try OrbionStore.migrateStoreIfNeeded(from: legacy, to: target)

        // Copy, never move: the original stays as a fallback if the new location misbehaves.
        #expect(FileManager.default.fileExists(atPath: legacy.path))
    }

    @Test func migration_doesNotOverwriteExistingStore() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let legacy = dir.appending(path: "default.store")
        let target = dir.appending(path: "Orbion.store")
        try "old".write(to: legacy, atomically: true, encoding: .utf8)
        try "current".write(to: target, atomically: true, encoding: .utf8)

        let migrated = try OrbionStore.migrateStoreIfNeeded(from: legacy, to: target)

        #expect(migrated == false)
        #expect(try String(contentsOf: target, encoding: .utf8) == "current",
                "an already-migrated store must never be clobbered by a stale legacy copy")
    }

    @Test func migration_noopWhenNothingToMigrate() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let migrated = try OrbionStore.migrateStoreIfNeeded(
            from: dir.appending(path: "absent.store"),
            to: dir.appending(path: "Orbion.store"))

        #expect(migrated == false)
    }

    @Test func resolveLocation_inMemoryShortCircuits() {
        #expect(OrbionStore.resolveLocation(inMemory: true) == .inMemory)
        #expect(OrbionStore.Location.inMemory.url == nil)
        #expect(OrbionStore.Location.inMemory.isShared == false)
    }

    @Test func location_reportsSharedOnlyForAppGroup() {
        let url = URL(fileURLWithPath: "/tmp/x.store")
        #expect(OrbionStore.Location.appGroup(url).isShared)
        #expect(OrbionStore.Location.legacy(url).isShared == false)
        #expect(OrbionStore.Location.legacy(url).url == url)
    }
}
