//
//  RootView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import AppKit
import OrbionKit

enum SidebarSelection: Hashable {
    case dashboard
    case research
    case charts
    case app(UUID)
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \TrackedApp.createdAt) private var apps: [TrackedApp]
    @Query private var settingsArr: [UserSettings]

    @State private var selection: SidebarSelection? = .dashboard
    @State private var showAddApp = false
    @State private var addAppPrefill: String?
    @State private var pendingDeletion: TrackedApp?
    @State private var showPaywallSheet = false
    private let subscription = SubscriptionManager.shared

    private var settings: UserSettings? { settingsArr.first }

    var body: some View {
        Group {
            if let settings {
                if !settings.onboardingCompleted {
                    OnboardingView()
                } else if !subscription.entitlement.hasAccess {
                    // Trial lapsed, no subscription: the paywall is the app.
                    // Fail-open states (.unknown) never land here.
                    PaywallView()
                } else {
                    mainSplitView
                }
            } else {
                ProgressView("Preparing Orbion…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(isPresented: $showPaywallSheet) {
            PaywallView(onDismiss: { showPaywallSheet = false })
                .frame(minWidth: 560, minHeight: 620)
        }
        .task {
            // Ensure settings row exists.
            let currentSettings = UserSettingsRepository.current(in: context)
            // Stamp the trial start on first launch (or first launch after
            // updating to a build with monetization) and hand it to StoreKit.
            if currentSettings.trialStartedAt == nil {
                try? UserSettingsRepository.update(in: context) { $0.trialStartedAt = .now }
            }
            subscription.configure(trialStartedAt: currentSettings.trialStartedAt ?? .now)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-test-seed-charts") {
                currentSettings.onboardingCompleted = true
                try? UITestSeed.populateCharts(in: context)
            }
            #endif
            // Ask for notification permission once.
            if !ProcessInfo.processInfo.arguments.contains("-ui-testing") {
                await NotificationManager.shared.requestAuthorizationIfNeeded()
            }
            // Auto-sync on launch when there's at least one app and the last
            // sync is older than 2 hours. Keeps re-opens cheap, fresh data
            // available without a manual click.
            await autoSyncIfStale()
        }
        .sheet(isPresented: $showAddApp) {
            AddAppView(prefilledInput: addAppPrefill) { newApp in
                selection = .app(newApp.id)
                addAppPrefill = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .orbionShowAddApp)) { _ in
            showAddApp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .orbionSyncNow)) { _ in
            Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .orbionRequestRemoveApp)) { note in
            if let appId = note.object as? UUID, let app = apps.first(where: { $0.id == appId }) {
                pendingDeletion = app
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .orbionExportKeywordsCSV)) { _ in
            exportKeywordsCSV()
        }
        .onReceive(NotificationCenter.default.publisher(for: .orbionShowResearch)) { _ in
            selection = .research
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .orbionLoadDemoApps)) { _ in
            Task {
                let count = await DemoSeed.populate(in: context)
                if count > 0 {
                    await SyncCoordinator.shared.runDailyRefresh(context: context)
                }
            }
        }
        #endif
        .alert(
            pendingDeletion.map { "Remove \($0.name) from Orbion?" } ?? "",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            )
        ) {
            Button("Remove", role: .destructive) {
                if let app = pendingDeletion { delete(app) }
                pendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { pendingDeletion = nil }
        } message: {
            if let app = pendingDeletion {
                Text(deletionSummary(for: app))
            }
        }
    }

    private func autoSyncIfStale() async {
        guard !apps.isEmpty else { return }
        let last = settings?.lastSyncedAt
        let twoHoursAgo = Date().addingTimeInterval(-2 * 3600)
        if last == nil || last! < twoHoursAgo {
            await SyncCoordinator.shared.runDailyRefresh(context: context)
        }
    }

    private func exportKeywordsCSV() {
        let csv = KeywordCSVExport.makeCSV(in: context)
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "orbion-keywords-\(ISO8601DateFormatter().string(from: .now)).csv"
        if let csvType = UTType(filenameExtension: "csv") {
            panel.allowedContentTypes = [csvType]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? csv.write(to: url, atomically: true, encoding: .utf8)
    }

    private func delete(_ app: TrackedApp) {
        if case .app(let id) = selection, id == app.id {
            selection = .dashboard
        }
        context.delete(app)
        try? context.save()
    }

    private func deletionSummary(for app: TrackedApp) -> String {
        let keywords = app.trackedKeywords.filter { $0.status != .deleted }.count
        let rankings = app.rankings.count
        let competitors = app.competitors.count
        let reviews = app.reviews.count
        let snapshots = app.metadataSnapshots.count
        let reports = app.weeklyReports.count
        let pendingChanges = app.pendingChanges.count

        var parts: [String] = []
        if keywords > 0 { parts.append("\(keywords) keyword\(keywords == 1 ? "" : "s")") }
        if rankings > 0 { parts.append("\(rankings.formatted()) position observation\(rankings == 1 ? "" : "s")") }
        if competitors > 0 { parts.append("\(competitors) competitor\(competitors == 1 ? "" : "s")") }
        if reviews > 0 { parts.append("\(reviews.formatted()) review\(reviews == 1 ? "" : "s")") }
        if snapshots > 0 { parts.append("\(snapshots) metadata snapshot\(snapshots == 1 ? "" : "s")") }
        if reports > 0 { parts.append("\(reports) weekly plan\(reports == 1 ? "" : "s")") }
        if pendingChanges > 0 { parts.append("\(pendingChanges) tracked rewrite\(pendingChanges == 1 ? "" : "s")") }

        if parts.isEmpty {
            return "This app will be removed from Orbion. Cannot be undone."
        }
        let detail = parts.joined(separator: ", ")
        return "All linked data will be deleted (\(detail)). The app stays on the App Store - Orbion just stops tracking it. Cannot be undone."
    }

    private var mainSplitView: some View {
        NavigationSplitView {
            Sidebar(
                selection: $selection,
                apps: apps,
                onAddApp: { showAddApp = true },
                onRequestDelete: { app in pendingDeletion = app },
                onRetrySync: {
                    Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
                },
                onShowPaywall: { showPaywallSheet = true }
            )
        } detail: {
            DetailContainer(selection: selection, apps: apps)
        }
    }
}

