import Foundation
import Testing
@testable import OrbionKit

/// The marker decides whether migration is ever attempted again, so writing it
/// at the wrong moment is unrecoverable: the user's real database stays in the
/// old location and Orbion opens an empty one forever.
///
/// This was a live bug. An unsigned build resolves `applicationSupportDirectory`
/// to the real home rather than the sandbox container, finds no legacy store,
/// and — under the original logic — declared migration complete. The properly
/// sandboxed app then skipped migrating 7.7 MB of real data.
struct MigrationMarkerTests {

    private func tempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "orbion-marker-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func bothLegacyLocationsAreConsidered() {
        let candidates = OrbionStore.legacyStoreCandidates
        #expect(candidates.count >= 2)
        // The sandbox container path must be checked explicitly, because an
        // unsandboxed process never resolves to it.
        #expect(candidates.contains { $0.path.contains("Library/Containers/") })
        #expect(candidates.allSatisfy { $0.lastPathComponent == "default.store" })
    }

    @Test func walContentDefeatsAnEmptyLookingMainFile() throws {
        // The real store on disk reported zero rows in the main file because its
        // rows were still in the write-ahead log. Size-only checks miss this.
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appending(path: "default.store")
        try Data(repeating: 0, count: 320_000).write(to: store)
        try Data(repeating: 0, count: 2_434_952)
            .write(to: URL(fileURLWithPath: store.path + "-wal"))

        #expect(try OrbionStore.storeHasContent(store))
    }

    @Test func emptyPlaceholderIsNotContent() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appending(path: "default.store")
        try Data(repeating: 0, count: 323_584).write(to: store)
        try Data().write(to: URL(fileURLWithPath: store.path + "-wal"))

        #expect(try OrbionStore.storeHasContent(store) == false,
                "a store this size with an empty wal is what SwiftData writes on first open")
    }

    @Test func migrationIsIdempotentOncePerformed() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let legacy = dir.appending(path: "legacy.store")
        let target = dir.appending(path: "Orbion.store")
        try Data(repeating: 1, count: 7_000_000).write(to: legacy)

        #expect(try OrbionStore.migrateStoreIfNeeded(from: legacy, to: target))
        // Second call must be a no-op rather than re-copying over live data.
        #expect(try OrbionStore.migrateStoreIfNeeded(from: legacy, to: target) == false)
    }
}
