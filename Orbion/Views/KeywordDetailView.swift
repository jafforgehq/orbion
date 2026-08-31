//
//  KeywordDetailView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import Charts
import OrbionKit

enum TrendWindow: Int, CaseIterable, Identifiable {
    case days30 = 30
    case days90 = 90
    case days180 = 180
    var id: Int { rawValue }
    var label: String { "\(rawValue)d" }
}

struct KeywordDetailView: View {
    @Environment(\.modelContext) private var context
    let keyword: TrackedKeyword
    @State private var window: TrendWindow = .days30
    @State private var checking = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                demandSourcesCard
                trendChart
                latestSerp
            }
            .padding(24)
        }
        .navigationTitle(keyword.keyword)
        .toolbar {
            Picker("Range", selection: $window) {
                ForEach(TrendWindow.allCases) { w in
                    Text(w.label).tag(w)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 180)

            Button {
                Task { await checkNow() }
            } label: {
                if checking { ProgressView().controlSize(.small) }
                else { Label("Check Now", systemImage: "arrow.clockwise") }
            }
            .disabled(checking)
        }
        .alert("Couldn't check observed position", isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })) {
            Button("OK", role: .cancel) { }
        } message: { Text(errorMessage ?? "") }
    }

    private var demandSourcesCard: some View {
        let providers: [PopularityProvider] = [.appleAdsPopularity, .serpCompetitionSignal]
        let rows: [(provider: PopularityProvider, sample: KeywordPopularity?)] = providers.compactMap { p in
            let sample = keyword.popularitySamples
                .filter { $0.provider == p }
                .max(by: { $0.fetchedAt < $1.fetchedAt })
            // The Apple Ads row is hidden entirely when the integration isn't
            // connected - a permanent "-" row would read as a defect to users
            // who can't create an Apple Ads account at all. When connected but
            // uncovered, the row stays visible and says so (below).
            if p == .appleAdsPopularity && sample == nil && !AppleAdsCredentials.isConfigured {
                return nil
            }
            return (p, sample)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Keyword signals").font(.headline)
                Text("Each scored 0-100 by its own source")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    demandSourceRow(provider: row.provider, sample: row.sample)
                }
            }
        }
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func demandSourceRow(provider: PopularityProvider, sample: KeywordPopularity?) -> some View {
        HStack(spacing: 12) {
            Text(provider.shortBadge)
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(provider.displayName).font(.callout)
                Text(providerDescription(provider))
                    .font(.caption2).foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
            Spacer()
            if let s = sample {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(s.popularityScore)")
                        .font(.title3.monospacedDigit())
                        .foregroundStyle(scoreColor(for: s.popularityScore, provider: provider))
                    Text(sampleAgeText(s))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else if provider == .appleAdsPopularity {
                Text("Below Apple's coverage")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .help("Apple's search-term report only includes terms with meaningful search traffic (roughly the top 500 per country and genre). This keyword has no row - that means it's below Apple's reporting threshold, not that its popularity is zero.")
            } else {
                Text("-").foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func providerDescription(_ provider: PopularityProvider) -> String {
        switch provider {
        case .serpCompetitionSignal:
            return "Calculated from this keyword's observed Apple Search results: result depth, rating counts, and title-match concentration. Higher = more crowded. It is not search volume, market demand, or revenue."
        case .appleAdsPopularity:
            return "Apple's own relative search-popularity index for this storefront, read from the Apple Ads search-term report with your credentials. Higher = more searched. Relative popularity, not search volume."
        }
    }

    /// Monthly-report samples are labeled by the period the data describes;
    /// only live-computed signals get a "fetched" relative date.
    private func sampleAgeText(_ sample: KeywordPopularity) -> String {
        if let period = sample.sourcePeriod {
            return "Apple's \(period) report"
        }
        return sample.fetchedAt.formatted(.relative(presentation: .named))
    }

    /// The two signals have opposite polarity: high competition is a warning,
    /// high popularity is an opportunity. Sharing one green-is-high ramp would
    /// present a crowded market and a popular keyword as the same good news.
    private func scoreColor(for score: Int, provider: PopularityProvider) -> Color {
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

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(keyword.keyword).font(.title2.weight(.semibold))
            HStack(spacing: 8) {
                Text("\(Countries.flag(for: keyword.country)) \(keyword.country.uppercased())")
                Text("• Status: \(keyword.status.rawValue.capitalized)")
                if let app = keyword.app {
                    Text("• App: \(app.name)")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var trendChart: some View {
        let cutoff = Date().addingTimeInterval(-Double(window.rawValue) * 86_400)
        let points = keyword.rankings
            .filter { $0.checkedAt >= cutoff }
            .sorted { $0.checkedAt < $1.checkedAt }

        return VStack(alignment: .leading, spacing: 8) {
            Text("Observed position trend")
                .font(.headline)
            if let latest = points.last {
                Text("Apple Search response last observed \(latest.checkedAt.formatted(date: .abbreviated, time: .shortened)) in \(keyword.country.uppercased()).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if points.isEmpty {
                ContentUnavailableView("No data in range",
                                       systemImage: "chart.xyaxis.line",
                                       description: Text("Trigger a sync to populate this chart."))
                    .frame(height: 240)
            } else {
                Chart {
                    ForEach(points, id: \.id) { ranking in
                        if let pos = ranking.position {
                            LineMark(
                                x: .value("Date", ranking.checkedAt),
                                y: .value("Observed position", pos)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(.tint)

                            PointMark(
                                x: .value("Date", ranking.checkedAt),
                                y: .value("Observed position", pos)
                            )
                            .foregroundStyle(.tint)
                        }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartYAxisLabel("Observed position (lower is earlier in the response)")
                .frame(height: 240)
            }
        }
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))
    }

    private var latestSerp: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Latest SERP").font(.headline)
            if let snapshot = latestSnapshot {
                ForEach(snapshot.results.sorted(by: { $0.position < $1.position }).prefix(10)) { item in
                    HStack(spacing: 8) {
                        Text("#\(item.position)")
                            .font(.system(.body, design: .monospaced))
                            .frame(width: 36, alignment: .leading)
                        AppIcon(url: item.iconUrl, size: 24)
                        VStack(alignment: .leading) {
                            Text(item.name ?? item.externalAppStoreId).lineLimit(1)
                            if let dev = item.developerName {
                                Text(dev).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        if let rc = item.ratingCount {
                            Text("\(rc.formatted())").font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                    .padding(8)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
                }
                Text("Snapshot from \(snapshot.fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No SERP recorded yet - sync this keyword to populate.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var latestSnapshot: SerpSnapshot? {
        let kwString = keyword.keyword
        let countryString = keyword.country
        var fetch = FetchDescriptor<SerpSnapshot>(
            predicate: #Predicate { $0.keyword == kwString && $0.country == countryString }
        )
        fetch.sortBy = [SortDescriptor(\.fetchedAt, order: .reverse)]
        fetch.fetchLimit = 1
        return try? context.fetch(fetch).first
    }

    private func checkNow() async {
        checking = true
        defer { checking = false }
        do {
            _ = try await SyncCoordinator.shared.checkRank(for: keyword, in: context)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
