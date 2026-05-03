//
//  RootView.swift
//  Orbion
//

import SwiftUI
import SwiftData

enum SidebarSelection: Hashable {
    case dashboard
    case research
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

    private var settings: UserSettings? { settingsArr.first }

    var body: some View {
        Group {
            if let settings, !settings.onboardingCompleted {
                OnboardingView()
            } else {
                mainSplitView
            }
        }
        .task {
            // Ensure settings row exists.
            _ = UserSettingsRepository.current(in: context)
            // Ask for notification permission once.
            await NotificationManager.shared.requestAuthorizationIfNeeded()
            // Refresh subscription entitlements (no-op until products are live).
            await SubscriptionManager.shared.refresh(in: context)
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
        let experiments = app.experiments.count
        let reports = app.weeklyReports.count

        var parts: [String] = []
        if keywords > 0 { parts.append("\(keywords) keyword\(keywords == 1 ? "" : "s")") }
        if rankings > 0 { parts.append("\(rankings.formatted()) ranking\(rankings == 1 ? "" : "s")") }
        if competitors > 0 { parts.append("\(competitors) competitor\(competitors == 1 ? "" : "s")") }
        if reviews > 0 { parts.append("\(reviews.formatted()) review\(reviews == 1 ? "" : "s")") }
        if snapshots > 0 { parts.append("\(snapshots) metadata snapshot\(snapshots == 1 ? "" : "s")") }
        if experiments > 0 { parts.append("\(experiments) experiment\(experiments == 1 ? "" : "s")") }
        if reports > 0 { parts.append("\(reports) weekly plan\(reports == 1 ? "" : "s")") }

        if parts.isEmpty {
            return "This app will be removed from Orbion. Cannot be undone."
        }
        let detail = parts.joined(separator: ", ")
        return "All linked data will be deleted (\(detail)). The app stays on the App Store — Orbion just stops tracking it. Cannot be undone."
    }

    private var mainSplitView: some View {
        NavigationSplitView {
            Sidebar(
                selection: $selection,
                apps: apps,
                onAddApp: { showAddApp = true },
                onRequestDelete: { app in pendingDeletion = app }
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

    var body: some View {
        List(selection: $selection) {
            Section {
                Label("Dashboard", systemImage: "house")
                    .tag(SidebarSelection.dashboard)
                Label("Research", systemImage: "magnifyingglass")
                    .tag(SidebarSelection.research)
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
