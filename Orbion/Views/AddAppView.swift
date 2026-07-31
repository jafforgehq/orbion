//
//  AddAppView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

struct AddAppView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var settingsArr: [UserSettings]
    @Query private var existingApps: [TrackedApp]

    @State private var rawInput: String
    @State private var country: String
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var preview: AppPreview?
    @State private var confirmsOwnership = false

    var onAdded: (TrackedApp) -> Void

    init(prefilledInput: String? = nil, onAdded: @escaping (TrackedApp) -> Void = { _ in }) {
        self._rawInput = State(initialValue: prefilledInput ?? "")
        self._country = State(initialValue: "us")
        self.onAdded = onAdded
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add an App")
                .font(.title2.weight(.semibold))

            Text("Paste an App Store URL or ID. Examples:")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("https://apps.apple.com/us/app/things-3/id904237743")
                Text("id904237743")
                Text("904237743")
            }
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(.secondary)

            TextField("App Store URL or ID", text: $rawInput, prompt: Text("https://apps.apple.com/..."))
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { await preview() } }
                .accessibilityIdentifier("addApp.input")

            HStack {
                Picker("Country", selection: $country) {
                    ForEach(Countries.supported) { c in
                        Text("\(c.flag) \(c.name)").tag(c.code)
                    }
                }
                .frame(maxWidth: 280)

                Spacer()

                Button {
                    Task { await preview() }
                } label: {
                    if loading { ProgressView().controlSize(.small) }
                    else { Text("Look Up") }
                }
                .disabled(rawInput.trimmingCharacters(in: .whitespaces).isEmpty || loading)
                .accessibilityIdentifier("addApp.lookup")
            }

            if let preview {
                Divider()
                AppPreviewCard(preview: preview)
                Toggle("I own or manage this app", isOn: $confirmsOwnership)
                Text("Orbion only collects and analyzes written reviews for apps you confirm you publish or manage. App Store Connect will verify access when connected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .font(.callout)
            }

            Spacer()

            HStack {
                if loading {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Looking up app and seeding keywords…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(loading)
                Button {
                    Task { await commit() }
                } label: {
                    if loading {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                                .colorScheme(.dark)
                            Text("Adding…")
                        }
                    } else {
                        Text("Add to Orbion")
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(preview == nil || loading)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("addApp.commit")
            }
        }
        .padding(20)
        .frame(minWidth: 500, minHeight: 380)
        .task(id: settingsArr.first?.primaryCountry) {
            if let primary = settingsArr.first?.primaryCountry { country = primary }
        }
    }

    private func preview() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let parsed = try AppStoreInputParser.parse(rawInput)
            let countryToUse = (parsed.country ?? country).lowercased()
            let (result, _) = try await iTunesLookupClient.shared.lookup(appStoreId: parsed.appStoreId, country: countryToUse)
            preview = AppPreview(
                appStoreId: String(result.trackId),
                name: result.trackName,
                developerName: result.artistName,
                iconUrl: URL(string: result.artworkUrl512 ?? result.artworkUrl100 ?? ""),
                primaryGenre: result.primaryGenreName,
                version: result.version,
                averageRating: result.averageUserRating,
                ratingCount: result.userRatingCount,
                country: countryToUse
            )
            country = countryToUse
            // Detect duplicates.
            if existingApps.contains(where: { $0.appStoreId == String(result.trackId) && $0.country == countryToUse }) {
                errorMessage = "This app is already tracked in your library for \(countryToUse.uppercased())."
            }
        } catch let err as ItunesError {
            errorMessage = err.errorDescription
            preview = nil
        } catch {
            errorMessage = error.localizedDescription
            preview = nil
        }
    }

    private func commit() async {
        guard let preview else { return }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let input = AppStoreInput(appStoreId: preview.appStoreId, country: preview.country)
            var ownershipStatus: AppOwnershipStatus = confirmsOwnership ? .userConfirmed : .unverified
            if confirmsOwnership,
               ASCCredentials.isConfigured,
               await ASCClient.shared.canAccessApp(appStoreId: preview.appStoreId) {
                ownershipStatus = .appStoreConnectVerified
            }
            let app = try await SyncCoordinator.shared.importApp(
                input: input,
                fallbackCountry: preview.country,
                ownershipStatus: ownershipStatus,
                into: context
            )
            onAdded(app)
            dismiss()
            // Kick off the first full sweep so the user sees rank data,
            // competitors and reviews populate without a second click.
            Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

struct AppPreview: Sendable {
    let appStoreId: String
    let name: String
    let developerName: String?
    let iconUrl: URL?
    let primaryGenre: String?
    let version: String?
    let averageRating: Double?
    let ratingCount: Int?
    let country: String
}

private struct AppPreviewCard: View {
    let preview: AppPreview

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AppIcon(url: preview.iconUrl, size: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(preview.name)
                    .font(.headline)
                if let dev = preview.developerName {
                    Text(dev).foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    if let genre = preview.primaryGenre {
                        Label(genre, systemImage: "tag")
                    }
                    if let rating = preview.averageRating {
                        Label(String(format: "%.1f", rating), systemImage: "star.fill")
                    }
                    if let count = preview.ratingCount {
                        Text("(\(count.formatted()))")
                    }
                    Text("\(Countries.flag(for: preview.country)) \(preview.country.uppercased())")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 10))
    }
}
