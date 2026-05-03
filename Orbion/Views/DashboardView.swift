//
//  DashboardView.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct DashboardView: View {
    @Environment(\.modelContext) private var context
    let apps: [TrackedApp]

    @State private var coordinatorProgress = SyncCoordinator.shared.progress

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if apps.isEmpty {
                    emptyState
                } else {
                    statsRow
                    movementsCard
                    syncCard
                }
            }
            .padding(24)
        }
        .navigationTitle("Dashboard")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(greeting)
                .font(.title.weight(.semibold))
            Text("\(apps.count) app\(apps.count == 1 ? "" : "s") tracked, \(allKeywordsCount) keyword\(allKeywordsCount == 1 ? "" : "s")")
                .foregroundStyle(.secondary)
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Hello"
        }
    }

    private var allKeywordsCount: Int {
        apps.reduce(0) { $0 + $1.trackedKeywords.filter { $0.status == .active }.count }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No apps yet", systemImage: "scope")
        } description: {
            Text("Add an App Store app to start tracking rankings, mining reviews, and generating ASO plans.")
        } actions: {
            Button {
                NotificationCenter.default.post(name: .orbionShowAddApp, object: nil)
            } label: {
                Label("Add App", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(60)
    }

    private var statsRow: some View {
        HStack(spacing: 16) {
            StatCard(title: "Apps", value: "\(apps.count)", systemImage: "app.badge")
            StatCard(title: "Keywords", value: "\(allKeywordsCount)", systemImage: "key")
            StatCard(title: "Competitors", value: "\(allCompetitorsCount)", systemImage: "person.2")
            StatCard(title: "Reviews collected", value: "\(allReviewsCount.formatted())", systemImage: "text.bubble")
        }
    }

    private var allCompetitorsCount: Int {
        apps.reduce(0) { $0 + $1.competitors.filter { $0.status == .active }.count }
    }
    private var allReviewsCount: Int {
        apps.reduce(0) { $0 + $1.reviews.count }
    }

    private var movementsCard: some View {
        let movements = topMovements()
        return VStack(alignment: .leading, spacing: 8) {
            Text("Today's signal")
                .font(.headline)
            if movements.isEmpty {
                Text("No rank movement to report yet — sync once to populate trend data.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(movements, id: \.id) { row in
                    HStack {
                        Text(row.keyword)
                        Spacer()
                        Text(row.summary)
                            .foregroundStyle(row.delta < 0 ? .green : .red)
                            .font(.system(.body, design: .monospaced))
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))
    }

    private var syncCard: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("Sync")
                    .font(.headline)
                if let last = coordinatorProgress.lastCompletedAt {
                    Text("Last synced \(last.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not synced yet").foregroundStyle(.secondary)
                }
                if coordinatorProgress.isRunning, let step = coordinatorProgress.currentStep {
                    Text("\(step.rawValue)… \(coordinatorProgress.processedCount) / \(coordinatorProgress.totalCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
            } label: {
                Label("Sync Now", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: [.command])
            .disabled(coordinatorProgress.isRunning)
        }
        .padding(16)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))
    }

    private struct MovementRow: Identifiable {
        let id = UUID()
        let keyword: String
        let delta: Int
        let summary: String
    }

    private func topMovements() -> [MovementRow] {
        var rows: [MovementRow] = []
        for app in apps {
            for keyword in app.trackedKeywords where keyword.status == .active {
                let sorted = keyword.rankings.sorted { $0.checkedAt > $1.checkedAt }
                guard let latest = sorted.first, let prev = sorted.dropFirst().first else { continue }
                guard let lp = latest.position, let pp = prev.position else { continue }
                let delta = lp - pp
                if delta == 0 { continue }
                let summary = "\(prev.position ?? 0) → \(latest.position ?? 0) (\(delta > 0 ? "+" : "")\(delta))"
                rows.append(MovementRow(keyword: keyword.keyword, delta: delta, summary: summary))
            }
        }
        rows.sort { abs($0.delta) > abs($1.delta) }
        return Array(rows.prefix(6))
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.title, design: .rounded).weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))
    }
}
