//
//  OrbionApp.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

@main
struct OrbionApp: App {
    let container: ModelContainer

    init() {
        do {
            let schema = Schema(OrbionSchema.allModels)
            let isUITesting = ProcessInfo.processInfo.arguments.contains("-ui-testing")
            // Resolves to the App Group container so `orbion-mcp` can open the same
            // database, falling back to the original in-container store when the
            // group isn't reachable. See OrbionStore for the migration.
            let (config, location) = OrbionStore.makeConfiguration(
                schema: schema, inMemory: isUITesting)
            container = try ModelContainer(for: schema, configurations: [config])
            OrbionStore.activeLocation = location
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            SidebarCommands()
            CommandGroup(after: .newItem) {
                Button("Add App…") {
                    NotificationCenter.default.post(name: .orbionShowAddApp, object: nil)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(after: .saveItem) {
                Divider()
                Button("Export Keywords as CSV…") {
                    NotificationCenter.default.post(name: .orbionExportKeywordsCSV, object: nil)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            }
            CommandMenu("Sync") {
                Button("Sync Now") {
                    NotificationCenter.default.post(name: .orbionSyncNow, object: nil)
                }
                .keyboardShortcut("r", modifiers: [.command])
                Button("Generate Weekly Plan") {
                    NotificationCenter.default.post(name: .orbionGeneratePlan, object: nil)
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])
            }
            #if DEBUG
            CommandMenu("Debug") {
                Button("Load Demo Apps") {
                    NotificationCenter.default.post(name: .orbionLoadDemoApps, object: nil)
                }
            }
            #endif
        }

        Settings {
            SettingsView()
                .modelContainer(container)
        }
    }
}

extension Notification.Name {
    static let orbionShowAddApp = Notification.Name("orbion.showAddApp")
    static let orbionSyncNow = Notification.Name("orbion.syncNow")
    static let orbionGeneratePlan = Notification.Name("orbion.generatePlan")
    static let orbionRequestRemoveApp = Notification.Name("orbion.requestRemoveApp")
    static let orbionExportKeywordsCSV = Notification.Name("orbion.exportKeywordsCSV")
    static let orbionShowResearch = Notification.Name("orbion.showResearch")
    static let orbionLoadDemoApps = Notification.Name("orbion.loadDemoApps")
}
