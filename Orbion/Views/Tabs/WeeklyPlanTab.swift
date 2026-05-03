//
//  WeeklyPlanTab.swift
//  Orbion
//

import SwiftUI
import SwiftData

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
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)

            Divider()

            if let latest {
                ScrollView {
                    Text((try? AttributedString(markdown: latest.reportMarkdown,
                                                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(latest.reportMarkdown))
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .leading)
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

    private var canGenerate: Bool {
        let activeKeywords = app.trackedKeywords.filter { $0.status == .active }.count
        let activeCompetitors = app.competitors.filter { $0.status == .active }.count
        let rankingDays = Set(app.rankings.map { Calendar.current.startOfDay(for: $0.checkedAt) }).count
        return activeKeywords >= 3 && rankingDays >= 2 && activeCompetitors >= 3
    }

    private var eligibilityReason: String {
        let activeKeywords = app.trackedKeywords.filter { $0.status == .active }.count
        let activeCompetitors = app.competitors.filter { $0.status == .active }.count
        let rankingDays = Set(app.rankings.map { Calendar.current.startOfDay(for: $0.checkedAt) }).count
        var missing: [String] = []
        if activeKeywords < 3 { missing.append("at least 3 active keywords (have \(activeKeywords))") }
        if rankingDays < 2 { missing.append("2 days of rank data (have \(rankingDays))") }
        if activeCompetitors < 3 { missing.append("3 competitors (have \(activeCompetitors))") }
        if missing.isEmpty { return "Ready to generate." }
        return "Need: \(missing.joined(separator: ", "))."
    }

    private func generate() async {
        guard canGenerate else { return }
        generating = true
        defer { generating = false }
        do {
            try await WeeklyPlanGenerator.shared.generate(forApp: app, in: context)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
