//
//  VisualTimelineView.swift
//  Orbion
//
//  Visual evolution of an app or competitor's listing — icon + screenshots per
//  metadata snapshot, presented as a horizontal timeline. Tapping any snapshot
//  opens a side-by-side view against the previous one.
//

import SwiftUI

struct VisualTimelineView: View {
    let title: String
    let snapshots: [AppMetadataSnapshot]

    @State private var compareIndex: Int?

    private var sortedSnapshots: [AppMetadataSnapshot] {
        snapshots.sorted { $0.fetchedAt > $1.fetchedAt }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            Divider()
            if sortedSnapshots.count < 2 {
                ContentUnavailableView(
                    "Need more history",
                    systemImage: "photo.stack",
                    description: Text("The visual timeline needs at least two metadata snapshots. New snapshots come in after each daily sync — or hit Sync Now twice over a day to populate.")
                )
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 24) {
                        iconTimeline
                        screenshotTimeline
                    }
                    .padding(24)
                }
            }
        }
        .navigationTitle(title)
        .sheet(item: compareSelection) { selection in
            CompareSheet(newer: selection.newer, older: selection.older)
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(sortedSnapshots.count) snapshot\(sortedSnapshots.count == 1 ? "" : "s")")
                    .font(.headline)
                if let oldest = sortedSnapshots.last, let newest = sortedSnapshots.first {
                    Text("\(oldest.fetchedAt.formatted(date: .abbreviated, time: .omitted)) → \(newest.fetchedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }

    private var iconTimeline: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Icon").font(.headline)
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(Array(sortedSnapshots.enumerated()), id: \.element.id) { index, snap in
                        Button {
                            // Compare against the previous (older) snapshot if it exists.
                            if index < sortedSnapshots.count - 1 {
                                compareIndex = index
                            }
                        } label: {
                            VStack(spacing: 6) {
                                AppIcon(url: snap.iconUrl, size: 84)
                                Text(snap.fetchedAt.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                if let v = snap.version {
                                    Text("v\(v)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var screenshotTimeline: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Screenshots").font(.headline)
            VStack(spacing: 16) {
                ForEach(sortedSnapshots.prefix(8), id: \.id) { snap in
                    snapshotRow(snap)
                }
            }
        }
    }

    private func snapshotRow(_ snap: AppMetadataSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(snap.fetchedAt.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption.weight(.medium))
                if let v = snap.version {
                    Text("v\(v)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 8) {
                    if snap.screenshotUrls.isEmpty {
                        Text("No screenshots in this snapshot")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                            .padding(8)
                    } else {
                        ForEach(snap.screenshotUrls.prefix(8), id: \.self) { url in
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable()
                                        .aspectRatio(contentMode: .fit)
                                case .empty, .failure:
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(.secondary.opacity(0.2))
                                @unknown default:
                                    EmptyView()
                                }
                            }
                            .frame(width: 110, height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 10))
    }

    private struct CompareSelection: Identifiable {
        let id = UUID()
        let newer: AppMetadataSnapshot
        let older: AppMetadataSnapshot
    }

    private var compareSelection: Binding<CompareSelection?> {
        Binding(
            get: {
                guard let i = compareIndex,
                      i < sortedSnapshots.count - 1 else { return nil }
                return CompareSelection(
                    newer: sortedSnapshots[i],
                    older: sortedSnapshots[i + 1]
                )
            },
            set: { _ in compareIndex = nil }
        )
    }
}

private struct CompareSheet: View {
    @Environment(\.dismiss) private var dismiss
    let newer: AppMetadataSnapshot
    let older: AppMetadataSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Visual diff").font(.title2.weight(.semibold))
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(alignment: .top, spacing: 24) {
                snapshotPanel(snap: older, label: "Before")
                Image(systemName: "arrow.right")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                    .padding(.top, 60)
                snapshotPanel(snap: newer, label: "After")
            }
        }
        .padding(24)
        .frame(minWidth: 900, minHeight: 600)
    }

    private func snapshotPanel(snap: AppMetadataSnapshot, label: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(snap.fetchedAt.formatted(date: .long, time: .shortened))
                .font(.callout)
            HStack(alignment: .top, spacing: 8) {
                AppIcon(url: snap.iconUrl, size: 64)
                VStack(alignment: .leading) {
                    if let name = snap.name {
                        Text(name).font(.headline)
                    }
                    if let v = snap.version {
                        Text("v\(v)").font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
            ScrollView(.vertical, showsIndicators: true) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], spacing: 6) {
                    ForEach(snap.screenshotUrls, id: \.self) { url in
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable()
                                    .aspectRatio(contentMode: .fit)
                            case .empty, .failure:
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(.secondary.opacity(0.2))
                            @unknown default:
                                EmptyView()
                            }
                        }
                        .frame(width: 100, height: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .frame(maxHeight: 480)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
