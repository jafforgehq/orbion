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
    // Default to a valid country code so the Picker has a matching tag on
    // first render. onAppear updates this to app.country once we have it.
    @State private var newKeywordCountry: String = "us"
    @State private var checkingKeywordId: UUID?
    @State private var errorMessage: String?

    @State private var reviewSuggestions: [ReviewKeywordCandidate] = []
    @State private var loadingReviewSuggestions = false
    @State private var reviewSuggestError: String?

    @State private var asaSuggestions: [RecommendationRow] = []
    @State private var loadingASASuggestions = false
    @State private var showASAOnboarding = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                asaPrompt
                addRow
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                Divider()
                keywordTable
                if !asaSuggestions.isEmpty {
                    Divider()
                    asaSuggestionsPanel
                }
                Divider()
                reviewSuggestionsPanel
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
            await loadASASuggestions()
        }
        .sheet(isPresented: $showASAOnboarding) {
            SearchAdsOnboardingSheet()
        }
    }

    /// One-line dismissible prompt. Shows only when ASA is not connected and
    /// the user hasn't dismissed it. Disappears the moment they connect or
    /// click the close icon.
    @ViewBuilder
    private var asaPrompt: some View {
        if let s = settingsArr.first, !s.searchAdsConnected, !s.dismissedASAPrompt {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.tint)
                    .font(.caption)
                Button {
                    showASAOnboarding = true
                } label: {
                    Text("Connect Apple Search Ads for Apple's official keyword popularity →")
                        .font(.caption)
                        .foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    try? UserSettingsRepository.update(in: context) { $0.dismissedASAPrompt = true }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(.tint.opacity(0.06))
        }
    }

    private var asaSuggestionsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Suggested by Apple Search Ads", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                if loadingASASuggestions {
                    ProgressView().controlSize(.small)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(asaSuggestions.prefix(20), id: \.keyword) { rec in
                        asaSuggestionChip(rec)
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func asaSuggestionChip(_ rec: RecommendationRow) -> some View {
        let alreadyTracked = app.trackedKeywords.contains { $0.keyword == (rec.keyword ?? "").lowercased() }
        return HStack(spacing: 6) {
            Text(rec.keyword ?? "").lineLimit(1)
            if let pop = rec.popularity {
                Text("\(pop)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            if alreadyTracked {
                Image(systemName: "checkmark").foregroundStyle(.green)
            } else {
                Button {
                    addASASuggestion(rec)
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

    private func addASASuggestion(_ rec: RecommendationRow) {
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

    private func loadASASuggestions() async {
        asaSuggestions = []
        guard let s = settingsArr.first, s.searchAdsConnected else { return }
        guard let adamId = Int(app.appStoreId) else { return }
        loadingASASuggestions = true
        defer { loadingASASuggestions = false }
        do {
            let bundle = try SearchAdsCredentials.bundle(in: context)
            asaSuggestions = try await SearchAdsClient.shared.recommendations(
                adamId: adamId,
                countries: [app.country.uppercased()],
                credentials: bundle
            )
        } catch {
            // Silent fail — chip strip just doesn't render.
        }
    }

    private var reviewSuggestionsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Suggested from reviews", systemImage: "text.bubble.fill")
                    .font(.headline)
                Text("On-device, AI-extracted from how users describe your app")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if loadingReviewSuggestions {
                    ProgressView().controlSize(.small)
                }
                Button {
                    Task { await loadReviewSuggestions() }
                } label: {
                    Label(reviewSuggestions.isEmpty ? "Extract" : "Refresh",
                          systemImage: "sparkles")
                }
                .buttonStyle(.bordered)
                .disabled(loadingReviewSuggestions || app.reviews.count < 8)
            }
            if app.reviews.count < 8 {
                Text("Need at least 8 reviews. Sync first to populate review data.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else if reviewSuggestions.isEmpty {
                Text("Tap Extract to surface keyword candidates pulled from how users describe your app.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(reviewSuggestions) { sugg in
                            reviewSuggestionChip(sugg)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .alert("Couldn't extract keywords",
               isPresented: Binding(get: { reviewSuggestError != nil }, set: { _ in reviewSuggestError = nil })) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(reviewSuggestError ?? "")
        }
    }

    private func reviewSuggestionChip(_ sugg: ReviewKeywordCandidate) -> some View {
        let alreadyTracked = app.trackedKeywords.contains { $0.keyword == sugg.keyword && $0.status != .deleted }
        return HStack(spacing: 6) {
            Text(sugg.keyword).lineLimit(1)
            Text("\(sugg.mentionCount)×")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            if alreadyTracked {
                Image(systemName: "checkmark").foregroundStyle(.green)
            } else {
                Button {
                    addReviewSuggestion(sugg)
                } label: {
                    Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
            }
        }
        .help(sugg.reason)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.background.tertiary, in: Capsule())
    }

    private func addReviewSuggestion(_ sugg: ReviewKeywordCandidate) {
        if app.trackedKeywords.contains(where: { $0.keyword == sugg.keyword && $0.country == app.country && $0.status != .deleted }) {
            return
        }
        let kw = TrackedKeyword(
            keyword: sugg.keyword,
            country: app.country,
            status: .active,
            addedManually: false,
            notes: "From review extraction (\(sugg.mentionCount) mentions): \(sugg.reason)",
            app: app
        )
        context.insert(kw)
        try? context.save()
    }

    private func loadReviewSuggestions() async {
        loadingReviewSuggestions = true
        defer { loadingReviewSuggestions = false }
        do {
            reviewSuggestions = try await ReviewKeywordExtractor.extract(forApp: app)
        } catch {
            reviewSuggestError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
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
                    .width(170)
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
        let providers: [PopularityProvider] = [.appleSearchAds, .orbionDemandIndex]
        let samples: [(PopularityProvider, KeywordPopularity)] = providers.compactMap { provider in
            guard let s = kw.popularitySamples
                .filter({ $0.providerRaw == provider.rawValue })
                .max(by: { $0.fetchedAt < $1.fetchedAt })
            else { return nil }
            return (provider, s)
        }
        if samples.isEmpty {
            Text("—").foregroundStyle(.tertiary)
        } else {
            HStack(spacing: 4) {
                ForEach(Array(samples.enumerated()), id: \.offset) { _, item in
                    providerChip(provider: item.0, sample: item.1)
                }
            }
        }
    }

    private func providerChip(provider: PopularityProvider, sample: KeywordPopularity) -> some View {
        HStack(spacing: 3) {
            Text(provider.shortBadge)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("\(sample.popularityScore)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(popularityColor(for: sample.popularityScore))
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(.background.tertiary, in: Capsule())
        .help("\(provider.displayName): \(sample.popularityScore)/100, refreshed \(sample.fetchedAt.formatted(.relative(presentation: .named)))")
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
