//
//  KeywordDetailView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import Charts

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
        .alert("Couldn't check rank", isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })) {
            Button("OK", role: .cancel) { }
        } message: { Text(errorMessage ?? "") }
    }

    private var demandSourcesCard: some View {
        let providers: [PopularityProvider] = [.appleSearchAds, .orbionDemandIndex]
        let rows: [(provider: PopularityProvider, sample: KeywordPopularity?)] = providers.map { p in
            let sample = keyword.popularitySamples
                .filter { $0.providerRaw == p.rawValue }
                .max(by: { $0.fetchedAt < $1.fetchedAt })
            return (p, sample)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Demand sources").font(.headline)
                Text("Multi-source — each provider scored 0–100")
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
                        .foregroundStyle(scoreColor(for: s.popularityScore))
                    Text(s.fetchedAt.formatted(.relative(presentation: .named)))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("—").foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func providerDescription(_ provider: PopularityProvider) -> String {
        switch provider {
        case .appleSearchAds: return "Apple's official search popularity number. Most accurate. Refreshes weekly."
        case .orbionDemandIndex: return "Derived from SERP characteristics: result count, ratings, recency. Free, country-agnostic. Refreshes daily."
        }
    }

    private func scoreColor(for score: Int) -> Color {
        switch score {
        case 70...: return .green
        case 40..<70: return .blue
        case 20..<40: return .orange
        default: return .secondary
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
            Text("Rank trend")
                .font(.headline)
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
                                y: .value("Rank", pos)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(.tint)

                            PointMark(
                                x: .value("Date", ranking.checkedAt),
                                y: .value("Rank", pos)
                            )
                            .foregroundStyle(.tint)
                        }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartYAxisLabel("Rank (lower is better)")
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
                Text("No SERP recorded yet — sync this keyword to populate.")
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
