//
//  CompetitorIntel.swift
//  Orbion
//
//  FM card on CompetitorDetailView that reads the competitor's latest
//  metadata snapshot + their keyword overlap data with the user's app, then
//  produces 3 strengths and 3 weaknesses.
//

import Foundation

public struct CompetitorIntelResult: Sendable {
    public let strengths: [String]
    public let weaknesses: [String]
}

@MainActor
public enum CompetitorIntel {
    public enum IntelError: Error, LocalizedError {
        case unavailable(reason: String)
        case generationFailed(String)

        public var errorDescription: String? {
            switch self {
            case .unavailable(let r): return "Apple Intelligence isn't available: \(r)"
            case .generationFailed(let m): return m
            }
        }
    }

    /// Heuristic-first: data-derived strengths/weaknesses always work;
    /// Foundation Models writes sharper analysis when available.
    public static func generate(for competitor: Competitor) async throws -> CompetitorIntelResult {
        if #available(macOS 26, *) {
            #if canImport(FoundationModels)
            let prompt = buildPrompt(competitor: competitor)
            if let fm = try? await FoundationModelsClient.shared.competitorIntel(prompt: prompt) {
                let result = CompetitorIntelResult(
                    strengths: fm.strengths.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                    weaknesses: fm.weaknesses.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                )
                if !result.strengths.isEmpty || !result.weaknesses.isEmpty { return result }
            }
            #endif
        }
        return CompetitorIntelHeuristics.intel(for: competitor)
    }

    private static func buildPrompt(competitor: Competitor) -> String {
        var lines: [String] = []
        let snapshot = competitor.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }.first
        let yourApp = competitor.app

        lines.append("Analyze this competitor for an indie iOS developer. Produce 3 strengths and 3 weaknesses.")
        lines.append("")
        lines.append("Their app: \(competitor.name ?? competitor.externalAppStoreId)")
        if let dev = competitor.developerName { lines.append("Developer: \(dev)") }
        if let genre = competitor.primaryGenre { lines.append("Category: \(genre)") }
        if let rc = competitor.ratingCount { lines.append("Ratings: \(rc.formatted())") }

        if let s = snapshot {
            if let n = s.name { lines.append("Title: \(n)") }
            if let sub = s.subtitle { lines.append("Subtitle: \(sub)") }
            if let d = s.appDescription {
                lines.append("Description excerpt: \(String(d.prefix(800)))")
            }
        }

        if let app = yourApp {
            lines.append("")
            lines.append("Compared against the user's app: \(app.name)")
            if let g = app.primaryGenre { lines.append("(category: \(g))") }
            let topOverlaps = competitor.overlaps
                .sorted { $0.latestPosition < $1.latestPosition }
                .prefix(8)
            if !topOverlaps.isEmpty {
                lines.append("They share these keywords with the user (latest observed competitor position):")
                for o in topOverlaps {
                    let kw = o.trackedKeyword?.keyword ?? "-"
                    lines.append("- \(kw) at #\(o.latestPosition)")
                }
            }
        }

        lines.append("")
        lines.append("Tasks:")
        lines.append("strengths: 3 concrete things this competitor does well - reference their actual subtitle/title/keywords. Skip platitudes.")
        lines.append("weaknesses: 3 specific gaps - keywords they don't target, angles they miss, weak metadata. Each should be a foothold the user could exploit.")
        return lines.joined(separator: "\n")
    }
}
