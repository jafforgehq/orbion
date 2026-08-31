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
        lines.append("app,keyword,country,status,latest_observed_position,serp_competition_signal,apple_ads_popularity,apple_ads_report_month,last_observed_at,7d_position_change")
        for kw in keywords where kw.status != .deleted {
            let app = kw.app?.name ?? ""
            let sortedRankings = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
            let latest = sortedRankings.first
            let latestRank = latest?.position.map(String.init) ?? ""
            let lastChecked = latest.map { ISO8601DateFormatter().string(from: $0.checkedAt) } ?? ""

            func latestSample(_ provider: PopularityProvider) -> KeywordPopularity? {
                kw.popularitySamples
                    .filter { $0.provider == provider }
                    .max(by: { $0.fetchedAt < $1.fetchedAt })
            }
            let serpCompetitionSignal = latestSample(.serpCompetitionSignal)
                .map { String($0.popularityScore) } ?? ""
            let adsSample = latestSample(.appleAdsPopularity)
            let adsPopularity = adsSample.map { String($0.popularityScore) } ?? ""
            let adsMonth = adsSample?.sourcePeriod ?? ""

            // Same bounded weekly delta as the UI; empty when unmeasured
            // rather than a comparison against arbitrarily old rows.
            let readings = kw.rankings.map { (checkedAt: $0.checkedAt, position: $0.position) }
            let delta = OverallTrendAnalyzer.keywordDelta(readings: readings)
                .map(String.init) ?? ""

            lines.append([
                csvEscape(app),
                csvEscape(kw.keyword),
                kw.country,
                kw.status.rawValue,
                latestRank,
                serpCompetitionSignal,
                adsPopularity,
                adsMonth,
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
