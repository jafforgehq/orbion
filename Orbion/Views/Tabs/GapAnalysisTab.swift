//
//  GapAnalysisTab.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct GapAnalysisTab: View {
    @Environment(\.modelContext) private var context
    let app: TrackedApp

    @State private var candidates: [KeywordGapCandidate] = []
    @State private var hasComputed = false

    var body: some View {
        Group {
            if !hasComputed {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if candidates.isEmpty {
                ContentUnavailableView(
                    "No keyword gaps yet",
                    systemImage: "magnifyingglass.circle",
                    description: Text("Gap analysis needs at least three competitors with metadata snapshots. Run a sync to populate competitor data, then come back.")
                )
            } else {
                List {
                    Section {
                        ForEach(candidates) { candidate in
                            GapRow(candidate: candidate, app: app)
                        }
                    } header: {
                        Text("\(candidates.count) gap\(candidates.count == 1 ? "" : "s") — keywords your competitors target that you don't")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .listStyle(.plain)
            }
        }
        // Recompute only when the inputs change, not on every body re-eval.
        .task(id: gapAnalysisInputsKey) {
            candidates = KeywordGapAnalyzer.analyze(app: app)
            hasComputed = true
        }
    }

    /// Stable key that changes only when the data the analyzer reads changes.
    private var gapAnalysisInputsKey: String {
        "\(app.id)|\(app.competitors.count)|\(app.trackedKeywords.count)|\(app.metadataSnapshots.count)"
    }
}

private struct GapRow: View {
    @Environment(\.modelContext) private var context
    let candidate: KeywordGapCandidate
    let app: TrackedApp

    @State private var added = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(candidate.keyword).font(.body.weight(.medium))
                    confidenceBadge
                }
                Text("\(candidate.competitorMentionCount) competitor\(candidate.competitorMentionCount == 1 ? "" : "s") use it: \(candidate.mentionedBy.joined(separator: ", "))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if added {
                Label("Tracking", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
            } else {
                Button("Track") { addAsKeyword() }
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }

    private var confidenceBadge: some View {
        Text(candidate.confidence.rawValue)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color, in: Capsule())
    }

    private var color: Color {
        switch candidate.confidence {
        case .high: .green
        case .medium: .blue
        case .low: .gray
        }
    }

    private func addAsKeyword() {
        if app.trackedKeywords.contains(where: { $0.keyword == candidate.keyword && $0.country == app.country && $0.status != .deleted }) {
            added = true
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
        added = true
    }
}
