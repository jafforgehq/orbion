//
//  StoreReader.swift
//  orbion-mcp
//
//  Read-only access to the Orbion app's SwiftData store.
//
//  This is what lets an agent ask "how are my shipped apps doing?" rather than
//  only doing fresh research. It opens the same App Group database the app uses.
//
//  Strictly read-only by design. The Orbion app may be open and writing at the
//  same moment; SQLite in WAL mode makes concurrent *readers* safe, but a second
//  writer against a SwiftData store is a corruption risk that a convenience
//  feature does not justify. Anything this process produces is returned to the
//  caller, never written back.
//

import Foundation
import SwiftData
import OrbionKit

struct TrackedAppSummary: Codable, Sendable {
    let name: String
    let appStoreId: String
    let country: String
    let keywordCount: Int
    let rankedKeywordCount: Int
    let bestRank: Int?
    let averageRating: Double?
    let ratingCount: Int?
}

enum StoreReader {

    enum ReaderError: LocalizedError {
        case unavailable(String)

        var errorDescription: String? {
            switch self {
            case .unavailable(let detail): return detail
            }
        }
    }

    /// Open the shared store. Fails loudly rather than inventing empty results,
    /// so "no apps" is never confused with "couldn't read the database".
    static func makeContainer() throws -> ModelContainer {
        let schema = Schema(OrbionSchema.allModels)
        guard let container = OrbionStore.appGroupContainerURL() else {
            throw ReaderError.unavailable(
                "No Orbion App Group container found. Launch Orbion once so it can create "
                + "and migrate its shared database, then retry.")
        }
        let url = container.appending(path: "Orbion.store")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ReaderError.unavailable(
                "Orbion's shared database does not exist yet at \(url.path). "
                + "Launch Orbion once to create it.")
        }
        do {
            // allowsSave: false makes read-only a property the framework enforces
            // rather than a convention this file happens to follow. The Orbion app
            // may be writing to this database right now, and a second writer is a
            // corruption risk no read-side convenience justifies.
            return try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, url: url, allowsSave: false)])
        } catch {
            // A read-only container cannot run SwiftData's lightweight migration,
            // so a store written by an older Orbion fails to open here rather than
            // being silently upgraded by a background helper. That is the right
            // trade — but the raw SwiftData error is unreadable, so name the fix.
            throw ReaderError.unavailable(
                "Could not open Orbion's database. This usually means the database was "
                + "written by a different version of Orbion and needs upgrading, which "
                + "only the app itself may do. Launch Orbion once, then retry.\n\n"
                + "Underlying error: \(error)")
        }
    }

    @MainActor
    static func trackedApps() throws -> [TrackedAppSummary] {
        let container = try makeContainer()
        let context = ModelContext(container)

        // The permission is checked here, at the point of access, rather than
        // anywhere earlier: this is the only path that reads user data, and a
        // toggle the server can forget to honour is worse than no toggle.
        let settings = try context.fetch(FetchDescriptor<UserSettings>()).first
        guard settings?.allowMCPDataAccess == true else {
            throw ReaderError.unavailable(
                "Orbion is not sharing tracked-app data with AI tools. Enable it in "
                + "Orbion → Settings → AI Tools → \"Allow AI tools to read my tracked apps\". "
                + "Keyword research and the Scout do not require this and work regardless.")
        }

        let apps = try context.fetch(FetchDescriptor<TrackedApp>())
        return apps.map { app in
            let active = app.trackedKeywords.filter { $0.statusRaw == "active" }
            // Most recent ranking per keyword, counting only ones that ranked.
            let ranks: [Int] = active.compactMap { keyword in
                keyword.rankings
                    .sorted { $0.checkedAt > $1.checkedAt }
                    .first { $0.isFound }?
                    .position
            }
            return TrackedAppSummary(
                name: app.name,
                appStoreId: app.appStoreId,
                country: app.country,
                keywordCount: active.count,
                rankedKeywordCount: ranks.count,
                bestRank: ranks.min(),
                averageRating: app.averageRating.map { NSDecimalNumber(decimal: $0).doubleValue },
                ratingCount: app.ratingCount)
        }
    }
}
