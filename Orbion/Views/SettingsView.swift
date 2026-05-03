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
            SearchAdsSettingsTab()
                .tabItem { Label("Search Ads", systemImage: "chart.line.uptrend.xyaxis") }
            DeepLSettingsTab()
                .tabItem { Label("DeepL", systemImage: "globe") }
            SubscriptionSettingsTab()
                .tabItem { Label("Subscription", systemImage: "creditcard") }
            DataSettingsTab()
                .tabItem { Label("Data", systemImage: "internaldrive") }
        }
        .frame(width: 540, height: 380)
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
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]

    var body: some View {
        Form {
            if let settings = settingsArr.first {
                Section("Provider") {
                    Picker("Preferred provider", selection: Binding(
                        get: { settings.preferredAIProvider },
                        set: { newValue in
                            try? UserSettingsRepository.update(in: context) { $0.preferredAIProvider = newValue }
                        }
                    )) {
                        Text("Foundation Models (on-device)").tag(AIProvider.foundationModels)
                        Text("Anthropic Claude (cloud)").tag(AIProvider.anthropic)
                    }
                    .pickerStyle(.radioGroup)
                }
                Section("Anthropic") {
                    Text(settings.hasAnthropicAPIKey ? "API key stored in Keychain." : "No API key stored.")
                        .foregroundStyle(.secondary)
                    Button("Manage Anthropic API key…") {
                        // Phase 11: Keychain-backed entry sheet.
                    }
                    .disabled(true)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct SearchAdsSettingsTab: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]
    @State private var showOnboarding = false
    @State private var confirmDisconnect = false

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
                        Button("Reconnect…") { showOnboarding = true }
                        Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                    } else {
                        LabeledContent("Status", value: "Not connected")
                        Button("Connect Apple Search Ads…") { showOnboarding = true }
                            .buttonStyle(.borderedProminent)
                        Text("Free — gives Orbion popularity scores for every tracked keyword.")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showOnboarding) {
            SearchAdsOnboardingSheet()
        }
        .alert("Disconnect Apple Search Ads?", isPresented: $confirmDisconnect) {
            Button("Disconnect", role: .destructive) {
                SearchAdsCredentials.disconnect(in: context)
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This removes your saved credentials from Orbion. The .p8 private key in Keychain will be deleted; popularity columns will go blank until you reconnect.")
        }
    }
}

private struct DeepLSettingsTab: View {
    var body: some View {
        Form {
            Section("DeepL Pro") {
                Text("DeepL localization is available with Pro.").foregroundStyle(.secondary)
                Button("Add API key…") { }
                    .disabled(true)
                Text("Coming in Phase 10.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct SubscriptionSettingsTab: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]

    var body: some View {
        Form {
            if let s = settingsArr.first {
                Section("Current plan") {
                    LabeledContent("Plan", value: s.subscriptionStatus.rawValue.capitalized)
                    if let expiry = s.subscriptionExpiresAt {
                        LabeledContent("Renews", value: expiry.formatted(date: .long, time: .omitted))
                    }
                }
                Section("Plan limits") {
                    let q = PlanLimits.quotas(for: s.subscriptionStatus)
                    LabeledContent("Apps", value: q.appsTracked == PlanQuotas.unlimited ? "Unlimited" : "\(q.appsTracked)")
                    LabeledContent("Keywords", value: q.keywordsTracked == PlanQuotas.unlimited ? "Unlimited" : "\(q.keywordsTracked)")
                    LabeledContent("Competitors per app", value: q.competitorsPerApp == PlanQuotas.unlimited ? "Unlimited" : "\(q.competitorsPerApp)")
                    LabeledContent("Weekly AI plan", value: q.weeklyAIPlan ? "Yes" : "No")
                    LabeledContent("Metadata diffs", value: q.metadataSnapshots ? "Yes" : "No")
                }
                Section("Manage") {
                    Button("Manage Subscription in App Store") { }
                        .disabled(true)
                    Text("StoreKit 2 wiring activates once Orbion's App Store Connect products are live.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Section("Developer") {
                    Picker("Override plan (dev only)", selection: Binding(
                        get: { s.subscriptionStatus },
                        set: { newValue in SubscriptionManager.shared.setStatusOverride(newValue, in: context) }
                    )) {
                        Text("Free").tag(SubscriptionStatus.free)
                        Text("Pro").tag(SubscriptionStatus.pro)
                        Text("Lifetime").tag(SubscriptionStatus.lifetime)
                    }
                    .pickerStyle(.segmented)
                    Text("Until StoreKit is wired, use this to test feature gates.")
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
        .formStyle(.grouped)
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
        for type in OrbionSchema.allModels {
            try? context.delete(model: type)
        }
        try? context.save()
    }
}
