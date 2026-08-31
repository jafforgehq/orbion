//
//  OrbionStore.swift
//  OrbionKit
//
//  Resolves where the SwiftData store lives.
//
//  The store moved out of the app's private sandbox container and into an App
//  Group container so a second process (the `orbion-mcp` helper, launched by an
//  AI client rather than by Orbion) can open the same database. SQLite in WAL
//  mode handles multi-process access; an App Group is the supported way to give
//  a sandboxed app and an outside helper a shared directory.
//
//  Resolution is deliberately forgiving. The App Group entitlement has to be
//  provisioned for the signing team, and anyone building from source under their
//  own team won't have it. When the group container can't be reached this falls
//  back to the original location, so the app behaves exactly as it did before.
//

import Foundation
import SwiftData

public enum OrbionStore {

    /// macOS requires App Group identifiers to be prefixed with the team ID.
    /// Overridable via the `OrbionAppGroupIdentifier` Info.plist key so builds
    /// under a different signing team can point at their own group.
    public static var appGroupIdentifier: String {
        if let custom = Bundle.main.object(forInfoDictionaryKey: "OrbionAppGroupIdentifier") as? String,
           !custom.isEmpty {
            return custom
        }
        return "R9QFVTDHY5.jafforge.Orbion"
    }

    /// Where this process's store actually resolved to. Set once at launch and
    /// read by Settings to show the user whether sharing is live.
    nonisolated(unsafe) public static var activeLocation: Location?

    /// Where the store actually resolved to, for diagnostics and Settings.
    public enum Location: Equatable, Sendable {
        case appGroup(URL)
        case legacy(URL)
        case inMemory

        public var url: URL? {
            switch self {
            case .appGroup(let u), .legacy(let u): return u
            case .inMemory: return nil
            }
        }

        public var isShared: Bool {
            if case .appGroup = self { return true }
            return false
        }
    }

    /// The pre-App-Group path: SwiftData's default inside the app's own container.
    public static var legacyStoreURL: URL {
        legacyStoreCandidates.first { (try? storeHasContent($0)) == true }
            ?? legacyStoreCandidates.first { FileManager.default.fileExists(atPath: $0.path) }
            ?? URL.applicationSupportDirectory.appending(path: "default.store")
    }

    /// Every place a pre-migration store might be.
    ///
    /// `URL.applicationSupportDirectory` resolves to the sandbox container only
    /// when the process is actually sandboxed. An unsigned local build, or a
    /// helper binary, resolves it to the real home directory instead — so
    /// checking just that one path can miss the user's real database entirely
    /// and silently "migrate" nothing.
    static var legacyStoreCandidates: [URL] {
        let bundleId = Bundle.main.bundleIdentifier ?? "jafforge.Orbion"
        return [
            URL.applicationSupportDirectory.appending(path: "default.store"),
            FileManager.default.homeDirectoryForCurrentUser.appending(
                path: "Library/Containers/\(bundleId)/Data/Library/Application Support/default.store"),
        ]
    }

