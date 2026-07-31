#if DEBUG

import Foundation
import SwiftData
import OSLog
import OrbionKit

/// Populates a fresh Orbion install with three real, well-known indie apps and
/// a handful of curated keywords each, so screenshots and demos have realistic
/// density without forcing the user to type App Store URLs by hand.
///
/// Looks up each app via iTunes Search by name + artist filter (more stable
/// than hardcoded App Store IDs), then routes through `SyncCoordinator`'s real
/// import path - the data Orbion sees is identical to what a manual add would
/// produce. Failures on any single app are logged and skipped; the seed keeps
/// going with the rest so a typo or pulled app doesn't block screenshots.
@MainActor
enum DemoSeed {
    private static let log = Logger(subsystem: "app.orbion", category: "demo-seed")

    struct DemoApp {
        let searchTerm: String
        /// Artist name fragment used to disambiguate search results (matched
        /// case-insensitive as a substring).
        let artistContains: String
        let extraKeywords: [String]
    }

    static let demoApps: [DemoApp] = [
        DemoApp(
            searchTerm: "bear notes",
            artistContains: "Shiny Frog",
            extraKeywords: [
                "note taking app",
                "markdown editor",
                "writing app",
                "journal app",
                "encrypted notes",
            ]
        ),
        DemoApp(
            searchTerm: "things 3",
            artistContains: "Cultured Code",
            extraKeywords: [
                "task manager",
                "todo list",
                "project planner",
                "daily planner",
                "gtd",
            ]
        ),
        DemoApp(
            searchTerm: "drafts text",
            artistContains: "Agile Tortoise",
            extraKeywords: [
                "quick capture",
                "text editor",
                "scratchpad",
                "voice to text",
                "writing app",
            ]
        ),
    ]

    /// Imports every demo app that isn't already tracked, plus its curated
    /// keywords. Returns the number of apps newly added.
    static func populate(in context: ModelContext) async -> Int {
        var inserted = 0

        for demo in demoApps {
            do {
                let (results, _) = try await iTunesSearchClient.shared.search(term: demo.searchTerm)
                guard let match = results.first(where: {
                    $0.artistName?.localizedCaseInsensitiveContains(demo.artistContains) == true
                }) else {
                    log.warning("Demo seed: no match for \"\(demo.searchTerm, privacy: .public)\" by \(demo.artistContains, privacy: .public)")
                    continue
                }

                let appStoreId = String(match.trackId)

                // Skip if the user already tracks this app.
                let existing = (try? context.fetch(
                    FetchDescriptor<TrackedApp>(predicate: #Predicate { $0.appStoreId == appStoreId })
                )) ?? []
                if !existing.isEmpty {
                    log.info("Demo seed: \(match.trackName, privacy: .public) already tracked, skipping import")
                    addExtraKeywords(demo.extraKeywords, to: existing[0], in: context)
                    continue
                }

                let input = AppStoreInput(appStoreId: appStoreId, country: nil)
                let app = try await SyncCoordinator.shared.importApp(
                    input: input,
                    fallbackCountry: "us",
                    into: context
                )
                addExtraKeywords(demo.extraKeywords, to: app, in: context)
                inserted += 1
                log.info("Demo seed: imported \(match.trackName, privacy: .public) (\(appStoreId, privacy: .public))")
            } catch {
                log.error("Demo seed failed for \"\(demo.searchTerm, privacy: .public)\": \(error.localizedDescription, privacy: .public)")
            }
        }
        try? context.save()
        return inserted
    }

    private static func addExtraKeywords(
        _ keywords: [String],
        to app: TrackedApp,
        in context: ModelContext
    ) {
        let existing = Set(app.trackedKeywords.map { $0.keyword.lowercased() })
        for kw in keywords where !existing.contains(kw.lowercased()) {
            let tk = TrackedKeyword(
                keyword: kw,
                country: "us",
                status: .active,
                addedManually: false,
                notes: "Demo seed",
                app: app
            )
            context.insert(tk)
        }
    }
}

#endif
