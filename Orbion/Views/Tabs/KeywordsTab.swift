//
//  KeywordsTab.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct KeywordsTab: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]
    let app: TrackedApp

    @State private var newKeyword: String = ""
    @State private var newKeywordCountry: String = ""
    @State private var checkingKeywordId: UUID?
    @State private var errorMessage: String?
    @State private var showSearchAdsOnboarding = false
    @State private var suggestedKeywords: [RecommendationRow] = []
    @State private var loadingSuggestions = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                searchAdsBannerIfNeeded
                addRow
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                Divider()
                keywordTable
                if !suggestedKeywords.isEmpty {
                    Divider()
                    suggestionsPanel
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let kw = app.trackedKeywords.first(where: { $0.id == id }) {
                    KeywordDetailView(keyword: kw)
                } else {
                    ContentUnavailableView("Keyword not found", systemImage: "questionmark.circle")
                }
            }
        }
        .onAppear {
            if newKeywordCountry.isEmpty { newKeywordCountry = app.country }
        }
        .task(id: settingsArr.first?.searchAdsConnected) {
            await loadSuggestions()
        }
        .sheet(isPresented: $showSearchAdsOnboarding) {
            SearchAdsOnboardingSheet()
        }
    }

    @ViewBuilder
    private var searchAdsBannerIfNeeded: some View {
        if let s = settingsArr.first, !s.searchAdsConnected {
            HStack(spacing: 12) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Want more accurate popularity? Connect Apple Search Ads.")
                        .font(.callout.weight(.medium))
                    Text("Orbion's free Demand Index already runs on every sync. Apple Search Ads (free, ~3 min) replaces it with Apple's official numbers and unlocks Apple-suggested keywords. Available in supported regions only.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Connect…") { showSearchAdsOnboarding = true }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.tint.opacity(0.08))
        }
    }

    private var suggestionsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Suggested by Apple Search Ads", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                if loadingSuggestions {
                    ProgressView().controlSize(.small)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestedKeywords.prefix(20), id: \.keyword) { rec in
                        suggestionChip(rec)
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func suggestionChip(_ rec: RecommendationRow) -> some View {
        let alreadyTracked = app.trackedKeywords.contains { $0.keyword == (rec.keyword ?? "").lowercased() }
        return HStack(spacing: 6) {
            Text(rec.keyword ?? "")
                .lineLimit(1)
            if let pop = rec.popularity {
                Text("\(pop)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            if alreadyTracked {
                Image(systemName: "checkmark").foregroundStyle(.green)
            } else {
                Button {
                    addSuggestion(rec)
                } label: {
                    Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.background.tertiary, in: Capsule())
    }

    private func addSuggestion(_ rec: RecommendationRow) {
        guard let keyword = rec.keyword?.lowercased() else { return }
        let country = (rec.countryOrRegion?.lowercased() ?? app.country)
        if app.trackedKeywords.contains(where: { $0.keyword == keyword && $0.country == country && $0.status != .deleted }) {
            return
        }
        let kw = TrackedKeyword(
            keyword: keyword,
            country: country,
            status: .active,
            addedManually: false,
            notes: "Suggested by Apple Search Ads",
            app: app
        )
        context.insert(kw)
        try? context.save()
    }

    private func loadSuggestions() async {
        suggestedKeywords = []
        guard let s = settingsArr.first, s.searchAdsConnected else { return }
        guard let adamId = Int(app.appStoreId) else { return }
        loadingSuggestions = true
        defer { loadingSuggestions = false }
        do {
            let bundle = try SearchAdsCredentials.bundle(in: context)
            suggestedKeywords = try await SearchAdsClient.shared.recommendations(
                adamId: adamId,
                countries: [app.country.uppercased()],
                credentials: bundle
            )
        } catch {
            // Silent failure — banner already explains the disconnected state, and
            // recommendations are a nice-to-have.
        }
    }

    private var addRow: some View {
        HStack {
            TextField("Add a keyword (e.g. \"productivity timer\")", text: $newKeyword)
                .textFieldStyle(.roundedBorder)
                .onSubmit { addKeyword() }

            Picker("", selection: $newKeywordCountry) {
                ForEach(Countries.supported) { c in
                    Text("\(c.flag) \(c.code.uppercased())").tag(c.code)
                }
            }
            .frame(width: 120)
            .labelsHidden()

            Button {
                addKeyword()
            } label: {
                Label("Add", systemImage: "plus")
            }
            .disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var keywordTable: some View {
        let activeKeywords = app.trackedKeywords
            .filter { $0.status != .deleted }
            .sorted { $0.createdAt < $1.createdAt }

        return Group {
            if activeKeywords.isEmpty {
                ContentUnavailableView("No keywords yet",
                                       systemImage: "key",
                                       description: Text("Add a keyword above to start tracking its rank for this app."))
            } else {
                Table(activeKeywords) {
                    TableColumn("Keyword") { kw in
                        NavigationLink(value: kw.id) {
                            VStack(alignment: .leading) {
                                Text(kw.keyword)
                                if kw.status == .paused {
                                    Text("Paused").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    TableColumn("Country") { kw in
                        Text("\(Countries.flag(for: kw.country)) \(kw.country.uppercased())")
                    }
                    .width(70)
                    TableColumn("Rank") { kw in
                        Text(latestRankText(for: kw))
                            .font(.system(.body, design: .monospaced))
                    }
                    .width(70)
                    TableColumn("7d Δ") { kw in
                        deltaPill(for: kw)
                    }
                    .width(60)
                    TableColumn("Demand") { kw in
                        popularityCell(for: kw)
                    }
                    .width(95)
                    TableColumn("Last checked") { kw in
                        Text(lastCheckedText(for: kw))
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                    TableColumn("") { kw in
                        rowActions(for: kw)
                    }
                    .width(160)
                }
            }
        }
        .alert("Couldn't add keyword", isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func rowActions(for kw: TrackedKeyword) -> some View {
        HStack(spacing: 6) {
            Button {
                Task { await checkNow(kw) }
            } label: {
                if checkingKeywordId == kw.id {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .help("Check rank now")
            .buttonStyle(.borderless)

            Button {
                togglePause(kw)
            } label: {
                Image(systemName: kw.status == .active ? "pause.fill" : "play.fill")
            }
            .help(kw.status == .active ? "Pause tracking" : "Resume tracking")
            .buttonStyle(.borderless)

            Button {
                deleteKeyword(kw)
            } label: {
                Image(systemName: "trash")
            }
            .help("Delete keyword")
            .buttonStyle(.borderless)
        }
    }

    private func latestRankText(for kw: TrackedKeyword) -> String {
        let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
        guard let latest = sorted.first else { return "—" }
        if let pos = latest.position { return "#\(pos)" }
        return "—"
    }

    private func lastCheckedText(for kw: TrackedKeyword) -> String {
        let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
        guard let latest = sorted.first else { return "Never" }
        return latest.checkedAt.formatted(.relative(presentation: .named))
    }

    @ViewBuilder
    private func popularityCell(for kw: TrackedKeyword) -> some View {
        // Prefer ASA when present (more accurate); otherwise fall back to
        // Orbion Demand Index, then Reddit signal.
        let priority: [PopularityProvider] = [.appleSearchAds, .orbionDemandIndex, .redditSignal]
        let chosen = priority.lazy
            .compactMap { provider in
                kw.popularitySamples
                    .filter { $0.providerRaw == provider.rawValue }
                    .max { $0.fetchedAt < $1.fetchedAt }
            }
            .first

        if let chosen {
            HStack(spacing: 4) {
                Text("\(chosen.popularityScore)")
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(popularityColor(for: chosen.popularityScore))
                Text(chosen.provider.shortBadge)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(.background.tertiary, in: Capsule())
            }
            .help("\(chosen.provider.displayName) score, refreshed \(chosen.fetchedAt.formatted(.relative(presentation: .named)))")
        } else {
            Text("—").foregroundStyle(.tertiary)
        }
    }

    private func popularityColor(for score: Int) -> Color {
        switch score {
        case 70...: return .green
        case 40..<70: return .blue
        case 20..<40: return .orange
        default: return .secondary
        }
    }

    @ViewBuilder
    private func deltaPill(for kw: TrackedKeyword) -> some View {
        let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        if let latest = sorted.first, let lp = latest.position,
           let earlier = sorted.first(where: { $0.checkedAt <= cutoff }), let pp = earlier.position
        {
            let delta = lp - pp
            if delta == 0 {
                Text("0").foregroundStyle(.secondary)
            } else {
                let isPositive = delta < 0   // lower number = better rank
                Text("\(delta > 0 ? "+" : "")\(delta)")
                    .font(.system(.body, design: .monospaced).weight(.medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .foregroundStyle(.white)
                    .background((isPositive ? Color.green : Color.red), in: Capsule())
            }
        } else {
            Text("—").foregroundStyle(.tertiary)
        }
    }

    private func addKeyword() {
        let trimmed = newKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = trimmed.lowercased()
        if app.trackedKeywords.contains(where: { $0.keyword == normalized && $0.country == newKeywordCountry && $0.status != .deleted }) {
            errorMessage = "That keyword is already tracked for this country."
            return
        }
        // Plan limit gate.
        let settings = UserSettingsRepository.current(in: context)
        let quotas = PlanLimits.quotas(for: settings.subscriptionStatus)
        let activeCount = (try? context.fetch(FetchDescriptor<TrackedKeyword>(
            predicate: #Predicate { $0.statusRaw == "active" }
        )).count) ?? 0
        if activeCount >= quotas.keywordsTracked {
            errorMessage = PlanGateError.keywordsLimitReached(limit: quotas.keywordsTracked).errorDescription
            return
        }
        let keyword = TrackedKeyword(
            keyword: trimmed,
            country: newKeywordCountry,
            status: .active,
            addedManually: true,
            app: app
        )
        context.insert(keyword)
        try? context.save()
        newKeyword = ""
    }

    private func togglePause(_ kw: TrackedKeyword) {
        kw.status = kw.status == .active ? .paused : .active
        kw.updatedAt = .now
        try? context.save()
    }

    private func deleteKeyword(_ kw: TrackedKeyword) {
        context.delete(kw)
        try? context.save()
    }

    private func checkNow(_ kw: TrackedKeyword) async {
        checkingKeywordId = kw.id
        defer { checkingKeywordId = nil }
        do {
            _ = try await SyncCoordinator.shared.checkRank(for: kw, in: context)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
