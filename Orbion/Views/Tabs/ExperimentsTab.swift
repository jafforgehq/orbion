//
//  ExperimentsTab.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct ExperimentsTab: View {
    @Environment(\.modelContext) private var context
    let app: TrackedApp

    @State private var showNew = false

    var body: some View {
        let experiments = app.experiments.sorted { $0.createdAt > $1.createdAt }

        VStack(spacing: 0) {
            HStack {
                Text("\(experiments.count) experiment\(experiments.count == 1 ? "" : "s")")
                    .foregroundStyle(.secondary)
                Spacer()
                Button { showNew = true } label: {
                    Label("New experiment", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)

            Divider()

            if experiments.isEmpty {
                ContentUnavailableView("No experiments yet",
                                       systemImage: "flask",
                                       description: Text("Log a metadata change as an experiment, mark it implemented, and Orbion will score the rank impact."))
            } else {
                List(experiments) { exp in
                    ExperimentRow(experiment: exp)
                }
                .listStyle(.plain)
            }
        }
        .sheet(isPresented: $showNew) {
            NewExperimentSheet(app: app)
        }
    }
}

private struct ExperimentRow: View {
    @Environment(\.modelContext) private var context
    let experiment: ASOExperiment

    @State private var analyzing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(experiment.title).font(.headline)
                Spacer()
                if let label = currentConfidenceLabel {
                    Text(label.displayName)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(color(for: label), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            HStack(spacing: 8) {
                Text(experiment.changeType.displayName)
                Text("•")
                Text(experiment.status.rawValue.capitalized)
                if let imp = experiment.implementedAt {
                    Text("• Implemented \(imp.formatted(.relative(presentation: .named)))")
                }
            }
            .font(.caption).foregroundStyle(.secondary)

            if let before = experiment.beforeText, let after = experiment.afterText {
                HStack(alignment: .top) {
                    VStack(alignment: .leading) {
                        Text("Before").font(.caption2).foregroundStyle(.secondary)
                        Text(before).font(.callout)
                    }
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    VStack(alignment: .leading) {
                        Text("After").font(.caption2).foregroundStyle(.secondary)
                        Text(after).font(.callout)
                    }
                }
                .padding(8)
                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
            }

            HStack {
                if experiment.implementedAt == nil {
                    Button("Mark Implemented") {
                        experiment.implementedAt = .now
                        experiment.status = .implemented
                        try? context.save()
                    }
                } else {
                    Button {
                        Task { await analyze() }
                    } label: {
                        if analyzing { ProgressView().controlSize(.small) }
                        else { Text("Analyze Now") }
                    }
                    .disabled(analyzing)
                }
                Spacer()
            }
        }
        .padding(.vertical, 4)
    }

    private var currentConfidenceLabel: ConfidenceLabel? {
        let labels = experiment.experimentKeywords.compactMap(\.confidenceLabel)
        if labels.isEmpty { return nil }
        // Most-common wins.
        let grouped = Dictionary(grouping: labels, by: { $0 })
        return grouped.max { $0.value.count < $1.value.count }?.key
    }

    private func color(for label: ConfidenceLabel) -> Color {
        switch label {
        case .likelyHelped: .green
        case .likelyHurt: .red
        case .noSignal: .gray
        case .tooEarly: .orange
        }
    }

    private func analyze() async {
        analyzing = true
        defer { analyzing = false }
        guard let implemented = experiment.implementedAt else { return }
        let days = DateMath.daysBetween(implemented, .now)
        var signals: [ExperimentSignal] = []
        for link in experiment.experimentKeywords {
            guard let kw = link.trackedKeyword else { continue }
            let cutoff = implemented
            let beforeRank = kw.rankings
                .filter { $0.checkedAt < cutoff }
                .max(by: { $0.checkedAt < $1.checkedAt })?.position
            let afterRank = kw.rankings
                .filter { $0.checkedAt >= cutoff }
                .max(by: { $0.checkedAt < $1.checkedAt })?.position
            link.rankBefore = beforeRank
            link.rankAfter = afterRank
            signals.append(.init(trackedKeywordId: kw.id, rankBefore: beforeRank, rankAfter: afterRank))
        }
        let computation = ExperimentConfidenceScorer.compute(signals: signals, daysSinceChange: days)
        for link in experiment.experimentKeywords {
            link.confidenceLabel = computation.label
            link.analysis = computation.reason
        }
        experiment.status = .analyzed
        experiment.updatedAt = .now
        try? context.save()
    }
}

struct NewExperimentSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let app: TrackedApp

    @State private var title = ""
    @State private var hypothesis = ""
    @State private var changeType: ExperimentChangeType = .title
    @State private var beforeText = ""
    @State private var afterText = ""
    @State private var selectedKeywordIds: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New experiment").font(.title2.weight(.semibold))

            Form {
                TextField("Title", text: $title)
                Picker("Change type", selection: $changeType) {
                    ForEach(ExperimentChangeType.allCases, id: \.self) { t in
                        Text(t.displayName).tag(t)
                    }
                }
                TextField("Hypothesis (optional)", text: $hypothesis, axis: .vertical)
                    .lineLimit(2...4)

                Section("Change") {
                    TextField("Before", text: $beforeText, axis: .vertical)
                        .lineLimit(2...5)
                    TextField("After", text: $afterText, axis: .vertical)
                        .lineLimit(2...5)
                }

                Section("Target keywords") {
                    ForEach(app.trackedKeywords.filter { $0.status == .active }) { kw in
                        Toggle(kw.keyword, isOn: Binding(
                            get: { selectedKeywordIds.contains(kw.id) },
                            set: { isOn in
                                if isOn { selectedKeywordIds.insert(kw.id) }
                                else { selectedKeywordIds.remove(kw.id) }
                            }
                        ))
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create") { create() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || selectedKeywordIds.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 540, minHeight: 460)
    }

    private func create() {
        let exp = ASOExperiment(
            title: title,
            hypothesis: hypothesis.isEmpty ? nil : hypothesis,
            changeType: changeType,
            beforeText: beforeText.isEmpty ? nil : beforeText,
            afterText: afterText.isEmpty ? nil : afterText,
            app: app
        )
        context.insert(exp)
        for kw in app.trackedKeywords where selectedKeywordIds.contains(kw.id) {
            let link = ASOExperimentKeyword(experiment: exp, trackedKeyword: kw)
            context.insert(link)
        }
        try? context.save()
        dismiss()
    }
}
