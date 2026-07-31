//
//  ASORationaler.swift
//  Orbion
//
//  Optional FM enrichment for the deterministic ASO Score: writes a one-paragraph
//  summary + 3 ordered next steps. Falls back gracefully if FM is unavailable -
//  the deterministic breakdown is the source of truth.
//

import Foundation

public struct ASORationale: Sendable {
    public let summary: String
    public let nextSteps: [String]
}

@MainActor
public enum ASORationaler {
    public static func rationale(for app: TrackedApp, score: ASOScoreResult) async -> ASORationale? {
        guard #available(macOS 26, *) else { return nil }
        #if canImport(FoundationModels)
        let prompt = buildPrompt(app: app, score: score)
        do {
            let fm = try await FoundationModelsClient.shared.asoScoreRationale(prompt: prompt)
            let steps = fm.nextSteps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return ASORationale(summary: fm.summary.trimmingCharacters(in: .whitespacesAndNewlines), nextSteps: steps)
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    private static func buildPrompt(app: TrackedApp, score: ASOScoreResult) -> String {
        var lines: [String] = []
        lines.append("Write a 1-paragraph plain-language summary + 3 ordered next steps for an indie iOS developer's ASO health.")
        lines.append("")
        lines.append("App: \(app.name)\(app.primaryGenre.map { " · \($0)" } ?? "")")
        lines.append("Country: \(app.country.uppercased())")
        lines.append("Overall ASO Score: \(score.overall)/100")
        lines.append("")
        lines.append("Section breakdown:")
        for s in score.sections {
            lines.append("- \(s.title): \(s.earned)/\(s.max) - \(s.detail)")
        }
        lines.append("")
        if let lowest = score.lowestSection {
            lines.append("Lowest-scoring area: \(lowest.title).")
        }
        lines.append("")
        lines.append("Tasks: summary should reference the actual scores. Next steps must be specific and completable in <30 minutes each. Skip platitudes ('improve user experience'). Reference the app name and category when relevant.")
        return lines.joined(separator: "\n")
    }
}
