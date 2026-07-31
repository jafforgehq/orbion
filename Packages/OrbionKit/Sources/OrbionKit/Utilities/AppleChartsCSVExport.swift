import Foundation

public enum AppleChartsCSVExport {
    public static func makeCSV(
        snapshots: [AppleChartSnapshot],
        country: String,
        kind: AppleChartKind,
        trackedAppIDs: Set<String>
    ) -> String {
        var lines = [
            "storefront,apple_chart,feed_updated_at,observed_by_orbion_at,apple_position,app_store_id,app_name,developer,app_store_url,is_tracked"
        ]
        let formatter = ISO8601DateFormatter()
        let matching = snapshots
            .filter { $0.country == country && $0.chartKind == kind }
            .sorted { $0.fetchedAt < $1.fetchedAt }

        for snapshot in matching {
            for entry in snapshot.entries.sorted(by: { $0.position < $1.position }) {
                lines.append([
                    country.uppercased(),
                    csvEscape(kind.displayName),
                    snapshot.feedUpdatedAt.map(formatter.string(from:)) ?? "",
                    formatter.string(from: snapshot.fetchedAt),
                    String(entry.position),
                    csvEscape(entry.externalAppStoreId),
                    csvEscape(entry.name),
                    csvEscape(entry.developerName ?? ""),
                    csvEscape(entry.appStoreURL?.absoluteString ?? ""),
                    trackedAppIDs.contains(entry.externalAppStoreId) ? "true" : "false",
                ].joined(separator: ","))
            }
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
