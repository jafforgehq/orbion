//
//  ReviewsTab.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

struct ReviewsTab: View {
    @Environment(\.modelContext) private var context
    let app: TrackedApp

    @State private var clustering = false
    @State private var errorMessage: String?
    @State private var topAction: String?
    @State private var loadingTopAction = false
    @State private var confirmingOwnership = false

    var body: some View {
        Group {
            if app.ownershipStatus.permitsReviewCollection {
                reviewsContent
            } else {
                ownershipGate
            }
        }
        .alert("Couldn't cluster reviews", isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })) {
            Button("OK", role: .cancel) { }
        } message: { Text(errorMessage ?? "") }
    }

    private var reviewsContent: some View {
        let themes = app.reviewThemes.sorted { $0.reviewCount > $1.reviewCount }
        let reviews = app.reviews.sorted { $0.submittedAt > $1.submittedAt }

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(reviews.count.formatted()) review\(reviews.count == 1 ? "" : "s") collected")
                        .foregroundStyle(.secondary)
                    Text(app.ownershipStatus.displayName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if reviews.count >= 250 {
                        Text("Apple's public RSS feed caps at the ~250 most recent reviews.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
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
                if topAction != nil || loadingTopAction {
                    topActionCard
                        .padding(.horizontal, 24)
                        .padding(.bottom, 6)
                }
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
                                       description: Text("Reviews for apps you own or manage appear after a sync while Orbion is open."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(reviews) { review in
                    ReviewRow(review: review, app: app)
                }
                .listStyle(.plain)
            }
        }
    }

    private var ownershipGate: some View {
        ContentUnavailableView {
            Label("Review analysis is limited to your apps", systemImage: "checkmark.shield")
        } description: {
            Text("Confirm that you publish or manage \(app.name). Orbion does not collect or analyze competitor review text.")
        } actions: {
            Button {
                Task { await confirmOwnership() }
            } label: {
                if confirmingOwnership {
                    ProgressView().controlSize(.small)
                } else {
                    Text("Confirm I own or manage this app")
                }
            }
            .disabled(confirmingOwnership)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var topActionCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(.tint)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Highest-leverage action")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                    .textCase(.uppercase)
                if let action = topAction {
                    Text(action)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if loadingTopAction {
                    Text("Reading themes for the single biggest win…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.tint.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.tint.opacity(0.3), lineWidth: 1)
        )
    }

    private func cluster() async {
        clustering = true
        defer { clustering = false }
        do {
            try await ReviewClusterer.shared.clusterIfNeeded(forApp: app, in: context)
            // After clustering completes, ask FM for the top action.
            await loadTopAction()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func loadTopAction() async {
        guard !app.reviewThemes.isEmpty else { return }
        loadingTopAction = true
        defer { loadingTopAction = false }
        topAction = try? await ReviewActionPicker.topAction(for: app)
    }

    private func confirmOwnership() async {
        confirmingOwnership = true
        defer { confirmingOwnership = false }
        let verified: Bool
        if ASCCredentials.isConfigured {
            verified = await ASCClient.shared.canAccessApp(appStoreId: app.appStoreId)
        } else {
            verified = false
        }
        app.ownershipStatus = verified ? .appStoreConnectVerified : .userConfirmed
        try? context.save()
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
    let app: TrackedApp

    @State private var draftedReply: String?
    @State private var isDrafting = false
    @State private var draftError: String?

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
                Spacer()
                Button {
                    Task { await draft() }
                } label: {
                    if isDrafting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Label("Draft reply", systemImage: "sparkles")
                            .font(.caption)
                    }
                }
                .buttonStyle(.borderless)
                .disabled(isDrafting)
            }
            .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .sheet(item: Binding(
            get: { draftedReply.map { DraftedReply(text: $0) } },
            set: { newValue in if newValue == nil { draftedReply = nil } }
        )) { draft in
            DraftedReplyView(text: draft.text, onClose: { draftedReply = nil })
        }
        .alert("Couldn't draft reply", isPresented: Binding(
            get: { draftError != nil },
            set: { _ in draftError = nil }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(draftError ?? "")
        }
    }

    private func draft() async {
        isDrafting = true
        defer { isDrafting = false }
        do {
            draftedReply = try await ReviewReplyDrafter.draft(for: review, app: app)
        } catch {
            draftError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

private struct DraftedReply: Identifiable {
    let id = UUID()
    let text: String
}

private struct DraftedReplyView: View {
    @State var text: String
    let onClose: () -> Void

    init(text: String, onClose: @escaping () -> Void) {
        _text = State(initialValue: text)
        self.onClose = onClose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Draft reply", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Text("\(text.count) chars")
                    .foregroundStyle(.secondary)
                    .font(.caption.monospacedDigit())
            }
            Text("Generated on-device. Edit before posting in App Store Connect - Apple doesn't allow third-party APIs to post replies.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 140)
                .padding(8)
                .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Spacer()
                Button("Close") { onClose() }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    onClose()
                } label: {
                    Label("Copy reply", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 480)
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
