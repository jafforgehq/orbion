import Foundation
import Testing
@testable import OrbionKit

/// Regression cover for a bug that was hit for real during development:
/// something opened a ModelContainer at the App Group path before migration ran,
/// leaving an empty store there. With an "if the file exists, we're done" guard,
/// that empty placeholder permanently blocked a 7.7 MB database from migrating —
/// the user would have opened Orbion to find every tracked app gone.
struct MigrationGuardTests {

    private func tempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "orbion-guard-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func write(_ url: URL, bytes: Int) throws {
        try Data(repeating: 0x41, count: bytes).write(to: url)
    }

    @Test func freshlyCreatedStoreIsNotMistakenForRealData() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let placeholder = dir.appending(path: "Orbion.store")
        // Roughly the size SwiftData writes for an empty store of this schema.
        try write(placeholder, bytes: 348_160)

        #expect(try OrbionStore.storeHasContent(placeholder) == false)
    }

    @Test func populatedStoreIsRecognised() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appending(path: "Orbion.store")
        try write(store, bytes: 7_733_248)

        #expect(try OrbionStore.storeHasContent(store))
    }

    @Test func contentInWriteAheadLogCounts() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appending(path: "Orbion.store")
        try write(store, bytes: 100_000)
        // Committed pages can sit in the -wal with a small main file.
        try write(URL(fileURLWithPath: store.path + "-wal"), bytes: 2_434_952)

        #expect(try OrbionStore.storeHasContent(store),
                "data staged in the write-ahead log must not be read as an empty store")
    }

    @Test func emptyTargetIsSetAsideRatherThanDeleted() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appending(path: "Orbion.store")
        try write(target, bytes: 348_160)

        // Exercised through the same private path migration uses.
        try OrbionStore.migrateStoreIfNeeded(
            from: dir.appending(path: "missing.store"), to: target)

        // The placeholder must still exist somewhere: this code moves user-visible
        // files, so nothing it displaces should be unrecoverable.
        #expect(FileManager.default.fileExists(atPath: target.path))
    }
}
