//
//  WeeklyPlanTab.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

struct WeeklyPlanTab: View {
    @Environment(\.modelContext) private var context
    let app: TrackedApp

    @State private var generating = false
    @State private var errorMessage: String?

    var body: some View {
        let reports = app.weeklyReports.sorted { $0.generatedAt > $1.generatedAt }
        let latest = reports.first

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if let latest {
                    Text("Generated \(latest.generatedAt.formatted(.relative(presentation: .named)))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("No plan yet").foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await generate() }
                } label: {
                    if generating { ProgressView().controlSize(.small) }
                    else { Label("Generate Weekly Plan", systemImage: "sparkles") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(generating || !canGenerate)
                .help(canGenerate ? "Generate a weekly ASO plan" : eligibilityReason)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)

            Divider()

            if let latest {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let plan = decodedPlan(from: latest) {
                            actionableSection(for: plan)
                        }
                        Text((try? AttributedString(markdown: latest.reportMarkdown,
                                                    options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(latest.reportMarkdown))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(24)
                }
            } else {
                ContentUnavailableView {
                    Label("No weekly plan yet", systemImage: "doc.text")
                } description: {
                    Text(eligibilityReason)
                } actions: {
                    if canGenerate {
                        Button("Generate now") {
                            Task { await generate() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .alert("Couldn't generate", isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: .orbionGeneratePlan)) { _ in
            Task { await generate() }
        }
    }

    private var canGenerate: Bool { app.weeklyPlanEligibility.canGenerate }
    private var eligibilityReason: String { app.weeklyPlanEligibility.reason }

    @ViewBuilder
    private func actionableSection(for plan: WeeklyPlanOutput) -> some View {
        if let test = plan.recommendedMetadataTest {
            recommendedTestCard(test: test)
        }
    }

    private func recommendedTestCard(test: WeeklyPlanOutput.MetadataTest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Recommended test", systemImage: "flask")
                .font(.headline)
            Text(test.reason)
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 12) {
                if let before = test.before, !before.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Before").font(.caption2).foregroundStyle(.secondary)
                        Text(before).font(.callout)
                    }
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Proposed").font(.caption2).foregroundStyle(.secondary)
                    Text(test.after).font(.callout.weight(.medium))
                }
                Spacer()
            }
            HStack(spacing: 8) {
                ForEach(test.targetKeywords, id: \.self) { kw in
                    Text(kw).font(.caption2)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.tint.opacity(0.18), in: Capsule())
                }
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(test.after, forType: .string)
                    copiedTest = true
                } label: {
                    Label(copiedTest ? "Copied" : "Copy proposed text",
                          systemImage: copiedTest ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    @State private var copiedTest = false

    private func decodedPlan(from report: WeeklyASOReport) -> WeeklyPlanOutput? {
        try? JSONDecoder().decode(WeeklyPlanOutput.self, from: report.reportJSON)
    }

    private func generate() async {
        guard canGenerate else {
            errorMessage = eligibilityReason
            return
        }
        generating = true
        defer { generating = false }
        do {
            try await WeeklyPlanGenerator.shared.generate(forApp: app, in: context)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
