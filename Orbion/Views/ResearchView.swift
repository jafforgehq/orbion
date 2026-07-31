//
//  ResearchView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

enum ResearchMode: String, CaseIterable, Identifiable {
    case singleCountry = "Single market"
    case compareMarkets = "Compare markets"
    var id: String { rawValue }
}

struct ResearchView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \KeywordResearchSnapshot.createdAt, order: .reverse) private var history: [KeywordResearchSnapshot]
    @Query private var settingsArr: [UserSettings]

    @State private var keyword = ""
    @State private var country = "us"
    @State private var mode: ResearchMode = .singleCountry
    @State private var loading = false
    @State private var result: KeywordResearchResult?
    @State private var observedAt: Date?
    @State private var crossMarketResults: [KeywordResearchResult] = []
    @State private var errorMessage: String?
    @State private var insight: ResearchInsight?
    @State private var loadingInsight = false

    /// Markets sampled when in `.compareMarkets` mode. Mix of large iOS economies.
    static let comparisonMarkets = ["us", "gb", "de", "fr", "jp", "br", "ca", "au", "in", "kr"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchRow
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 8)
            Picker("Mode", selection: $mode) {
                ForEach(ResearchMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)

            Divider()

            content
        }
        .navigationTitle("Research")
        .alert("Couldn't analyze", isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })) {
            Button("OK", role: .cancel) { }
        } message: { Text(errorMessage ?? "") }
        .task(id: settingsArr.first?.primaryCountry) {
            if let primary = settingsArr.first?.primaryCountry { country = primary }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !crossMarketResults.isEmpty {
            ScrollView {
                CrossMarketResultView(keyword: keyword, results: crossMarketResults)
                    .padding(24)
            }
        } else if let result {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Search-response summary plus its inputs. These are
                    // observations, not a market-demand conclusion.
                    ResearchResultView(result: result, observedAt: observedAt, layout: .topOnly)
                    // The action card is the primary focus on this page -
                    // strong tint, high-contrast text, lives directly under
                    // the search-response summary so users see a hypothesis before they
                    // scroll into the SERP list.
                    InsightCard(
                        insight: insight,
                        loading: loadingInsight,
                        onTrack: { trackInsightVariant($0, country: result.country) }
                    )
                    .id(result.country + result.keyword)
                    // SERP top 25 below as supporting evidence.
                    ResearchResultView(result: result, observedAt: observedAt, layout: .serpOnly)
                }
                .padding(24)
            }
        } else if !history.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    Text("Recent searches")
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.top, 16)
                    ForEach(history) { snap in
                        HistoryRow(snapshot: snap, onLoad: { load(snap) })
                            .padding(.horizontal, 24)
                    }
                }
            }
        } else {
            ContentUnavailableView("Research keywords",
                                   systemImage: "magnifyingglass",
                                   description: Text("Enter a keyword. Orbion records an Apple Search response with its time and storefront, then summarizes the returned apps. It does not estimate demand, volume, or revenue."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var searchRow: some View {
        HStack {
            TextField("Search a keyword (e.g. \"meditation timer\")", text: $keyword)
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { await analyze() } }
            if mode == .singleCountry {
                Picker("", selection: $country) {
                    ForEach(Countries.supported) { c in
                        Text("\(c.flag) \(c.code.uppercased())").tag(c.code)
                    }
                }
                .frame(width: 120).labelsHidden()
            } else {
                Text("\(Self.comparisonMarkets.count) markets")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                    .frame(width: 120)
            }
            Button {
                Task { await analyze() }
            } label: {
                if loading { ProgressView().controlSize(.small) }
                else { Text("Analyze") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(keyword.trimmingCharacters(in: .whitespaces).isEmpty || loading)
        }
    }

    private func analyze() async {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }

        switch mode {
        case .singleCountry:
            crossMarketResults = []
            await analyzeSingle(keyword: trimmed)
        case .compareMarkets:
            result = nil
            await analyzeMultipleMarkets(keyword: trimmed)
        }
    }

    private func analyzeSingle(keyword trimmed: String) async {
        insight = nil
        do {
            let (results, _) = try await iTunesSearchClient.shared.search(term: trimmed, country: country)
            let analysis = KeywordResearchAnalyzer.analyze(keyword: trimmed, country: country, results: results)
            result = analysis
            observedAt = .now
            persistSnapshot(analysis)
            await loadInsight(for: analysis)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func loadInsight(for analysis: KeywordResearchResult) async {
        loadingInsight = true
        defer { loadingInsight = false }
        do {
            insight = try await ResearchInsighter.generate(for: analysis)
        } catch {
            // Silent failure - the deterministic Research output is still useful on its own.
            insight = nil
        }
    }

    /// Returns true on success so the InsightCard only marks the variant as
    /// "Tracking" when the keyword actually got persisted.
    private func trackInsightVariant(_ variant: ResearchInsight.Variant, country: String) -> Bool {
        let appsDescriptor = FetchDescriptor<TrackedApp>(sortBy: [SortDescriptor(\.createdAt)])
        guard let app = (try? context.fetch(appsDescriptor))?.first else {
            errorMessage = "Add an app first - research variants get added as tracked keywords on your tracked app."
            return false
        }
        if app.trackedKeywords.contains(where: { $0.keyword == variant.keyword && $0.country == country && $0.status != .deleted }) {
            return true
        }
        let kw = TrackedKeyword(
            keyword: variant.keyword,
            country: country,
            status: .active,
            addedManually: false,
            notes: "From research insights: \(variant.rationale)",
            app: app
        )
        context.insert(kw)
        try? context.save()
        return true
    }

    private func analyzeMultipleMarkets(keyword trimmed: String) async {
        var collected: [KeywordResearchResult] = []
        await withTaskGroup(of: KeywordResearchResult?.self) { group in
            for market in Self.comparisonMarkets {
                group.addTask {
                    do {
                        let (results, _) = try await iTunesSearchClient.shared.search(term: trimmed, country: market)
                        return KeywordResearchAnalyzer.analyze(keyword: trimmed, country: market, results: results)
                    } catch {
                        return nil
                    }
                }
            }
            for await item in group {
                if let item { collected.append(item) }
            }
        }
        // Sort by the calculated response-density category; it is not a
        // ranking of market opportunity.
        let order: [ResearchVerdict: Int] = [.wideOpen: 0, .workable: 1, .saturated: 2, .brutal: 3]
        crossMarketResults = collected.sorted { (order[$0.verdict] ?? 4) < (order[$1.verdict] ?? 4) }
        if let easiest = crossMarketResults.first {
            persistSnapshot(easiest)
        }
    }

    private func persistSnapshot(_ analysis: KeywordResearchResult) {
        let data = (try? JSONEncoder().encode(analysis)) ?? Data()
        let snap = KeywordResearchSnapshot(
            keyword: analysis.keyword,
            country: analysis.country,
            verdictRaw: analysis.verdict.rawValue,
            verdictReason: analysis.verdictReason,
            resultJSON: data
        )
        context.insert(snap)
        try? context.save()
    }

    private func load(_ snap: KeywordResearchSnapshot) {
        keyword = snap.keyword
        country = snap.country
        observedAt = snap.createdAt
        crossMarketResults = []
        insight = nil
        if let decoded = try? JSONDecoder().decode(KeywordResearchResult.self, from: snap.resultJSON) {
            result = decoded
            Task { await loadInsight(for: decoded) }
        }
    }
}

private struct InsightCard: View {
    let insight: ResearchInsight?
    let loading: Bool
    let onTrack: (ResearchInsight.Variant) -> Bool

    @State private var trackedKeywords: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if let insight {
                positioningBlock(insight.positioningAngle)
                if !insight.variants.isEmpty {
                    variantsBlock(insight.variants)
                }
            } else if loading {
                Text("Asking Foundation Models for variants and positioning angles…")
                    .font(.body)
                    .foregroundStyle(.primary.opacity(0.7))
            } else {
                Text("AI insights aren't available right now (requires macOS 26 + Apple Intelligence). The observed Search response below is still available.")
                    .font(.callout)
                    .foregroundStyle(.primary.opacity(0.7))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(.tint.opacity(0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.tint.opacity(0.5), lineWidth: 1)
        )
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(.tint)
            Text("What I'd try instead")
                .font(.title3.weight(.semibold))
            Spacer()
            if loading {
                ProgressView().controlSize(.small)
            }
        }
    }

    private func positioningBlock(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Positioning angle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tint)
                .textCase(.uppercase)
            Text(text)
                .font(.body)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func variantsBlock(_ variants: [ResearchInsight.Variant]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
                Text("Long-tail variants to investigate")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tint)
                .textCase(.uppercase)
            VStack(spacing: 8) {
                ForEach(variants, id: \.self) { variant in
                    variantRow(variant)
                }
            }
        }
    }

    private func variantRow(_ variant: ResearchInsight.Variant) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(variant.keyword)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(variant.rationale)
                    .font(.callout)
                    .foregroundStyle(.primary.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if trackedKeywords.contains(variant.keyword) {
                Label("Tracking", systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
            } else {
                Button {
                    if onTrack(variant) {
                        trackedKeywords.insert(variant.keyword)
                    }
                } label: {
                    Label("Track", systemImage: "plus")
                        .font(.callout.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct CrossMarketResultView: View {
    let keyword: String
    let results: [KeywordResearchResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\"\(keyword)\" across \(results.count) markets")
                    .font(.title2.weight(.semibold))
                if let easiest = results.first, let hardest = results.last, easiest.verdict != hardest.verdict {
                    Text("Search-response comparison: \(Countries.flag(for: easiest.country)) \(Countries.name(for: easiest.country)) is \(easiest.verdict.displayName.lowercased()); \(Countries.flag(for: hardest.country)) \(Countries.name(for: hardest.country)) is \(hardest.verdict.displayName.lowercased()). These are calculated response summaries, not market rankings.")
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 6) {
                ForEach(results, id: \.country) { res in
                    marketRow(res)
                }
            }
        }
    }

    private func marketRow(_ res: KeywordResearchResult) -> some View {
        HStack(spacing: 12) {
            Text("\(Countries.flag(for: res.country))")
                .font(.title2)
            VStack(alignment: .leading) {
                Text(Countries.name(for: res.country)).font(.body.weight(.medium))
                Text(res.verdictReason).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(res.verdict.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(verdictColor(res.verdict), in: Capsule())
                Text("\(res.resultCount) results")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func verdictColor(_ v: ResearchVerdict) -> Color {
        switch v {
        case .wideOpen: .green
        case .workable: .blue
        case .saturated: .orange
        case .brutal: .red
        }
    }
}

private struct HistoryRow: View {
    let snapshot: KeywordResearchSnapshot
    let onLoad: () -> Void

    var body: some View {
        Button(action: onLoad) {
            HStack {
                VStack(alignment: .leading) {
                    Text(snapshot.keyword)
                    Text("\(Countries.flag(for: snapshot.country)) \(snapshot.country.uppercased()) • \(snapshot.verdictRaw.capitalized)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(snapshot.createdAt.formatted(.relative(presentation: .named)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(8)
            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

struct ResearchResultView: View {
    enum Layout { case full, topOnly, serpOnly }

    let result: KeywordResearchResult
    var observedAt: Date?
    var layout: Layout = .full

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch layout {
            case .full:
                verdictHeader
                statsGrid
                topAppsTable
            case .topOnly:
                verdictHeader
                statsGrid
            case .serpOnly:
                topAppsTable
            }
        }
    }

    private var verdictHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                    Text(result.verdict.displayName)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(verdictColor, in: Capsule())
                Text("\"\(result.keyword)\"")
                    .font(.title3)
                Spacer()
                Text("\(result.resultCount) results")
                    .foregroundStyle(.secondary)
            }
            Text(result.verdictReason)
                .foregroundStyle(.secondary)
            Text("Calculated from one Apple Search response. Observed now for \(result.country.uppercased()); not demand, search volume, revenue, or profitability.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let observedAt {
                Text("Apple Search response observed \(observedAt.formatted(date: .abbreviated, time: .shortened)) in \(result.country.uppercased()).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var verdictColor: Color {
        switch result.verdict {
        case .wideOpen: .green
        case .workable: .blue
        case .saturated: .orange
        case .brutal: .red
        }
    }

    private var statsGrid: some View {
        HStack(spacing: 12) {
            stat("Response density", value: percent(result.scores.difficulty))
            stat("Result fragmentation", value: percent(result.scores.competitorWeakness))
            stat("Top-10 avg ratings", value: formatCount(result.stats.top10AvgRatingCount))
            stat("Title-match", value: percent(result.stats.top10TitleMatchRatio))
        }
    }

    private func stat(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var topAppsTable: some View {
        VStack(alignment: .leading) {
            Text("Top \(result.top.count) observed results").font(.headline)
            ForEach(result.top, id: \.rank) { row in
                HStack(spacing: 8) {
                    Text("#\(row.rank)").font(.system(.body, design: .monospaced)).frame(width: 36, alignment: .leading)
                    AppIcon(url: row.iconUrl.flatMap(URL.init(string:)), size: 28)
                    VStack(alignment: .leading) {
                        Text(row.name).lineLimit(1)
                        if let dev = row.developer {
                            Text(dev).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer()
                    if let rc = row.ratingCount {
                        Text("\(rc.formatted())").font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    if let r = row.averageRating {
                        Label(String(format: "%.1f", r), systemImage: "star.fill")
                            .font(.caption).foregroundStyle(.yellow)
                    }
                    if row.titleMatchesKeyword {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                .padding(8)
                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    private func formatCount(_ v: Double?) -> String {
        guard let v else { return "-" }
        if v >= 1_000_000 { return String(format: "%.1fM", v / 1_000_000) }
        if v >= 1_000 { return String(format: "%.1fk", v / 1_000) }
        return "\(Int(v.rounded()))"
    }
}
