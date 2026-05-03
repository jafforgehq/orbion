//
//  MetadataTab.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct SnapshotPair: Identifiable {
    let id = UUID()
    let newer: AppMetadataSnapshot
    let older: AppMetadataSnapshot
    let changes: [MetadataChange]
}

struct MetadataTab: View {
    let app: TrackedApp
    @State private var view: MetadataView = .textDiff

    enum MetadataView: String, CaseIterable, Identifiable {
        case textDiff = "Text diffs"
        case visual = "Visual timeline"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $view) {
                ForEach(MetadataView.allCases) { v in
                    Text(v.rawValue).tag(v)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            Divider()

            switch view {
            case .textDiff: textDiffContent
            case .visual: VisualTimelineView(title: app.name, snapshots: app.metadataSnapshots)
            }
        }
    }

    @ViewBuilder
    private var textDiffContent: some View {
        let snapshots = app.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }
        let pairs = MetadataTab.snapshotPairs(snapshots)

        if pairs.isEmpty {
            ContentUnavailableView(
                "No diffs yet",
                systemImage: "list.bullet.rectangle",
                description: Text("Need at least two snapshots to show a diff. Snapshots are taken daily by the sync coordinator.")
            )
        } else {
            List(pairs) { pair in
                SnapshotPairRow(pair: pair)
            }
            .listStyle(.plain)
        }
    }

    static func snapshotPairs(_ snapshots: [AppMetadataSnapshot]) -> [SnapshotPair] {
        var pairs: [SnapshotPair] = []
        guard snapshots.count >= 2 else { return pairs }
        for index in 0..<(snapshots.count - 1) {
            let newer = snapshots[index]
            let older = snapshots[index + 1]
            let changes = MetadataDiffer.detectChanges(
                previous: normalize(older),
                next: normalize(newer)
            )
            if !changes.isEmpty {
                pairs.append(SnapshotPair(newer: newer, older: older, changes: changes))
            }
        }
        return pairs
    }

    static func normalize(_ s: AppMetadataSnapshot) -> NormalizedMetadata {
        NormalizedMetadata(
            name: s.name,
            appDescription: s.appDescription,
            releaseNotes: s.releaseNotes,
            version: s.version,
            iconUrl: s.iconUrl,
            screenshotUrls: s.screenshotUrls,
            averageRating: s.averageRating.map { NSDecimalNumber(decimal: $0).doubleValue },
            ratingCount: s.ratingCount,
            price: s.price.map { NSDecimalNumber(decimal: $0).doubleValue },
            currency: s.currency
        )
    }
}

private struct SnapshotPairRow: View {
    let pair: SnapshotPair

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(pair.newer.fetchedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.headline)
            ForEach(pair.changes) { change in
                VStack(alignment: .leading, spacing: 2) {
                    Text(change.field.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .top) {
                        Text(String(change.beforeText.prefix(160)))
                            .strikethrough()
                            .foregroundStyle(.red)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Text(String(change.afterText.prefix(160)))
                            .foregroundStyle(.green)
                    }
                    .font(.callout)
                }
                .padding(8)
                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.vertical, 4)
    }
}