private struct Sidebar: View {
    @Binding var selection: SidebarSelection?
    let apps: [TrackedApp]
    let onAddApp: () -> Void
    let onRequestDelete: (TrackedApp) -> Void
    let onRetrySync: () -> Void
    let onShowPaywall: () -> Void

    private var progress: SyncProgress { SyncCoordinator.shared.progress }
    private let subscription = SubscriptionManager.shared

    var body: some View {
        VStack(spacing: 0) {
            list
            if case .trial(let daysLeft) = subscription.entitlement {
                trialFooter(daysLeft: daysLeft)
            }
            if progress.isRunning {
                syncFooter
            } else if let error = progress.lastError {
                errorFooter(error: error)
            }
        }
        .navigationSplitViewColumnWidth(min: 220, ideal: 250)
        .toolbar {
            ToolbarItem {
                Button(action: onAddApp) {
                    Label("Add App", systemImage: "plus")
                }
                .help("Add a new App Store app to track (⌘⇧N)")
            }
        }
    }

    private func trialFooter(daysLeft: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "clock")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Free trial — \(daysLeft) day\(daysLeft == 1 ? "" : "s") left")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Subscribe") { onShowPaywall() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary)
    }

    @ViewBuilder
    private func errorFooter(error: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.caption)
                Text(progress.hasIssues ? "Sync completed with issues" : "Sync failed")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button {
                    SyncCoordinator.shared.progress.lastError = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
            Text(error)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            Button {
                onRetrySync()
            } label: {
                Label("Retry", systemImage: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12))
    }

    private var syncFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(progress.currentStep?.rawValue ?? "Syncing…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if progress.totalCount > 0 {
                ProgressView(value: Double(progress.processedCount),
                             total: Double(progress.totalCount))
                    .progressViewStyle(.linear)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary)
    }

    @State private var hoveredAppID: UUID?

    private var list: some View {
        List(selection: $selection) {
            Section {
                Label("Dashboard", systemImage: "house")
                    .symbolRenderingMode(.hierarchical)
                    .tag(SidebarSelection.dashboard)
                Label("Research", systemImage: "magnifyingglass")
                    .symbolRenderingMode(.hierarchical)
                    .tag(SidebarSelection.research)
                Label("Apple Charts", systemImage: "chart.bar.xaxis")
                    .symbolRenderingMode(.hierarchical)
                    .accessibilityIdentifier("sidebar.charts")
                    .tag(SidebarSelection.charts)
            }

            Section("Apps") {
                ForEach(apps) { app in
                    HStack(spacing: 8) {
                        AppIcon(url: app.iconUrl, size: 18)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(app.name)
                                .lineLimit(1)
                            Text("\(Countries.flag(for: app.country)) \(app.country.uppercased())")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 1)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(hoveredAppID == app.id ? Color.primary.opacity(0.06) : .clear)
                    )
                    .onHover { hovering in
                        hoveredAppID = hovering ? app.id : (hoveredAppID == app.id ? nil : hoveredAppID)
                    }
                    .tag(SidebarSelection.app(app.id))
                    .contextMenu {
                        Button {
                            if let url = app.appStoreUrl {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label("Open in App Store", systemImage: "arrow.up.forward.app")
                        }
                        .disabled(app.appStoreUrl == nil)

                        Divider()

                        Button(role: .destructive) {
                            onRequestDelete(app)
                        } label: {
                            Label("Remove from Orbion…", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }
}

private struct DetailContainer: View {
    let selection: SidebarSelection?
    let apps: [TrackedApp]

    var body: some View {
        switch selection {
        case .dashboard, nil:
            DashboardView(apps: apps)
        case .research:
            ResearchView()
        case .charts:
            AppleChartsView()
        case .app(let id):
            if let app = apps.first(where: { $0.id == id }) {
                AppDetailView(app: app)
            } else {
                ContentUnavailableView("App not found", systemImage: "questionmark.app.dashed")
            }
        }
    }
}

struct AppIcon: View {
    let url: URL?
    var size: CGFloat = 36

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable()
                    .aspectRatio(contentMode: .fit)
            case .empty, .failure:
                RoundedRectangle(cornerRadius: size * 0.22)
                    .fill(Color.secondary.opacity(0.2))
                    .overlay {
                        Image(systemName: "app.fill")
                            .foregroundStyle(.secondary)
                    }
            @unknown default:
                EmptyView()
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22))
    }
}
