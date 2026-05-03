//
//  CompetitorDetailView.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct CompetitorDetailView: View {
    @Environment(\.modelContext) private var context
    let competitor: Competitor

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                statsRow
                sharedKeywords
                metadataDiff
            }
            .padding(24)
        }
        .navigationTitle(competitor.name ?? "Competitor")
        .toolbar {
            NavigationLink {
                VisualTimelineView(title: competitor.name ?? "Competitor", snapshots: competitor.metadataSnapshots)
            } label: {
                Label("Visual timeline", systemImage: "photo.stack")
            }
            Button(competitor.status == .ignored ? "Restore" : "Ignore") {
                competitor.status = competitor.status == .ignored ? .active : .ignored
                competitor.updatedAt = .now
                try? context.save()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            AppIcon(url: competitor.iconUrl, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(competitor.name ?? competitor.externalAppStoreId).font(.title2.weight(.semibold))
                if let dev = competitor.developerName {
                    Text(dev).foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    if let genre = competitor.primaryGenre {
                        Label(genre, systemImage: "tag")
                    }
                    if let rc = competitor.ratingCount {
                        Label("\(rc.formatted())", systemImage: "star")
                    }
                    Text("\(Countries.flag(for: competitor.country)) \(competitor.country.uppercased())")
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var statsRow: some View {
        HStack(spacing: 12) {
            stat("Score", value: String(format: "%.1f", NSDecimalNumber(decimal: competitor.competitorScore).doubleValue))
            stat("Shared keywords", value: "\(competitor.overlaps.count)")
            stat("Top 10 overlaps", value: "\(competitor.overlaps.filter { $0.latestPosition <= 10 }.count)")
            stat("Snapshots", value: "\(competitor.metadataSnapshots.count)")
        }
    }

    private func stat(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var sharedKeywords: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Shared keywords").font(.headline)
            if competitor.overlaps.isEmpty {
                Text("No keyword overlap data yet.").foregroundStyle(.secondary)
            } else {
                Table(competitor.overlaps.sorted { $0.latestPosition < $1.latestPosition }) {
                    TableColumn("Keyword") { o in
                        Text(o.trackedKeyword?.keyword ?? "—")
                    }
                    TableColumn("Latest #") { o in
                        Text("\(o.latestPosition)")
                            .font(.system(.body, design: .monospaced))
                    }
                    .width(80)
                    TableColumn("Best #") { o in
                        Text("\(o.bestPosition)")
                            .font(.system(.body, design: .monospaced))
                    }
                    .width(80)
                    TableColumn("Appearances") { o in
                        Text("\(o.appearancesCount)")
                    }
                    .width(100)
                    TableColumn("Last seen") { o in
                        Text(o.lastSeenAt.formatted(.relative(presentation: .named)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 240)
            }
        }
    }

    private var metadataDiff: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Metadata changes").font(.headline)
            let snapshots = competitor.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }
            let pairs = MetadataTab.snapshotPairs(snapshots)
            if pairs.isEmpty {
                Text("No metadata changes detected yet.").foregroundStyle(.secondary)
            } else {
                ForEach(pairs.prefix(3)) { pair in
                    Text(pair.newer.fetchedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.callout.weight(.medium))
                    ForEach(pair.changes) { change in
                        HStack(alignment: .top) {
                            Text(change.field.rawValue.replacingOccurrences(of: "_", with: " "))
                                .font(.caption.weight(.medium))
                                .frame(width: 100, alignment: .leading)
                                .foregroundStyle(.secondary)
                            Text(String(change.beforeText.prefix(80)))
                                .strikethrough()
                                .foregroundStyle(.red)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            Text(String(change.afterText.prefix(80)))
                                .foregroundStyle(.green)
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }
}
