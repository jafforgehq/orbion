//
//  CompetitorDetailView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

struct CompetitorDetailView: View {
    @Environment(\.modelContext) private var context
    let competitor: Competitor

    @State private var intel: CompetitorIntelResult?
    @State private var loadingIntel = false
    @State private var intelAttempted = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                statsRow
                intelCard
                sharedKeywords
                metadataDiff
            }
            .padding(24)
        }
        .navigationTitle(competitor.name ?? "Competitor")
        .toolbar {
            Button(competitor.status == .ignored ? "Restore" : "Ignore") {
                competitor.status = competitor.status == .ignored ? .active : .ignored
                competitor.updatedAt = .now
                try? context.save()
            }
        }
        .task(id: competitor.id) {
            if !intelAttempted, !competitor.metadataSnapshots.isEmpty {
                intelAttempted = true
                loadingIntel = true
                defer { loadingIntel = false }
                intel = try? await CompetitorIntel.generate(for: competitor)
            }
        }
    }

    @ViewBuilder
    private var intelCard: some View {
        if intel != nil || loadingIntel {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").foregroundStyle(.tint)
                    Text("Strategic intel").font(.headline)
                    if loadingIntel {
                        ProgressView().controlSize(.small)
                    }
                }
                if let intel {
                    HStack(alignment: .top, spacing: 16) {
                        intelColumn(title: "What they do well", items: intel.strengths, accent: .green)
                        intelColumn(title: "Gaps you could exploit", items: intel.weaknesses, accent: .orange)
                    }
                } else {
                    Text("Reading their listing and looking for angles you could exploit…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(.tint.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.tint.opacity(0.3), lineWidth: 1)
            )
        }
    }

    private func intelColumn(title: String, items: [String], accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)
                .textCase(.uppercase)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 5))
                        .foregroundStyle(accent)
                        .padding(.top, 6)
                    Text(item)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                        Text(o.trackedKeyword?.keyword ?? "-")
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
            let pairs = Self.snapshotPairs(snapshots)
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

    /// Pairs each snapshot with the next-newer one and returns only those with
    /// detected changes. Used to render a recent-changes list.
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

    private static func normalize(_ s: AppMetadataSnapshot) -> NormalizedMetadata {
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

struct SnapshotPair: Identifiable {
    let id = UUID()
    let newer: AppMetadataSnapshot
    let older: AppMetadataSnapshot
    let changes: [MetadataChange]
}
