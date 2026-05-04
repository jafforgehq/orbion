//
//  SignalNarrator.swift
//  Orbion
//
//  Replaces the raw rank-deltas list on the dashboard with a 2–3 sentence
//  news-brief style narrative. Reads recent rank movements and competitor
//  metadata changes across all tracked apps.
//

import Foundation
import SwiftData

struct SignalMovement: Sendable {
    let keyword: String
    let appName: String
    let fromRank: Int
    let toRank: Int
    var delta: Int { toRank - fromRank }
}

struct SignalCompetitorMove: Sendable {
    let competitorName: String
    let appName: String
    let what: String
}

@MainActor
enum SignalNarrator {
    static func narrative(forApps apps: [TrackedApp]) async -> String? {
        guard #available(macOS 26, *) else { return nil }
        let movements = collectMovements(apps: apps)
        let competitorMoves = collectCompetitorMoves(apps: apps)
        guard !movements.isEmpty || !competitorMoves.isEmpty else { return nil }

        #if canImport(FoundationModels)
        let prompt = buildPrompt(movements: movements, competitorMoves: competitorMoves)
        do {
            let fm = try await FoundationModelsClient.shared.signalNarrative(prompt: prompt)
            return fm.narrative.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    /// Pure-data movements list. Used as a fallback display when FM is unavailable.
    static func movements(forApps apps: [TrackedApp]) -> [SignalMovement] {
        collectMovements(apps: apps)
    }

    private static func collectMovements(apps: [TrackedApp]) -> [SignalMovement] {
        var rows: [SignalMovement] = []
        for app in apps {
            for kw in app.trackedKeywords where kw.status == .active {
                let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
                guard let latest = sorted.first, let prev = sorted.dropFirst().first,
                      let lp = latest.position, let pp = prev.position else { continue }
                let delta = lp - pp
                if delta == 0 { continue }
                rows.append(SignalMovement(keyword: kw.keyword, appName: app.name, fromRank: pp, toRank: lp))
            }
        }
        rows.sort { abs($0.delta) > abs($1.delta) }
        return Array(rows.prefix(8))
    }

    private static func collectCompetitorMoves(apps: [TrackedApp]) -> [SignalCompetitorMove] {
        let cutoff = Date().addingTimeInterval(-48 * 3600)
        var rows: [SignalCompetitorMove] = []
        for app in apps {
            for comp in app.competitors where comp.status == .active {
                let snapshots = comp.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }
                guard snapshots.count >= 2, let latest = snapshots.first, latest.fetchedAt > cutoff else { continue }
                let prev = snapshots[1]
                if latest.contentHash == prev.contentHash { continue }
                var changes: [String] = []
                if latest.name != prev.name { changes.append("name") }
                if latest.appDescription != prev.appDescription { changes.append("description") }
                if latest.releaseNotes != prev.releaseNotes { changes.append("release notes") }
                if latest.version != prev.version { changes.append("version bump") }
                if changes.isEmpty { continue }
                rows.append(SignalCompetitorMove(
                    competitorName: comp.name ?? comp.externalAppStoreId,
                    appName: app.name,
                    what: changes.joined(separator: ", ")
                ))
            }
        }
        return Array(rows.prefix(5))
    }

    private static func buildPrompt(movements: [SignalMovement], competitorMoves: [SignalCompetitorMove]) -> String {
        var lines: [String] = []
        lines.append("Write a 2–3 sentence morning news brief for an indie iOS developer about today's ASO signals across their tracked apps. Be concrete — name the keywords, ranks, and competitors. Skip generic framing ('here's your update'). No emoji.")
        lines.append("")
        if !movements.isEmpty {
            lines.append("Rank movements (sorted by absolute delta):")
            for m in movements {
                let sign = m.delta < 0 ? "" : "+"
                lines.append("- `\(m.keyword)` (\(m.appName)): #\(m.fromRank) → #\(m.toRank) (\(sign)\(m.delta))")
            }
        }
        if !competitorMoves.isEmpty {
            lines.append("")
            lines.append("Recent competitor metadata changes (last 48h):")
            for c in competitorMoves {
                lines.append("- \(c.competitorName) (vs \(c.appName)): \(c.what)")
            }
        }
        return lines.joined(separator: "\n")
    }
}
