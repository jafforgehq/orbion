//
//  OverviewTab.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct OverviewTab: View {
    @Environment(\.modelContext) private var context
    let app: TrackedApp

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                statsRow
                quickActions
                recentMovements
            }
            .padding(24)
        }
    }

    private var statsRow: some View {
        HStack(spacing: 12) {
            stat("Keywords", value: "\(app.trackedKeywords.filter { $0.status == .active }.count)")
            stat("Competitors", value: "\(app.competitors.filter { $0.status == .active }.count)")
            stat("Reviews", value: "\(app.reviews.count.formatted())")
            stat("Snapshots", value: "\(app.metadataSnapshots.count)")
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

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quick actions").font(.headline)
            HStack {
                Button {
                    Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
                } label: {
                    Label("Sync Now", systemImage: "arrow.clockwise")
                }
                Button {
                    NotificationCenter.default.post(name: .orbionGeneratePlan, object: nil)
                } label: {
                    Label("Generate Weekly Plan", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var recentMovements: some View {
        let movements = topMovements()
        return VStack(alignment: .leading, spacing: 8) {
            Text("Recent rank movements").font(.headline)
            if movements.isEmpty {
                Text("No movement data yet — sync once to see deltas.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(movements, id: \.id) { row in
                    HStack {
                        Text(row.keyword)
                        Spacer()
                        Text(row.summary)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(row.delta < 0 ? .green : .red)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private struct MovementRow: Identifiable {
        let id = UUID()
        let keyword: String
        let delta: Int
        let summary: String
    }

    private func topMovements() -> [MovementRow] {
        var rows: [MovementRow] = []
        for kw in app.trackedKeywords where kw.status == .active {
            let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
            guard let latest = sorted.first, let prev = sorted.dropFirst().first,
                  let lp = latest.position, let pp = prev.position else { continue }
            let delta = lp - pp
            if delta == 0 { continue }
            rows.append(MovementRow(
                keyword: kw.keyword,
                delta: delta,
                summary: "\(pp) → \(lp) (\(delta > 0 ? "+" : "")\(delta))"
            ))
        }
        rows.sort { abs($0.delta) > abs($1.delta) }
        return Array(rows.prefix(5))
    }
}
