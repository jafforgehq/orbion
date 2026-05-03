//
//  ResearchView.swift
//  Orbion
//

import SwiftUI
import SwiftData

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
    @State private var crossMarketResults: [KeywordResearchResult] = []
    @State private var errorMessage: String?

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
                ResearchResultView(result: result)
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
                                   description: Text("Enter a keyword. Single mode → verdict + top-10 SERP. Compare mode → run the same keyword across 10 markets and see where the verdict shifts."))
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
        do {
            let (results, _) = try await iTunesSearchClient.shared.search(term: trimmed, country: country)
            let analysis = KeywordResearchAnalyzer.analyze(keyword: trimmed, country: country, results: results)
            result = analysis
            persistSnapshot(analysis)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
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
        // Sort by verdict severity asc (wide_open first).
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
        crossMarketResults = []
        if let decoded = try? JSONDecoder().decode(KeywordResearchResult.self, from: snap.resultJSON) {
            result = decoded
        }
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
                    Text("Easiest market: \(Countries.flag(for: easiest.country)) \(Countries.name(for: easiest.country)) (\(easiest.verdict.displayName.lowercased())) — Hardest: \(Countries.flag(for: hardest.country)) \(Countries.name(for: hardest.country)) (\(hardest.verdict.displayName.lowercased())).")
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
    let result: KeywordResearchResult

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            verdictHeader
            statsGrid
            topAppsTable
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
            stat("Difficulty", value: percent(result.scores.difficulty))
            stat("Competitor weakness", value: percent(result.scores.competitorWeakness))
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
            Text("Top \(result.top.count)").font(.headline)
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
        guard let v else { return "—" }
        if v >= 1_000_000 { return String(format: "%.1fM", v / 1_000_000) }
        if v >= 1_000 { return String(format: "%.1fk", v / 1_000) }
        return "\(Int(v.rounded()))"
    }
}