    /// The App Group container, or `nil` when this process can't reach one.
    ///
    /// The entitled sandboxed app gets it from `FileManager`. The unsandboxed
    /// helper gets `nil` from that call, so we fall back to the conventional
    /// on-disk location — readable because it belongs to the same user.
    public static func appGroupContainerURL() -> URL? {
        let fm = FileManager.default
        if let url = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            return url
        }
        let conventional = fm.homeDirectoryForCurrentUser
            .appending(path: "Library/Group Containers/\(appGroupIdentifier)")
        return fm.fileExists(atPath: conventional.path) ? conventional : nil
    }

    /// Resolve the store location, migrating a legacy store on first run.
    public static func resolveLocation(inMemory: Bool = false) -> Location {
        if inMemory { return .inMemory }

        guard let container = appGroupContainerURL() else {
            return .legacy(legacyStoreURL)
        }

        let target = container.appending(path: "Orbion.store")
        do {
            try FileManager.default.createDirectory(
                at: container, withIntermediateDirectories: true)
            try migrateLegacyStoreIfNeeded(to: target)
        } catch {
            // Never block launch on migration trouble — keep using the old store.
            return .legacy(legacyStoreURL)
        }
        return .appGroup(target)
    }

    /// Name of the marker written once a legacy migration has been settled.
    static let migrationMarkerName = ".legacy-migration-complete"

    /// Copy an existing store into the group container the first time only.
    ///
    /// The legacy files are copied, never moved or deleted: if anything about the
    /// new location goes wrong the user's original database is still intact.
    ///
    /// Migration is gated on an explicit marker rather than on the target file
    /// existing. Those are not the same thing: an empty store can appear at the
    /// target as a side effect of something opening a ModelContainer there before
    /// migration ran, and treating that as "already migrated" would strand the
    /// user's real database in the old location forever.
    public static func migrateLegacyStoreIfNeeded(to target: URL) throws {
        let fm = FileManager.default
        let marker = target.deletingLastPathComponent().appending(path: migrationMarkerName)
        guard !fm.fileExists(atPath: marker.path) else { return }

        if fm.fileExists(atPath: target.path), try storeHasContent(target) {
            // A populated store already lives here; never clobber it, and record
            // that the question is settled.
            try Data().write(to: marker)
            return
        }

        let legacy = legacyStoreURL
        guard fm.fileExists(atPath: legacy.path), try storeHasContent(legacy) else {
            // Nothing worth migrating was found — but deliberately DO NOT write the
            // marker. This process may simply be unable to see the real store (an
            // unsandboxed build resolves a different path). Marking "done" here
            // would permanently block a later, properly-sandboxed launch from
            // migrating the user's actual database.
            return
        }

        // Anything at the target is an empty placeholder. Move it aside rather
        // than delete it, then copy the real database across.
        try setAside(target)
        try migrateStoreIfNeeded(from: legacy, to: target)
        try Data().write(to: marker)
    }

    /// Whether a store file holds real rows, as opposed to being freshly created.
    ///
    /// SwiftData writes a sizeable but empty SQLite file on first open, so file
    /// existence says nothing about content. Checking for user rows is what
    /// distinguishes a placeholder from a database worth protecting.
    static func storeHasContent(_ url: URL) throws -> Bool {
        let fm = FileManager.default
        // Committed-but-uncheckpointed pages live in the -wal, so a non-trivial
        // wal means content even when the main file looks empty.
        for suffix in ["-wal"] {
            let sidecar = URL(fileURLWithPath: url.path + suffix)
            if let size = try? fm.attributesOfItem(atPath: sidecar.path)[.size] as? Int,
               size > 64_000 {
                return true
            }
        }
        guard let size = try fm.attributesOfItem(atPath: url.path)[.size] as? Int else {
            return false
        }
        // A freshly-created SwiftData store for this schema lands well under this.
        return size > 600_000
    }

    private static func setAside(_ target: URL) throws {
        let fm = FileManager.default
        for suffix in ["", "-shm", "-wal"] {
            let path = target.path + suffix
            guard fm.fileExists(atPath: path) else { continue }
            let parked = target.path + suffix + ".superseded"
            try? fm.removeItem(atPath: parked)
            try fm.moveItem(atPath: path, toPath: parked)
        }
    }

    /// Last-resort launch recovery: preserves a store that `ModelContainer`
    /// refused to open by renaming its three files with a timestamped
    /// `.incompatible-…` suffix, clearing the way for a fresh store.
    ///
    /// The user's data is renamed, never deleted - a future build (or support
    /// instructions) can recover it. Returns the parked main-store URL, or nil
    /// when there was nothing to park or a rename failed (in which case
    /// nothing was modified destructively; renames are attempted file-by-file
    /// and a moved file stays moved).
    public static func setAsideIncompatibleStore(at target: URL, now: Date = .now) -> URL? {
        let fm = FileManager.default
        let stamp = Int(now.timeIntervalSince1970)
        var parkedMain: URL?
        for suffix in ["", "-shm", "-wal"] {
            let path = target.path + suffix
            guard fm.fileExists(atPath: path) else { continue }
            let parked = target.path + ".incompatible-\(stamp)" + suffix
            do {
                try fm.moveItem(atPath: path, toPath: parked)
                if suffix.isEmpty { parkedMain = URL(fileURLWithPath: parked) }
            } catch {
                return parkedMain
            }
        }
        return parkedMain
    }

    /// Testable core of the migration.
    @discardableResult
    public static func migrateStoreIfNeeded(from legacy: URL, to target: URL) throws -> Bool {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: target.path) else { return false }
        guard fm.fileExists(atPath: legacy.path) else { return false }

        // SQLite stores are three files; the -wal holds committed pages that
        // haven't been checkpointed, so copying only the .store loses data.
        for suffix in ["", "-shm", "-wal"] {
            let from = URL(fileURLWithPath: legacy.path + suffix)
            let to = URL(fileURLWithPath: target.path + suffix)
            guard fm.fileExists(atPath: from.path) else { continue }
            try fm.copyItem(at: from, to: to)
        }
        return true
    }

    /// Build the SwiftData configuration for the resolved location.
    public static func makeConfiguration(
        schema: Schema, inMemory: Bool = false
    ) -> (ModelConfiguration, Location) {
        let location = resolveLocation(inMemory: inMemory)
        switch location {
        case .inMemory:
            return (ModelConfiguration(schema: schema, isStoredInMemoryOnly: true), location)
        case .appGroup(let url), .legacy(let url):
            return (ModelConfiguration(schema: schema, url: url), location)
        }
    }
}
