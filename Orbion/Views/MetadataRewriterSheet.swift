//
//  MetadataRewriterSheet.swift
//  Orbion
//
//  Sheet that asks Foundation Models for 3-5 candidate strings for a given
//  metadata field (title, subtitle, keywords, or description). Candidates can
//  be copied to clipboard or pre-filled into a new ASOExperiment.
//

import SwiftUI
import SwiftData
import OrbionKit

struct MetadataRewriterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let app: TrackedApp
    var initialField: MetadataRewriter.Field = .subtitle

    @State private var field: MetadataRewriter.Field = .subtitle
    @State private var selectedKeywords: Set<String> = []
    @State private var candidates: [RewriteCandidate] = []
    @State private var isGenerating = false
    @State private var errorMessage: String?

    private var activeKeywords: [String] {
        app.trackedKeywords
            .filter { $0.status == .active }
            .map { $0.keyword }
            .sorted()
    }

    private var currentText: String? {
        let snap = app.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }.first
        switch field {
        case .title: return snap?.name
        case .subtitle: return snap?.subtitle
        case .keywords: return nil
        case .description: return snap?.appDescription
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Rewrite metadata", systemImage: "sparkles")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("Close") { dismiss() }
            }

            Text("Foundation Models drafts \(field.displayName.lowercased()) candidates that hit your target keywords inside Apple's character limit. On-device, private. Edit before pasting into App Store Connect.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Picker("Field", selection: $field) {
                ForEach(MetadataRewriter.Field.allCases) { f in
                    Text(f.displayName).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: field) { _, _ in candidates = [] }

            if let current = currentText, !current.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Current \(field.displayName.lowercased())").font(.caption).foregroundStyle(.secondary)
                    Text(current)
                        .lineLimit(3)
                        .font(.callout)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Target keywords (pick 1-5)").font(.caption).foregroundStyle(.secondary)
                if activeKeywords.isEmpty {
                    Text("No active keywords yet. Activate or add keywords on the Keywords tab first.")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(activeKeywords, id: \.self) { kw in
                                KeywordChip(label: kw, selected: selectedKeywords.contains(kw)) {
                                    toggle(kw)
                                }
                            }
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button {
                    Task { await generate() }
                } label: {
                    if isGenerating {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Generate candidates", systemImage: "sparkles")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedKeywords.isEmpty || isGenerating)
            }

            Divider()

            if candidates.isEmpty {
                ContentUnavailableView(
                    "No candidates yet",
                    systemImage: "text.bubble",
                    description: Text(activeKeywords.isEmpty
                        ? "Add or activate keywords first."
                        : "Pick 1-5 target keywords above and tap Generate.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(candidates) { candidate in
                            CandidateRow(
                                candidate: candidate,
                                field: field,
                                app: app,
                                targetKeywords: Array(selectedKeywords)
                            )
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 540)
        .alert("Couldn't generate", isPresented: Binding(
            get: { errorMessage != nil },
            set: { _ in errorMessage = nil }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear { field = initialField }
    }

    private func toggle(_ kw: String) {
        if selectedKeywords.contains(kw) {
            selectedKeywords.remove(kw)
        } else if selectedKeywords.count < 5 {
            selectedKeywords.insert(kw)
        }
    }

    private func generate() async {
        isGenerating = true
        defer { isGenerating = false }
        do {
            candidates = try await MetadataRewriter.rewrite(
                field: field,
                targetKeywords: Array(selectedKeywords),
                currentText: currentText,
                app: app
            )
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

private struct KeywordChip: View {
    let label: String
    let selected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Text(label)
                .font(.callout)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(selected ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12), in: Capsule())
                .overlay(Capsule().stroke(selected ? Color.accentColor : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private struct CandidateRow: View {
    @Environment(\.modelContext) private var context
    let candidate: RewriteCandidate
    let field: MetadataRewriter.Field
    let app: TrackedApp
    /// Target keywords the user picked when generating these candidates. We
    /// persist them with the PendingMetadataChange so OutcomeScorer can read
    /// them without re-querying the UI later.
    let targetKeywords: [String]

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(candidate.text)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(candidate.charCount)/\(candidate.charLimit)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(candidate.fitsLimit ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.red))
            }

            if !candidate.keywordsCovered.isEmpty {
                HStack(spacing: 4) {
                    ForEach(candidate.keywordsCovered, id: \.self) { kw in
                        Text(kw)
                            .font(.caption2)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.green.opacity(0.18), in: Capsule())
                    }
                }
            }
            Text(candidate.rationale)
                .font(.caption)
                .foregroundStyle(.secondary)

            if let badge = trackingBadge {
                trackingBadgeView(badge)
            }

            HStack {
                Spacer()
                Button {
                    copyAndTrack()
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
    }

    /// Existing tracked rewrites for this app + field whose candidate text is a
    /// near-match for this candidate. Used to surface "you already shipped this
    /// - here's what happened" instead of letting the user copy it again blind.
    private var trackingBadge: TrackingBadgeInfo? {
        let normalized = candidate.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let priorChange = app.pendingChanges
            .filter { $0.fieldRaw == field.rawValue }
            .first { existing in
                let existingNorm = existing.candidateText.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                return existingNorm == normalized
            }
        guard let change = priorChange else { return nil }
        if let outcome = decodeOutcome(change.outcomeJSON), let adoptedAt = change.adoptedAt {
            return .adopted(adoptedAt: adoptedAt, outcome: outcome)
        }
        if let adoptedAt = change.adoptedAt {
            return .adoptedNoOutcomeYet(adoptedAt: adoptedAt)
        }
        return .copiedNotAdopted(copiedAt: change.copiedAt, manualField: !change.fieldIsAutoDetectable, change: change)
    }

    @ViewBuilder
    private func trackingBadgeView(_ info: TrackingBadgeInfo) -> some View {
        switch info {
        case .copiedNotAdopted(let copiedAt, let manualField, let change):
            HStack(spacing: 8) {
                Image(systemName: "clock.badge.questionmark")
                    .foregroundStyle(.orange)
                Text("Copied \(copiedAt.formatted(.relative(presentation: .named))) - waiting for it to ship")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if manualField {
                    Button("Mark as shipped") {
                        AdoptionDetector.markAsShipped(change, in: context)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
            }
        case .adoptedNoOutcomeYet(let adoptedAt):
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal")
                    .foregroundStyle(.tint)
                Text("Adopted \(adoptedAt.formatted(.relative(presentation: .named))) - outcome scoring kicks in at day 7")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .adopted(let adoptedAt, let outcome):
            HStack(spacing: 8) {
                Image(systemName: verdictIcon(outcome.verdict))
                    .foregroundStyle(verdictColor(outcome.verdict))
                Text(verdictText(outcome: outcome, adoptedAt: adoptedAt))
                    .font(.caption)
                    .foregroundStyle(.primary)
            }
        }
    }

    private func verdictIcon(_ v: OutcomeReport.Verdict) -> String {
        switch v {
        case .worked: return "arrow.down.right.circle.fill"
        case .regressed: return "arrow.up.right.circle.fill"
        case .inconclusive: return "minus.circle"
        }
    }

    private func verdictColor(_ v: OutcomeReport.Verdict) -> Color {
        switch v {
        case .worked: return .green
        case .regressed: return .red
        case .inconclusive: return .secondary
        }
    }

    private func verdictText(outcome: OutcomeReport, adoptedAt: Date) -> String {
        let days = Int(Date().timeIntervalSince(adoptedAt) / 86_400)
        if outcome.verdict == .worked, let kw = outcome.bestKeyword, let delta = outcome.bestDelta {
            // delta is end - baseline; negative delta = improved rank.
            let positions = abs(delta)
            return "Adopted \(days)d ago - best win: '\(kw)' \(delta < 0 ? "+" : "−")\(positions) position\(positions == 1 ? "" : "s")"
        }
        if outcome.verdict == .regressed {
            return "Adopted \(days)d ago - observed positions regressed on average. Consider reverting."
        }
        return "Adopted \(days)d ago - outcome inconclusive so far"
    }

    private func decodeOutcome(_ data: Data?) -> OutcomeReport? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(OutcomeReport.self, from: data)
    }

    private func copyAndTrack() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(candidate.text, forType: .string)
        copied = true

        guard let persistedField = MetadataChangeField(rawValue: field.rawValue) else { return }

        // Dedupe: if there's already an unadopted PendingMetadataChange with
        // the same (field, normalized text) for this app, do not create a
        // duplicate. Repeat-Copy is common (paste somewhere, come back, copy
        // again) and would otherwise inflate adoption counts and trigger
        // duplicate outcome notifications when the change ships.
        let normalized = candidate.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let alreadyPending = app.pendingChanges.contains { existing in
            existing.adoptedAt == nil &&
            existing.fieldRaw == persistedField.rawValue &&
            existing.candidateText.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == normalized
        }
        if alreadyPending { return }

        let baseline = OutcomeScorer.captureBaseline(targetKeywords: targetKeywords, app: app)
        let change = PendingMetadataChange(
            field: persistedField,
            candidateText: candidate.text,
            targetKeywords: targetKeywords,
            baselineRanksJSON: baseline,
            app: app
        )
        context.insert(change)
        try? context.save()
    }

    private enum TrackingBadgeInfo {
        case copiedNotAdopted(copiedAt: Date, manualField: Bool, change: PendingMetadataChange)
        case adoptedNoOutcomeYet(adoptedAt: Date)
        case adopted(adoptedAt: Date, outcome: OutcomeReport)
    }
}
