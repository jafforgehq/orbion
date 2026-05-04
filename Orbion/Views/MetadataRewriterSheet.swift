//
//  MetadataRewriterSheet.swift
//  Orbion
//
//  Sheet that asks Foundation Models for 3–5 candidate strings for a given
//  metadata field (title, subtitle, keywords, or description). Candidates can
//  be copied to clipboard or pre-filled into a new ASOExperiment.
//

import SwiftUI
import SwiftData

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
                Text("Target keywords (pick 1–5)").font(.caption).foregroundStyle(.secondary)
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
                        : "Pick 1–5 target keywords above and tap Generate.")
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(candidates) { candidate in
                            CandidateRow(candidate: candidate, field: field, app: app)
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
    let candidate: RewriteCandidate
    let field: MetadataRewriter.Field
    let app: TrackedApp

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

            HStack {
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(candidate.text, forType: .string)
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
    }
}
