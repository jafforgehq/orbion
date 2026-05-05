//
//  BackgroundSyncScheduler.swift
//  Orbion
//
//  macOS App Sandbox–compatible scheduling. Uses SMAppService (macOS 13+) so
//  the daily refresh runs even when Orbion is not open. The scheduled agent
//  launches a helper bundled inside the app; until that helper target is
//  added, this file just registers a placeholder service definition.
//

import Foundation
import ServiceManagement
import OSLog

@MainActor
final class BackgroundSyncScheduler {
    static let shared = BackgroundSyncScheduler()

    private let log = Logger(subsystem: "app.orbion", category: "scheduler")
    private let agentLabel = "app.orbion.sync"

    var status: SMAppService.Status {
        SMAppService.agent(plistName: "\(agentLabel).plist").status
    }

    /// Registers the LaunchAgent with the system. Safe to call repeatedly.
    /// Until the bundled `SyncRunner` helper target ships, this is a no-op
    /// guarded by file existence - Phase 7+ adds the helper.
    func registerIfPossible() {
        let agent = SMAppService.agent(plistName: "\(agentLabel).plist")
        // Bundle resource path for the plist, if shipped with the app.
        let plistPath = Bundle.main.path(forResource: agentLabel, ofType: "plist")
        guard plistPath != nil else {
            log.notice("LaunchAgent plist not bundled yet - daily background sync skipped (foreground sync still works).")
            return
        }
        do {
            try agent.register()
            log.notice("Registered Orbion sync LaunchAgent.")
        } catch {
            log.error("Failed to register LaunchAgent: \(error.localizedDescription, privacy: .public)")
        }
    }
}
