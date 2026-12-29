//
//  SettingsView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import OrbionKit

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            AISettingsTab()
                .tabItem { Label("AI", systemImage: "sparkles") }
            ASCSettingsTab()
                .tabItem { Label("App Store Connect", systemImage: "key.fill") }
            AppleAdsSettingsTab()
                .tabItem { Label("Apple Ads", systemImage: "megaphone") }
            MCPSettingsTab()
                .tabItem { Label("AI Tools", systemImage: "puzzlepiece.extension") }
            DataSettingsTab()
                .tabItem { Label("Data", systemImage: "internaldrive") }
            PrivacyAndSourcesTab()
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
        }
        .frame(width: 640, height: 460)
    }
}

private struct PrivacyAndSourcesTab: View {
    var body: some View {
        Form {
            Section("Privacy") {
                Text("Orbion stores tracked apps, observations, reviews for apps you confirm you manage, and AI outputs locally on this Mac. Apple Foundation Models run on-device. Orbion does not operate an account, analytics, advertising, or cloud synchronization service.")
                    .font(.callout)
                Text("You control retention in Data settings and can delete all locally stored Orbion data at any time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Apple data sources") {
                sourceRow(
                    "Search and Lookup",
                    detail: "Live App Store catalog responses from Apple’s iTunes Search API. Search positions are recorded with storefront and time.",
                    url: URL(string: "https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/")!
                )
                sourceRow(
                    "Official charts",
                    detail: "Top Free and Top Paid positions returned by Apple Marketing Tools RSS. Orbion preserves Apple’s order and keeps time-stamped history locally for movement, tracked-app alerts, comparisons, and exports.",
                    url: URL(string: "https://rss.marketingtools.apple.com/")!
                )
                sourceRow(
                    "Customer reviews",
                    detail: "Recent public reviews from Apple's customer-reviews RSS feed, fetched only for apps you confirm you manage.",
                    url: URL(string: "https://itunes.apple.com/")!
                )
                sourceRow(
                    "Search suggestions",
                    detail: "Apple's App Store search-suggestion (hints) endpoint, used by keyword research to expand terms. It is undocumented and carries no compatibility promise; when it is unavailable Orbion falls back to mining observed result titles.",
                    url: URL(string: "https://search.itunes.apple.com/")!
                )
                sourceRow(
                    "Your app metadata",
                    detail: "Optional App Store Connect access uses credentials stored in Keychain and only reads apps available to that account.",
                    url: URL(string: "https://developer.apple.com/documentation/appstoreconnectapi")!
                )
                sourceRow(
                    "Keyword popularity",
                    detail: "Optional Apple Ads Platform API access reads Apple's monthly search-term popularity report with your own credentials. Scores are Apple's relative 1-100 popularity index, not search volume.",
                    url: URL(string: "https://developer.apple.com/documentation/apple-ads-platform-api")!
                )
            }

            Section("Independent product") {
                Text("Orbion is an independent product and is not affiliated with, sponsored by, or endorsed by Apple Inc. Apple, App Store, and related marks are trademarks of Apple Inc.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func sourceRow(_ title: String, detail: String, url: URL) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Link(title, destination: url)
                .font(.callout.weight(.medium))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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
                            _ = try? UserSettingsRepository.update(in: context) { $0.primaryCountry = newValue }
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
                            _ = try? UserSettingsRepository.update(in: context) { $0.notificationsEnabled = newValue }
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
                Text("On unsupported Macs, AI features fall back to deterministic heuristics - Orbion stays fully usable.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - App Store Connect

private struct ASCSettingsTab: View {
    enum Status: Equatable {
        case ok(String)
        case error(String)

        var text: String {
            switch self {
            case .ok(let s), .error(let s): return s
            }
        }

        var color: Color {
            switch self {
            case .ok: return .secondary
            case .error: return .red
            }
        }
    }

    @State private var isConfigured: Bool = ASCCredentials.isConfigured
    @State private var issuerId: String = ""
    @State private var keyId: String = ""
    @State private var privateKeyPEM: String = ""
    @State private var pickedFileName: String?
    @State private var showImporter = false
    @State private var testInFlight = false
    @State private var status: Status?

    var body: some View {
        Form {
            Section("App Store Connect API") {
                Text("Connecting your ASC API key lets Orbion read subtitle and keywords-field metadata. Orbion can then detect published changes to those fields without the manual \"Mark as shipped\" tap. Credentials live in your macOS Keychain and never leave this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Link(
                    "Where do I get these?",
                    destination: URL(string: "https://appstoreconnect.apple.com/access/integrations/api")!
                )
                .font(.callout)
            }

            if isConfigured {
                Section("Status") {
                    Label("Connected", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Button("Test connection") { Task { await testConnection() } }
                        .disabled(testInFlight)
                    Button("Disconnect", role: .destructive) { disconnect() }
                    StatusRow(status: status)
                }
            } else {
                Section("Connect") {
                    LabeledContent("Issuer ID") {
                        TextField("00000000-0000-0000-0000-000000000000", text: $issuerId)
                            .textFieldStyle(.roundedBorder)
                            .frame(minWidth: 280)
                    }
                    LabeledContent("Key ID") {
                        TextField("ABCDE12345", text: $keyId)
                            .textFieldStyle(.roundedBorder)
                            .frame(minWidth: 280)
                    }
                    LabeledContent("Private key (.p8)") {
                        Button(pickedFileName ?? "Choose .p8 file…") {
                            showImporter = true
                        }
                    }
                    Button("Connect") { Task { await connect() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canConnect || testInFlight)
                    StatusRow(status: status)
                }
            }
        }
        .formStyle(.grouped)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [Self.p8Type, .data]
        ) { result in
            handleFilePick(result)
        }
    }

    private static let p8Type: UTType = UTType(filenameExtension: "p8") ?? .data

    private var canConnect: Bool {
        !issuerId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !keyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !privateKeyPEM.isEmpty
    }

    private func handleFilePick(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            status = .error(error.localizedDescription)
        case .success(let url):
            let didStart = url.startAccessingSecurityScopedResource()
            defer { if didStart { url.stopAccessingSecurityScopedResource() } }
            do {
                privateKeyPEM = try String(contentsOf: url, encoding: .utf8)
                pickedFileName = url.lastPathComponent
                status = nil
            } catch {
                status = .error("Could not read the .p8 file: \(error.localizedDescription)")
            }
        }
    }

    private func connect() async {
        testInFlight = true
        defer { testInFlight = false }
        let creds = ASCCredentials.Credentials(
            issuerId: issuerId.trimmingCharacters(in: .whitespacesAndNewlines),
            keyId: keyId.trimmingCharacters(in: .whitespacesAndNewlines),
            privateKeyPEM: privateKeyPEM
        )
        do {
            try ASCCredentials.save(creds)
            try await ASCClient.shared.verifyConnection()
            await ASCClient.shared.invalidateToken()
            isConfigured = true
            status = .ok("Connected to App Store Connect.")
            // Clear the form so the secrets are no longer in @State.
            issuerId = ""
            keyId = ""
            privateKeyPEM = ""
            pickedFileName = nil
        } catch {
            // Roll back the partial save so the user isn't stuck with bad creds.
            ASCCredentials.clear()
            await ASCClient.shared.invalidateToken()
            isConfigured = false
            status = .error(error.localizedDescription)
        }
    }

    private func testConnection() async {
        testInFlight = true
        defer { testInFlight = false }
        do {
            try await ASCClient.shared.verifyConnection()
            status = .ok("Connection looks good.")
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    private func disconnect() {
        ASCCredentials.clear()
        Task { await ASCClient.shared.invalidateToken() }
        isConfigured = false
        status = .ok("Disconnected. App Store Connect data will stop populating on the next sync.")
    }
}

private struct StatusRow: View {
    let status: ASCSettingsTab.Status?

    var body: some View {
        if let status {
            Text(status.text)
                .font(.callout)
                .foregroundStyle(status.color)
        }
    }
}

// MARK: - Apple Ads

private struct AppleAdsSettingsTab: View {
    @State private var isConfigured: Bool = AppleAdsCredentials.isConfigured
    @State private var clientId: String = ""
    @State private var teamId: String = ""
    @State private var keyId: String = ""
    @State private var privateKeyPEM: String = ""
    @State private var pickedFileName: String?
    @State private var showImporter = false
    @State private var testInFlight = false
    @State private var status: ASCSettingsTab.Status?

    var body: some View {
        Form {
            Section("Apple Ads API (optional · beta)") {
                Text("Connecting your Apple Ads API credentials adds Apple's own search-term popularity index (1–100) next to tracked keywords. It is a relative popularity ranking, not search volume, and only covers terms Apple reports for a storefront. Credentials live in your macOS Keychain and are only ever sent to Apple.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("Beta: this integration follows Apple's current Ads Platform API documentation but is new — if Connect fails, the exact Apple error appears below. Reports welcome.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text("Requires a free Apple Ads account with an API key (no campaigns or ad spend needed). Apple Ads accounts are not available in every country or region — Orbion works fully without this.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link(
                    "Where do I get these? (Apple Ads → Account Settings → API)",
                    destination: URL(string: "https://searchads.apple.com/")!
                )
                .font(.callout)
            }

            if isConfigured {
                Section("Status") {
                    Label("Connected", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Button("Test connection") { Task { await testConnection() } }
                        .disabled(testInFlight)
                    Button("Disconnect", role: .destructive) { disconnect() }
                    StatusRow(status: status)
                }
            } else {
                Section("Connect") {
                    LabeledContent("Client ID") {
                        TextField("SEARCHADS.00000000-0000-0000-0000-000000000000", text: $clientId)
                            .textFieldStyle(.roundedBorder)
                            .frame(minWidth: 300)
                    }
                    LabeledContent("Team ID") {
                        TextField("SEARCHADS.00000000-0000-0000-0000-000000000000", text: $teamId)
                            .textFieldStyle(.roundedBorder)
                            .frame(minWidth: 300)
                    }
                    LabeledContent("Key ID") {
                        TextField("00000000-0000-0000-0000-000000000000", text: $keyId)
                            .textFieldStyle(.roundedBorder)
                            .frame(minWidth: 300)
                    }
                    LabeledContent("Private key (.pem)") {
                        Button(pickedFileName ?? "Choose key file…") {
                            showImporter = true
                        }
                    }
                    Button("Connect") { Task { await connect() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canConnect || testInFlight)
                    StatusRow(status: status)
                }
            }
        }
        .formStyle(.grouped)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [Self.pemType, Self.p8Type, .data]
        ) { result in
            handleFilePick(result)
        }
    }

    private static let pemType: UTType = UTType(filenameExtension: "pem") ?? .data
    private static let p8Type: UTType = UTType(filenameExtension: "p8") ?? .data

    private var canConnect: Bool {
        !clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !teamId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !keyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !privateKeyPEM.isEmpty
    }

    private func handleFilePick(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            status = .error(error.localizedDescription)
        case .success(let url):
            let didStart = url.startAccessingSecurityScopedResource()
            defer { if didStart { url.stopAccessingSecurityScopedResource() } }
            do {
                privateKeyPEM = try String(contentsOf: url, encoding: .utf8)
                pickedFileName = url.lastPathComponent
                status = nil
            } catch {
                status = .error("Could not read the key file: \(error.localizedDescription)")
            }
        }
    }

    private func connect() async {
        testInFlight = true
        defer { testInFlight = false }
        let creds = AppleAdsCredentials.Credentials(
            clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
            teamId: teamId.trimmingCharacters(in: .whitespacesAndNewlines),
            keyId: keyId.trimmingCharacters(in: .whitespacesAndNewlines),
            privateKeyPEM: privateKeyPEM
        )
        do {
            try AppleAdsCredentials.save(creds)
            let account = try await AppleAdsClient.shared.verifyConnection()
            isConfigured = true
            status = .ok("Connected to Apple Ads (ad account: \(account)). Popularity is collected on the next sync.")
            // Clear the form so the secrets are no longer in @State.
            clientId = ""
            teamId = ""
            keyId = ""
            privateKeyPEM = ""
            pickedFileName = nil
        } catch {
            // Roll back the partial save so the user isn't stuck with bad creds.
            AppleAdsCredentials.clear()
            await AppleAdsClient.shared.invalidateToken()
            isConfigured = false
            status = .error(error.localizedDescription)
        }
    }

    private func testConnection() async {
        testInFlight = true
        defer { testInFlight = false }
        do {
            let account = try await AppleAdsClient.shared.verifyConnection()
            status = .ok("Connection looks good (ad account: \(account)).")
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    private func disconnect() {
        AppleAdsCredentials.clear()
        Task { await AppleAdsClient.shared.invalidateToken() }
        isConfigured = false
        status = .ok("Disconnected. Apple Ads popularity will stop updating; existing samples remain until pruned.")
    }
}

// MARK: - Data

private struct DataSettingsTab: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]
    @AppStorage(AutomaticRefresh.preferenceKey) private var automaticRefresh = true
    @State private var confirmDelete = false
    @State private var cleanupSummary: String?

    var body: some View {
        Form {
            Section("Sync") {
                if let lastSync = settingsArr.first?.lastSyncedAt {
                    LabeledContent("Last complete collection", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                } else {
                    LabeledContent("Last complete collection", value: "Never")
                }
                if let attempt = settingsArr.first?.lastSyncAttemptAt {
                    LabeledContent("Last attempt", value: attempt.formatted(date: .abbreviated, time: .shortened))
                }
                if let issue = settingsArr.first?.lastSyncIssueSummary {
                    Text(issue)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Toggle("Sync tracked apps automatically", isOn: $automaticRefresh)
                Text("Orbion refreshes daily while running and catches up after sleep. On launch it checks for data over two hours old. Press ⌘R to sync manually.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Sync Now") {
                    Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
                }
            }

            if let settings = settingsArr.first {
                Section("Local data retention") {
                    Toggle("Keep raw Apple response payloads", isOn: Binding(
                        get: { settings.retainRawSourcePayloads },
                        set: { value in
                            _ = try? UserSettingsRepository.update(in: context) { $0.retainRawSourcePayloads = value }
                            applyRetention(settings)
                        }
                    ))
                    Text("Normalized app and position history remains available. Raw source payloads are only needed for troubleshooting.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Picker("Raw payloads", selection: Binding(
                        get: { settings.rawPayloadRetentionDays },
                        set: { value in
                            _ = try? UserSettingsRepository.update(in: context) { $0.rawPayloadRetentionDays = value }
                            applyRetention(settings)
                        }
                    )) {
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                        Text("1 year").tag(365)
                    }
                    .disabled(!settings.retainRawSourcePayloads)

                    Picker("Reviews", selection: Binding(
                        get: { settings.reviewRetentionDays },
                        set: { value in
                            _ = try? UserSettingsRepository.update(in: context) { $0.reviewRetentionDays = value }
                            applyRetention(settings)
                        }
                    )) {
                        Text("90 days").tag(90)
                        Text("1 year").tag(365)
                        Text("Keep indefinitely").tag(0)
                    }

                    Picker("Observation history", selection: Binding(
                        get: { settings.observationRetentionDays },
                        set: { value in
                            _ = try? UserSettingsRepository.update(in: context) { $0.observationRetentionDays = value }
                            applyRetention(settings)
                        }
                    )) {
                        Text("90 days").tag(90)
                        Text("1 year").tag(365)
                        Text("2 years").tag(730)
                        Text("Keep indefinitely").tag(0)
                    }
                    Text("Search-response snapshots, observed positions, popularity samples, and chart history older than this are deleted. Bounding this keeps the database from growing indefinitely.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Picker("AI inputs and outputs", selection: Binding(
                        get: { settings.aiGenerationRetentionDays },
                        set: { value in
                            _ = try? UserSettingsRepository.update(in: context) { $0.aiGenerationRetentionDays = value }
                            applyRetention(settings)
                        }
                    )) {
                        Text("30 days").tag(30)
                        Text("90 days").tag(90)
                        Text("1 year").tag(365)
                        Text("Keep indefinitely").tag(0)
                    }
                    Text("Controls how long locally saved AI generation inputs and outputs remain on this Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button("Apply retention now") { applyRetention(settings) }
                    if let cleanupSummary {
                        Text(cleanupSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Danger zone") {
                Button("Delete all data…", role: .destructive) {
                    confirmDelete = true
                }
                .disabled(SyncCoordinator.shared.progress.isRunning)
                .alert("Delete all Orbion data?", isPresented: $confirmDelete) {
                    Button("Delete", role: .destructive) { deleteAll() }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text("This removes every tracked app, keyword, search and chart observation, review, and report. Cannot be undone.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func deleteAll() {
        guard !SyncCoordinator.shared.progress.isRunning else { return }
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
        deleteAllFetched(AppleChartEntry.self)
        deleteAllFetched(AppleChartSnapshot.self)
        deleteAllFetched(SerpResult.self)
        deleteAllFetched(SerpSnapshot.self)
        deleteAllFetched(CompetitorKeywordOverlap.self)
        deleteAllFetched(KeywordPopularity.self)
        deleteAllFetched(KeywordRanking.self)
        deleteAllFetched(Competitor.self)
        deleteAllFetched(TrackedKeyword.self)
        deleteAllFetched(TrackedApp.self)
        // UserSettings is the singleton - keep it.
        try? context.save()
    }

    private func applyRetention(_ settings: UserSettings) {
        let summary = DataRetentionManager.prune(in: context, settings: settings)
        cleanupSummary = summary.hasChanges
            ? "Cleared \(summary.rawPayloadsCleared) raw payload(s), deleted \(summary.reviewsDeleted) review(s), \(summary.aiLogsDeleted) AI log(s), and \(summary.observationsDeleted) old observation(s)."
            : "Nothing needed cleanup."
    }

    private func deleteAllFetched<T: PersistentModel>(_ type: T.Type) {
        let items = (try? context.fetch(FetchDescriptor<T>())) ?? []
        for item in items { context.delete(item) }
    }
}
