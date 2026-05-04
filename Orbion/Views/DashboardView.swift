//
//  DashboardView.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct DashboardView: View {
    @Environment(\.modelContext) private var context
    let apps: [TrackedApp]

    /// Reading the @Observable SyncProgress directly here makes SwiftUI
    /// re-render the sync card whenever isRunning / processedCount /
    /// currentStep changes. (Previously this was wrapped in `@State` which
    /// broke observation — the card never updated mid-sync.)
    private var progress: SyncProgress { SyncCoordinator.shared.progress }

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
        VStack(spacing: 24) {
            Image(systemName: "scope")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
            VStack(spacing: 8) {
                Text("Welcome to Orbion")
                    .font(.title.weight(.semibold))
                Text("On-device App Store Optimization for indie developers.\nNo signups, no API keys, no cloud.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 12) {
                featureRow(
                    icon: "chart.line.uptrend.xyaxis",
                    title: "Track ranks across markets",
                    body: "Daily rank checks for every keyword you care about, automatic competitor discovery from the SERP."
                )
                featureRow(
                    icon: "text.bubble.fill",
                    title: "Mine reviews, draft replies",
                    body: "Theme clustering surfaces what users complain about. One-click AI-drafted replies in your tone."
                )
                featureRow(
                    icon: "sparkles",
                    title: "AI writes your subtitle",
                    body: "On-device Foundation Models drafts title / subtitle / description candidates that hit your target keywords."
                )
            }
            .padding(20)
            .frame(maxWidth: 480)
            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))

            Button {
                NotificationCenter.default.post(name: .orbionShowAddApp, object: nil)
            } label: {
                Label("Add your first app", systemImage: "plus")
                    .font(.body.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut("n", modifiers: [.command, .shift])

            Text("Paste an App Store URL or numeric ID — Orbion takes it from there.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(40)
        .frame(maxWidth: .infinity)
    }

    private func featureRow(icon: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(body).font(.caption).foregroundStyle(.secondary)
            }
        }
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

    @State private var signalNarrative: String?
    @State private var loadingNarrative = false
    @State private var narrativeAttempted = false

    private var movementsCard: some View {
        let movements = topMovements()
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Today's signal").font(.headline)
                if loadingNarrative {
                    ProgressView().controlSize(.small)
                }
            }

            if let narrative = signalNarrative, !narrative.isEmpty {
                // FM-written news brief — concrete, references actual keywords/ranks.
                Text(narrative)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if movements.isEmpty {
                Text("No rank movement to report yet — sync once to populate trend data.")
                    .foregroundStyle(.secondary)
            } else {
                // Deterministic fallback list when FM is unavailable or still loading.
                ForEach(movements, id: \.id) { row in
                    HStack {
                        Text(row.keyword)
                        Spacer()
                        Text(row.summary)
                            .foregroundStyle(row.delta < 0 ? AnyShapeStyle(.green) : AnyShapeStyle(.red))
                            .font(.system(.body, design: .monospaced))
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))
        .task(id: progress.lastCompletedAt) {
            // Re-narrate after each completed sync. Skip if we already tried
            // for this sync timestamp.
            if !narrativeAttempted {
                narrativeAttempted = true
                loadingNarrative = true
                defer { loadingNarrative = false }
                signalNarrative = await SignalNarrator.narrative(forApps: apps)
            }
        }
    }

    private var syncCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Sync").font(.headline)
                        if progress.isRunning {
                            ProgressView().controlSize(.small)
                        }
                    }
                    if progress.isRunning, let step = progress.currentStep {
                        Text("\(step.rawValue)…")
                            .foregroundStyle(.secondary)
                    } else if let last = progress.lastCompletedAt {
                        Text("Last synced \(last.formatted(.relative(presentation: .named)))")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Not synced yet").foregroundStyle(.secondary)
                    }
                    if let err = progress.lastError {
                        Text(err).font(.caption).foregroundStyle(.red).lineLimit(2)
                    }
                }
                Spacer()
                Button {
                    Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
                } label: {
                    Label("Sync Now", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(progress.isRunning)
            }

            if progress.isRunning {
                progressBar
            }
        }
        .padding(16)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var progressBar: some View {
        let total = progress.totalCount
        let done = progress.processedCount
        VStack(alignment: .leading, spacing: 4) {
            if total > 0 {
                ProgressView(value: Double(done), total: Double(total))
                    .progressViewStyle(.linear)
                HStack {
                    Text("\(done) of \(total)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(Double(done) / Double(total) * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                Text("Preparing…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
