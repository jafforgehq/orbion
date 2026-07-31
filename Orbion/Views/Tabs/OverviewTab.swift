//
//  OverviewTab.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

struct OverviewTab: View {
    @Environment(\.modelContext) private var context
    let app: TrackedApp

    @State private var asoScore: ASOScoreResult?
    @State private var asoRationale: ASORationale?
    @State private var loadingASORationale = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let asoScore {
                    asoScoreCard(score: asoScore)
                }
                statsRow
                quickActions
                recentMovements
            }
            .padding(24)
        }
        .task(id: app.id) {
            // Compute deterministic score immediately on appearance.
            asoScore = ASOScorer.score(for: app)
            // Then optional FM rationale (the only "what to fix next" generator
            // - FirstAppHinter was removed because it overlapped without adding
            // structure).
            loadingASORationale = true
            asoRationale = await ASORationaler.rationale(for: app, score: asoScore!)
            loadingASORationale = false
        }
    }

    @ViewBuilder
    private func asoScoreCard(score: ASOScoreResult) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(.tint.opacity(0.2), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: CGFloat(score.overall) / 100.0)
                        .stroke(asoScoreColor(score.overall), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(score.overall)")
                            .font(.title.weight(.semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("of 100").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 90, height: 90)

                VStack(alignment: .leading, spacing: 4) {
                    Text("ASO Score").font(.headline)
                    if let rationale = asoRationale {
                        Text(rationale.summary)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if loadingASORationale {
                        Text("Reading your data for a personalized summary…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else if let lowest = score.lowestSection {
                        Text("Lowest section: \(lowest.title) (\(lowest.earned)/\(lowest.max)). \(lowest.detail)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
            }

            VStack(spacing: 6) {
                ForEach(score.sections) { section in
                    asoSectionRow(section)
                }
            }

            if let rationale = asoRationale, !rationale.nextSteps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What to fix next")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)
                        .textCase(.uppercase)
                        .padding(.top, 4)
                    ForEach(Array(rationale.nextSteps.enumerated()), id: \.offset) { idx, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(idx + 1).")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.tint)
                            Text(step)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func asoSectionRow(_ section: ASOScoreSection) -> some View {
        HStack(spacing: 10) {
            Text(section.title).font(.callout).frame(width: 200, alignment: .leading)
            ProgressView(value: section.ratio)
                .tint(asoScoreColor(Int(section.ratio * 100)))
            Text("\(section.earned)/\(section.max)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .trailing)
        }
        .help(section.detail)
    }

    private func asoScoreColor(_ score: Int) -> Color {
        switch score {
        case 80...: return .green
        case 60..<80: return .blue
        case 40..<60: return .orange
        default: return .red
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
            Text(value)
                .font(.title3.weight(.semibold))
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private var quickActions: some View {
        let progress = SyncCoordinator.shared.progress
        let eligibility = app.weeklyPlanEligibility
        return VStack(alignment: .leading, spacing: 8) {
            Text("Quick actions").font(.headline)
            HStack {
                Button {
                    Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
                } label: {
                    if progress.isRunning {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(progress.currentStep?.rawValue ?? "Syncing…")
                        }
                    } else {
                        Label("Sync Now", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(progress.isRunning)

                Button {
                    NotificationCenter.default.post(name: .orbionGeneratePlan, object: nil)
                } label: {
                    Label("Generate Weekly Plan", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!eligibility.canGenerate)
                .help(eligibility.canGenerate ? "Generate a weekly ASO plan from the latest data" : eligibility.reason)
            }
            // Inline reason when the button is disabled, so the constraint is
            // visible without the user having to hover for the tooltip.
            if !eligibility.canGenerate {
                Text(eligibility.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var recentMovements: some View {
        let movements = topMovements()
        return VStack(alignment: .leading, spacing: 8) {
            Text("Recent observed-position movements").font(.headline)
            if movements.isEmpty {
                Text("No movement data yet - sync once to see deltas.")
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
