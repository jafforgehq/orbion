//
//  SettingsView.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            AISettingsTab()
                .tabItem { Label("AI", systemImage: "sparkles") }
            IntegrationsSettingsTab()
                .tabItem { Label("Integrations", systemImage: "link") }
            DataSettingsTab()
                .tabItem { Label("Data", systemImage: "internaldrive") }
        }
        .frame(width: 540, height: 420)
    }
}

private struct GeneralSettingsTab: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]

    var body: some View {
        Form {
            if let settings = settingsArr.first {
                Section("Defaults") {
                    Picker("Primary country", selection: Binding(
                        get: { settings.primaryCountry },
                        set: { newValue in
                            try? UserSettingsRepository.update(in: context) { $0.primaryCountry = newValue }
                        }
                    )) {
                        ForEach(Countries.supported) { c in
                            Text("\(c.flag) \(c.name)").tag(c.code)
                        }
                    }
                }
                Section("Notifications") {
                    Toggle("Enable notifications", isOn: Binding(
                        get: { settings.notificationsEnabled },
                        set: { newValue in
                            try? UserSettingsRepository.update(in: context) { $0.notificationsEnabled = newValue }
                        }
                    ))
                }
            } else {
                Text("Loading…")
            }
        }
        .formStyle(.grouped)
    }
}

private struct AISettingsTab: View {
    var body: some View {
        Form {
            Section("On-device AI") {
                LabeledContent("Provider", value: "Apple Foundation Models")
                Text("Orbion uses Apple Intelligence on-device for keyword suggestions, review reply drafting, weekly plans, and metadata rewriting. Nothing leaves your Mac. No API key needed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Requirements") {
                Text("• macOS 26 (Tahoe) or later")
                    .font(.callout)
                Text("• Apple Intelligence enabled in System Settings")
                    .font(.callout)
                Text("On unsupported Macs, AI features fall back to deterministic heuristics — Orbion stays fully usable.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct IntegrationsSettingsTab: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]
    @State private var showSearchAdsOnboarding = false
    @State private var confirmDisconnectASA = false

    var body: some View {
        Form {
            Section("Apple Search Ads") {
                if let s = settingsArr.first {
                    if s.searchAdsConnected {
                        LabeledContent("Status", value: "Connected")
                        if let org = s.searchAdsOrgId {
                            LabeledContent("Org ID", value: org)
                        }
                        if let key = s.searchAdsKeyId {
                            LabeledContent("Key ID", value: key)
                        }
                        Button("Reconnect…") { showSearchAdsOnboarding = true }
                        Button("Disconnect", role: .destructive) { confirmDisconnectASA = true }
                    } else {
                        LabeledContent("Status", value: "Not connected")
                        Button("Connect Apple Search Ads…") { showSearchAdsOnboarding = true }
                            .buttonStyle(.borderedProminent)
                        Text("Free, ~3 minutes. Adds Apple's official keyword popularity numbers next to Orbion's Demand Index, and unlocks Apple-suggested keywords on the Keywords tab. Region-locked — Apple Search Ads isn't available in every country.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showSearchAdsOnboarding) {
            SearchAdsOnboardingSheet()
        }
        .alert("Disconnect Apple Search Ads?", isPresented: $confirmDisconnectASA) {
            Button("Disconnect", role: .destructive) {
                SearchAdsCredentials.disconnect(in: context)
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Removes the saved credentials and the .p8 key from Keychain. Apple's popularity badges will go blank until you reconnect; Orbion's Demand Index will continue working.")
        }
    }
}

private struct DataSettingsTab: View {
    @Environment(\.modelContext) private var context
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section("Sync") {
                if let lastSync = SyncCoordinator.shared.progress.lastCompletedAt {
                    LabeledContent("Last sync", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                } else {
                    LabeledContent("Last sync", value: "Never")
                }
                Button("Sync Now") {
                    Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
                }
            }

            Section("Danger zone") {
                Button("Delete all data…", role: .destructive) {
                    confirmDelete = true
                }
                .alert("Delete all Orbion data?", isPresented: $confirmDelete) {
                    Button("Delete", role: .destructive) { deleteAll() }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text("This removes every tracked app, keyword, ranking, review, and report. Cannot be undone.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func deleteAll() {
        // Per-row deletion. SwiftData's `context.delete(model:)` batch API
        // hits "mandatory OTO nullify inverse" constraint-trigger errors when
        // multiple cascade rules converge on the same child row. Fetching
        // each row and deleting individually lets SwiftData process the
        // cascades in-memory without the batch optimizer in the way.
        deleteAllFetched(KeywordResearchSnapshot.self)
        deleteAllFetched(AIGenerationLog.self)
        deleteAllFetched(WeeklyASOReport.self)
        deleteAllFetched(ReviewTheme.self)
        deleteAllFetched(Review.self)
        deleteAllFetched(AppMetadataSnapshot.self)
        deleteAllFetched(SerpResult.self)
        deleteAllFetched(SerpSnapshot.self)
        deleteAllFetched(CompetitorKeywordOverlap.self)
        deleteAllFetched(KeywordPopularity.self)
        deleteAllFetched(KeywordRanking.self)
        deleteAllFetched(Competitor.self)
        deleteAllFetched(TrackedKeyword.self)
        deleteAllFetched(TrackedApp.self)
        // UserSettings is the singleton — keep it.
        try? context.save()
    }

    private func deleteAllFetched<T: PersistentModel>(_ type: T.Type) {
        let items = (try? context.fetch(FetchDescriptor<T>())) ?? []
        for item in items { context.delete(item) }
    }
}
