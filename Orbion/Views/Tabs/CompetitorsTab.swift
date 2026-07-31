//
//  CompetitorsTab.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

struct CompetitorsTab: View {
    let app: TrackedApp

    var body: some View {
        let competitors = app.competitors
            .filter { $0.status != .ignored }
            .sorted { (NSDecimalNumber(decimal: $0.competitorScore).doubleValue) > (NSDecimalNumber(decimal: $1.competitorScore).doubleValue) }

        NavigationStack {
            content(competitors: competitors)
                .navigationDestination(for: UUID.self) { id in
                    if let comp = app.competitors.first(where: { $0.id == id }) {
                        CompetitorDetailView(competitor: comp)
                    } else {
                        ContentUnavailableView("Competitor not found", systemImage: "questionmark.circle")
                    }
                }
        }
    }

    @ViewBuilder
    private func content(competitors: [Competitor]) -> some View {
        if competitors.isEmpty {
            ContentUnavailableView(
                "No competitors yet",
                systemImage: "person.2",
                description: Text("Competitors are auto-discovered from your SERPs after the first sync. Add a few keywords and run Sync Now.")
            )
        } else {
            Table(competitors) {
                TableColumn("App") { comp in
                    NavigationLink(value: comp.id) {
                        HStack(spacing: 8) {
                            AppIcon(url: comp.iconUrl, size: 24)
                            VStack(alignment: .leading) {
                                Text(comp.name ?? comp.externalAppStoreId)
                                if let dev = comp.developerName {
                                    Text(dev).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                TableColumn("Score") { comp in
                    Text(String(format: "%.1f", NSDecimalNumber(decimal: comp.competitorScore).doubleValue))
                        .font(.system(.body, design: .monospaced))
                }
                .width(70)
                TableColumn("Shared") { comp in
                    Text("\(comp.overlaps.count)")
                }
                .width(70)
                TableColumn("Top 10") { comp in
                    Text("\(comp.overlaps.filter { $0.latestPosition <= 10 }.count)")
                }
                .width(70)
                TableColumn("Top 50") { comp in
                    Text("\(comp.overlaps.filter { $0.latestPosition <= 50 }.count)")
                }
                .width(70)
                TableColumn("Last seen") { comp in
                    if let last = comp.overlaps.map(\.lastSeenAt).max() {
                        Text(last.formatted(.relative(presentation: .named)))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("-").foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }
}
