//
//  KeywordCSVExport.swift
//  Orbion
//
//  Builds a CSV string of all tracked keywords across every TrackedApp:
//  app, keyword, country, status, latest observed position, SERP competition
//  signal, last observed, and 7d position change.
//

import Foundation
import SwiftData

public enum KeywordCSVExport {
    @MainActor
    public static func makeCSV(in context: ModelContext) -> String {
        let descriptor = FetchDescriptor<TrackedKeyword>(
            sortBy: [SortDescriptor(\.createdAt)]
        )
        let keywords = (try? context.fetch(descriptor)) ?? []
        var lines: [String] = []
        lines.append("app,keyword,country,status,latest_observed_position,serp_competition_signal,last_observed_at,7d_position_change")
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        for kw in keywords where kw.status != .deleted {
            let app = kw.app?.name ?? ""
            let sortedRankings = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
            let latest = sortedRankings.first
            let latestRank = latest?.position.map(String.init) ?? ""
            let lastChecked = latest.map { ISO8601DateFormatter().string(from: $0.checkedAt) } ?? ""

            let serpCompetitionSignal: String = {
                guard let score = kw.popularitySamples
                    .filter({ $0.provider == .serpCompetitionSignal })
                    .max(by: { $0.fetchedAt < $1.fetchedAt })?
                    .popularityScore else { return "" }
                return String(score)
            }()

            let earlier = sortedRankings.first(where: { $0.checkedAt <= cutoff })
            let delta: String = {
                guard let lp = latest?.position, let pp = earlier?.position else { return "" }
                return String(lp - pp)
            }()

            lines.append([
                csvEscape(app),
                csvEscape(kw.keyword),
                kw.country,
                kw.status.rawValue,
                latestRank,
                serpCompetitionSignal,
                lastChecked,
                delta,
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    private static func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}
