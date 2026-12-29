import AppKit
import Combine
import SwiftData
import OrbionKit

/// One owner per process. Closing a window must not cancel a running sweep or
/// create a new schedule when the user later opens another window.
@MainActor
final class AutomaticRefresh {
    nonisolated static let preferenceKey = "automaticRefreshEnabled"
    private let context: ModelContext
    private let refresh: (ModelContext) async -> Void
    private var subscriptions = Set<AnyCancellable>()
    private var running = false

    init(context: ModelContext, refresh: @escaping (ModelContext) async -> Void) {
        self.context = context
        self.refresh = refresh
    }

    func start() {
        guard subscriptions.isEmpty else { return }
        let wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
        let active = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        let timer = Timer.publish(every: 300, tolerance: 30, on: .main, in: .common).autoconnect()
        Publishers.Merge3(wake.map { _ in () }, active.map { _ in () }, timer.map { _ in () })
            .sink { [weak self] in
                Task { @MainActor in await self?.check() }
            }
            .store(in: &subscriptions)
        Task { [weak self] in await self?.check(launch: true) }
    }

    func check(launch: Bool = false, now: Date = .now,
               enabled: Bool = UserDefaults.standard.object(forKey: preferenceKey) as? Bool ?? true) async {
        guard enabled, !running, !SyncCoordinator.shared.progress.isRunning else { return }
        let settings = UserSettingsRepository.current(in: context)
        let last = settings.lastSyncedAt
        let attempt = settings.lastSyncAttemptAt
        // A partial or interrupted sweep gets a bounded retry. An ordinary
        // wake/activation must not turn the launch rule into two-hour polling.
        let retry = attempt.map { $0 > (last ?? .distantPast) } ?? false
        let interval: TimeInterval = (launch || retry) ? 2 * 3600 : 24 * 3600
        if let latest = [last, attempt].compactMap({ $0 }).max(), latest <= now,
           now.timeIntervalSince(latest) < interval { return }
        guard (try? context.fetchCount(FetchDescriptor<TrackedApp>())) ?? 0 > 0 else { return }
        running = true
        defer { running = false }
        await refresh(context)
    }
}
