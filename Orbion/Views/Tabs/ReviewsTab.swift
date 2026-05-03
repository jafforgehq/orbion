//
//  ReviewsTab.swift
//  Orbion
//

import SwiftUI
import SwiftData

struct ReviewsTab: View {
    @Environment(\.modelContext) private var context
    let app: TrackedApp

    @State private var clustering = false
    @State private var errorMessage: String?

    var body: some View {
        let themes = app.reviewThemes.sorted { $0.reviewCount > $1.reviewCount }
        let reviews = app.reviews.sorted { $0.submittedAt > $1.submittedAt }

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("\(reviews.count.formatted()) review\(reviews.count == 1 ? "" : "s") collected")
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await cluster() }
                } label: {
                    if clustering { ProgressView().controlSize(.small) }
                    else { Label("Cluster themes", systemImage: "sparkles") }
                }
                .disabled(reviews.count < 5 || clustering)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)

            if !themes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(themes) { theme in
                            ThemeChip(theme: theme)
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .padding(.bottom, 8)
            }

            Divider()

            if reviews.isEmpty {
                ContentUnavailableView("No reviews yet",
                                       systemImage: "text.bubble",
                                       description: Text("Reviews appear after the daily sync pulls them from the public iTunes RSS feed."))
            } else {
                List(reviews) { review in
                    ReviewRow(review: review)
                }
                .listStyle(.plain)
            }
        }
        .alert("Couldn't cluster reviews", isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })) {
            Button("OK", role: .cancel) { }
        } message: { Text(errorMessage ?? "") }
    }

    private func cluster() async {
        clustering = true
        defer { clustering = false }
        do {
            try await ReviewClusterer.shared.clusterIfNeeded(forApp: app, in: context)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

private struct ThemeChip: View {
    let theme: ReviewTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(theme.label.capitalized).font(.system(.callout).weight(.medium))
            Text("\(theme.reviewCount) mention\(theme.reviewCount == 1 ? "" : "s") • \(theme.sentiment.rawValue)")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color, in: Capsule())
    }

    private var color: AnyShapeStyle {
        switch theme.sentiment {
        case .complaint: AnyShapeStyle(.red.opacity(0.18))
        case .praise: AnyShapeStyle(.green.opacity(0.18))
        case .featureRequest: AnyShapeStyle(.blue.opacity(0.18))
        }
    }
}

private struct ReviewRow: View {
    let review: Review

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                StarRow(rating: review.rating)
                if let title = review.title, !title.isEmpty {
                    Text(title).font(.headline)
                }
                Spacer()
                Text(review.submittedAt.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(review.body).font(.callout)
            HStack(spacing: 8) {
                if let v = review.appVersion { Text("v\(v)") }
                if let a = review.authorName { Text(a) }
                Text("\(Countries.flag(for: review.country)) \(review.country.uppercased())")
            }
            .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
    }
}

private struct StarRow: View {
    let rating: Int
    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<5, id: \.self) { i in
                Image(systemName: i < rating ? "star.fill" : "star")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
            }
        }
    }
}
