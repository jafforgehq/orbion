//
//  OrbionApp.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

@main
struct OrbionApp: App {
    let container: ModelContainer?
    private let automaticRefresh: AutomaticRefresh?
    static var isTesting: Bool {
        ProcessInfo.processInfo.arguments.contains("-ui-testing") ||
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
    /// Set when launch had to park an unopenable store (or failed entirely).
    let storeFailureMessage: String?

    init() {
        let schema = Schema(OrbionSchema.allModels)
        // Resolves to the App Group container so `orbion-mcp` can open the same
        // database, falling back to the original in-container store when the
        // group isn't reachable. See OrbionStore for the migration.
        let (config, location) = OrbionStore.makeConfiguration(
            schema: schema, inMemory: Self.isTesting)
        do {
            container = try ModelContainer(for: schema, configurations: [config])
            OrbionStore.activeLocation = location
            storeFailureMessage = nil
        } catch {
            // A store the current schema can't open must not be a fatalError:
            // that would turn one bad migration into an app
            // that never launches again. Park the store (rename, never
            // delete), start fresh, and say exactly what happened and where
            // the old data lives.
            if let url = location.url,
               let parked = OrbionStore.setAsideIncompatibleStore(at: url),
               let fresh = try? ModelContainer(for: schema, configurations: [config])
            {
                container = fresh
                OrbionStore.activeLocation = location
                storeFailureMessage = """
                Orbion could not open its existing database with this version \
                (\(error.localizedDescription)). Your previous data was preserved at \
                \(parked.path) and Orbion started with a fresh database. If this \
                happened right after an update, please report it.
                """
            } else {
                container = nil
                storeFailureMessage = "Orbion could not open or create its database: \(error.localizedDescription)"
            }
        }
        if let container, !Self.isTesting {
            let scheduler = AutomaticRefresh(context: container.mainContext) { context in
                await SyncCoordinator.shared.runDailyRefresh(context: context)
            }
            automaticRefresh = scheduler
            scheduler.start()
        } else {
            automaticRefresh = nil
        }
    }

    var body: some Scene {
        WindowGroup {
            if let container {
                RootView()
                    .modelContainer(container)
                    .storeFailureNotice(storeFailureMessage)
            } else {
                StoreFailureView(message: storeFailureMessage ?? "Unknown database error.")
            }
        }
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
            if let container {
                SettingsView()
                    .modelContainer(container)
            } else {
                StoreFailureView(message: storeFailureMessage ?? "Unknown database error.")
            }
        }
    }
}

/// Shown instead of the app when the database can neither be opened nor
/// recreated (e.g. the disk is full or the directory is unwritable).
private struct StoreFailureView: View {
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label("Orbion can't open its database", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text(message)
                .textSelection(.enabled)
        }
        .frame(minWidth: 480, minHeight: 320)
        .padding()
    }
}

/// One-time notice after a launch that had to park an incompatible store.
private struct StoreFailureNotice: ViewModifier {
    let message: String?
    @State private var dismissed = false

    func body(content: Content) -> some View {
        content.alert(
            "Orbion started with a fresh database",
            isPresented: Binding(
                get: { message != nil && !dismissed },
                set: { if !$0 { dismissed = true } }
            )
        ) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(message ?? "")
        }
    }
}

extension View {
    func storeFailureNotice(_ message: String?) -> some View {
        modifier(StoreFailureNotice(message: message))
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
