//
//  KeywordsTab.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

struct KeywordsTab: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]
    let app: TrackedApp

    @State private var newKeyword: String = ""
    @State private var newKeywordCountry: String

    init(app: TrackedApp) {
        self.app = app
        _newKeywordCountry = State(initialValue: app.country)
    }

    @State private var checkingKeywordId: UUID?
    @State private var errorMessage: String?

    @State private var reviewSuggestions: [ReviewKeywordCandidate] = []
    @State private var loadingReviewSuggestions = false
    @State private var reviewSuggestError: String?

    @State private var gapCandidates: [KeywordGapCandidate] = []

    /// Top-5 SERP competitor icons per tracked keyword. Computed off the latest
    /// SerpSnapshot row for each (keyword, country) so we don't fetch per cell.
    @State private var competitorIcons: [UUID: [URL]] = [:]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                KeywordsKPIStrip(app: app)
                Divider()
                addRow
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                Divider()
                keywordTable
                if !gapCandidates.isEmpty {
                    Divider()
                    gapsPanel
                }
                if app.ownershipStatus.permitsReviewCollection {
                    Divider()
                    reviewSuggestionsPanel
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
        .onChange(of: app.id) { _, _ in newKeywordCountry = app.country }
        .task(id: gapInputsKey) {
            // Recompute gaps only when underlying data shape changes - same
            // pattern the old GapAnalysisTab used.
            gapCandidates = KeywordGapAnalyzer.analyze(app: app)
            competitorIcons = Self.computeCompetitorIcons(
                forApp: app,
                in: context
            )
        }
    }

    /// One SwiftData fetch per tracked keyword, but each fetch is bounded to
    /// `fetchLimit = 1` against the indexed (keyword, country) pair, so the
    /// total cost stays well under a frame on typical keyword counts.
    private static func computeCompetitorIcons(
        forApp app: TrackedApp,
        in context: ModelContext
    ) -> [UUID: [URL]] {
        var result: [UUID: [URL]] = [:]
        let myAppStoreId = app.appStoreId
        for kw in app.trackedKeywords where kw.status != .deleted {
            let kwText = kw.keyword
            let country = kw.country
            var fd = FetchDescriptor<SerpSnapshot>(
                predicate: #Predicate { $0.keyword == kwText && $0.country == country }
            )
            fd.sortBy = [SortDescriptor(\.fetchedAt, order: .reverse)]
            fd.fetchLimit = 1
            guard let snap = try? context.fetch(fd).first else { continue }
            let icons = snap.results
                .sorted { $0.position < $1.position }
                .filter { $0.externalAppStoreId != myAppStoreId }
                .prefix(5)
                .compactMap { $0.iconUrl }
            if !icons.isEmpty {
                result[kw.id] = Array(icons)
            }
        }
        return result
    }


    /// Stable key for the gap analyzer - recompute only when the inputs
    /// actually change (mirrors the old GapAnalysisTab `.task(id:)` pattern).
    private var gapInputsKey: String {
        "\(app.id)|\(app.competitors.count)|\(app.trackedKeywords.count)|\(app.metadataSnapshots.count)"
    }

    private var gapsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Gaps your competitors target", systemImage: "rectangle.dashed")
                    .font(.headline)
                Text("Keywords \(gapCandidates.count) competitors mention that you don't")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(gapCandidates.prefix(20)) { candidate in
                        gapChip(candidate)
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func gapChip(_ candidate: KeywordGapCandidate) -> some View {
        let alreadyTracked = app.trackedKeywords.contains {
            $0.keyword == candidate.keyword && $0.country == app.country && $0.status != .deleted
        }
        return HStack(spacing: 6) {
            Text(candidate.keyword).lineLimit(1)
            Text(candidate.confidence.rawValue)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(gapConfidenceColor(candidate.confidence), in: Capsule())
            Text("\(candidate.competitorMentionCount)×")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            if alreadyTracked {
                Image(systemName: "checkmark").foregroundStyle(.green)
            } else {
                Button {
                    addGapCandidate(candidate)
                } label: {
                    Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
            }
        }
        .help("Mentioned by: \(candidate.mentionedBy.joined(separator: ", "))")
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.background.tertiary, in: Capsule())
    }

    private func gapConfidenceColor(_ c: KeywordGapCandidate.Confidence) -> Color {
        switch c {
        case .high: return .green
        case .medium: return .blue
        case .low: return .gray
        }
    }

    private func addGapCandidate(_ candidate: KeywordGapCandidate) {
        if app.trackedKeywords.contains(where: { $0.keyword == candidate.keyword && $0.country == app.country && $0.status != .deleted }) {
            return
        }
        let kw = TrackedKeyword(
            keyword: candidate.keyword,
            country: app.country,
            status: .active,
            addedManually: false,
            notes: "From competitor gap analysis (\(candidate.competitorMentionCount) competitors)",
            app: app
        )
        context.insert(kw)
        try? context.save()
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
        let alreadyTracked = app.trackedKeywords.contains { $0.keyword == sugg.keyword && $0.country == app.country && $0.status != .deleted }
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
        guard app.ownershipStatus.permitsReviewCollection else {
            reviewSuggestError = ReviewAccessError.ownershipNotConfirmed.localizedDescription
            return
        }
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
                                       description: Text("Add a keyword above to start observing its position in Apple Search responses for this app."))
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
                    TableColumn("Observed position") { kw in
                        Text(latestRankText(for: kw))
                            .font(.system(.body, design: .monospaced))
                            .contentTransition(.numericText())
                            .help(latestPositionHelp(for: kw))
                    }
                    .width(70)
                    TableColumn("7d Δ") { kw in
                        deltaPill(for: kw)
                            .help("Latest observed position vs. an observation from 5–10 days ago. Shows “–” when either reading is missing rather than comparing against older data.")
                    }
                    .width(60)
                    TableColumn("Signals") { kw in
                        popularityCell(for: kw)
                    }
                    .width(190)
                    TableColumn("In SERP") { kw in
                        competitorStack(for: kw)
                    }
                    .width(120)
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
            .help("Check observed position now")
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
            .disabled(SyncCoordinator.shared.progress.isRunning || checkingKeywordId == kw.id)
            .help("Delete keyword")
            .buttonStyle(.borderless)
        }
    }

    private func latestRankText(for kw: TrackedKeyword) -> String {
        let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
        guard let latest = sorted.first else { return "-" }
        if let pos = latest.position { return "#\(pos)" }
        return "-"
    }

    private func latestPositionHelp(for kw: TrackedKeyword) -> String {
        guard let latest = kw.rankings.sorted(by: { $0.checkedAt > $1.checkedAt }).first else {
            return "No Apple Search response has been observed for this keyword yet."
        }
        return "Observed in an Apple Search response for \(kw.country.uppercased()) on \(latest.checkedAt.formatted(date: .abbreviated, time: .shortened)). Lower positions appear earlier in that response."
    }

    private func lastCheckedText(for kw: TrackedKeyword) -> String {
        let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
        guard let latest = sorted.first else { return "Never" }
        return latest.checkedAt.formatted(.relative(presentation: .named))
    }

    @ViewBuilder
    private func popularityCell(for kw: TrackedKeyword) -> some View {
        let providers: [PopularityProvider] = [.appleAdsPopularity, .serpCompetitionSignal]
        let samples: [(PopularityProvider, KeywordPopularity)] = providers.compactMap { provider in
            guard let s = kw.popularitySamples
                .filter({ $0.provider == provider })
                .max(by: { $0.fetchedAt < $1.fetchedAt })
            else { return nil }
            return (provider, s)
        }
        if samples.isEmpty {
            Text("-").foregroundStyle(.tertiary)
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
                .foregroundStyle(popularityColor(for: sample.popularityScore, provider: provider))
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(.background.tertiary, in: Capsule())
        .help(providerHelp(provider: provider, sample: sample))
    }

    private func providerHelp(provider: PopularityProvider, sample: KeywordPopularity) -> String {
        switch provider {
        case .serpCompetitionSignal:
            let refreshed = "refreshed \(sample.fetchedAt.formatted(.relative(presentation: .named)))"
            return "\(provider.displayName): \(sample.popularityScore)/100, \(refreshed). SERP-derived crowding signal - higher means more crowded, not more demand."
        case .appleAdsPopularity:
            let source = sample.sourcePeriod.map { "from Apple's \($0) report" }
                ?? "fetched \(sample.fetchedAt.formatted(.relative(presentation: .named)))"
            return "\(provider.displayName): \(sample.popularityScore)/100, \(source). Apple's relative search-popularity index for this storefront - higher means more searched. Not search volume."
        }
    }

    /// Opposite polarity per provider: high competition is a warning (red),
    /// high Apple popularity is an opportunity (green).
    private func popularityColor(for score: Int, provider: PopularityProvider) -> Color {
        switch provider {
        case .appleAdsPopularity:
            switch score {
            case 70...: return .green
            case 40..<70: return .blue
            case 20..<40: return .orange
            default: return .secondary
            }
        case .serpCompetitionSignal:
            switch score {
            case 70...: return .red
            case 40..<70: return .orange
            case 20..<40: return .blue
            default: return .green
            }
        }
    }

    @ViewBuilder
    private func competitorStack(for kw: TrackedKeyword) -> some View {
        let icons = competitorIcons[kw.id] ?? []
        if icons.isEmpty {
            Text("—").foregroundStyle(.tertiary)
        } else {
            HStack(spacing: -7) {
                ForEach(Array(icons.enumerated()), id: \.offset) { idx, url in
                    AsyncImage(url: url) { image in
                        image.resizable().interpolation(.medium)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                    }
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5)
                    )
                    .zIndex(Double(icons.count - idx))
                }
            }
            .help("Top competitors in SERP for \"\(kw.keyword)\"")
        }
    }

    @ViewBuilder
    private func deltaPill(for kw: TrackedKeyword) -> some View {
        // Single shared definition of the weekly delta (bounded 5-10 day
        // look-back band) so this pill, the KPI strip, and the CSV export
        // can never disagree - and none of them silently compare against
        // months-old observations.
        let readings = kw.rankings.map { (checkedAt: $0.checkedAt, position: $0.position) }
        if let delta = OverallTrendAnalyzer.keywordDelta(readings: readings) {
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
            Text("-").foregroundStyle(.tertiary)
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
