//
//  SearchAdsOnboardingSheet.swift
//  Orbion
//
//  5-screen guided setup for Apple Search Ads. The end state is a verified
//  set of credentials saved in Keychain (.p8) + UserSettings (Org/Client/Team/Key).
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

private enum OnboardingStep: Int, CaseIterable {
    case intro
    case createApiClient
    case credentials
    case verify
    case done

    var title: String {
        switch self {
        case .intro: return "Connect Apple Search Ads"
        case .createApiClient: return "Generate an API client"
        case .credentials: return "Paste your credentials"
        case .verify: return "Verify access"
        case .done: return "All set"
        }
    }
}

struct SearchAdsOnboardingSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var step: OnboardingStep = .intro
    @State private var orgId: String = ""
    @State private var clientId: String = ""
    @State private var teamId: String = ""
    @State private var keyId: String = ""
    @State private var privateKeyPEM: String = ""
    @State private var privateKeyFilename: String = ""
    @State private var verifying = false
    @State private var errorMessage: String?
    @State private var verifiedAcls: [SearchAdsACL] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title).font(.title.weight(.semibold))
                progressDots
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            Divider()

            ScrollView {
                contentView
                    .padding(24)
            }

            Divider()
            controls
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        .frame(minWidth: 600, minHeight: 540)
        .alert("Couldn't verify",
               isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })) {
            Button("OK", role: .cancel) { }
        } message: { Text(errorMessage ?? "") }
    }

    private var progressDots: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingStep.allCases, id: \.self) { s in
                Circle()
                    .fill(s.rawValue <= step.rawValue ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 7, height: 7)
            }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        switch step {
        case .intro: introContent
        case .createApiClient: createClientContent
        case .credentials: credentialsForm
        case .verify: verifyContent
        case .done: doneContent
        }
    }

    // MARK: - Step 1: intro

    private var introContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
            Text("Apple Search Ads gives Orbion the popularity score for every keyword you track — the number Astro and AppTweak charge $79/mo to show.")
                .font(.title3)
            VStack(alignment: .leading, spacing: 6) {
                Label("Free — no spending required", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Label("About 3 minutes one-time setup", systemImage: "clock")
                Label("Your private key stays in this Mac's Keychain — never synced to iCloud", systemImage: "lock.shield")
            }
            .padding(.top, 8)
        }
    }

    // MARK: - Step 2: how to create the API client

    private var createClientContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open Apple Search Ads and create an API client. This takes about 90 seconds:")
                .font(.body)
            stepRow(1, text: "Sign in at [searchads.apple.com](https://searchads.apple.com) with your Apple Developer ID.")
            stepRow(2, text: "If this is your first time, accept the free terms — you don't have to fund a campaign.")
            stepRow(3, text: "Open **Account Settings → API**.")
            stepRow(4, text: "Click **Create** to generate a new API user, give it a name like *Orbion*, and assign it the **API Account Read** role.")
            stepRow(5, text: "Click **View** next to the new client. You'll see Org ID, Client ID, Team ID, Key ID, and a **Download Private Key** button — save the `.p8` file somewhere safe.")
            Text("Then come back here and paste those four IDs and the .p8 file in the next step.")
                .padding(.top, 8)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Step 3: credentials form

    private var credentialsForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Paste the four IDs from Apple Search Ads, and select the `.p8` file you just downloaded.")
                .foregroundStyle(.secondary)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Org ID").font(.callout).foregroundStyle(.secondary).frame(width: 110, alignment: .trailing)
                    TextField("e.g. 1234567", text: $orgId).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Client ID").font(.callout).foregroundStyle(.secondary).frame(width: 110, alignment: .trailing)
                    TextField("UUID-shaped", text: $clientId).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Team ID").font(.callout).foregroundStyle(.secondary).frame(width: 110, alignment: .trailing)
                    TextField("UUID-shaped", text: $teamId).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Key ID").font(.callout).foregroundStyle(.secondary).frame(width: 110, alignment: .trailing)
                    TextField("e.g. ABCDE12345", text: $keyId).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Private key").font(.callout).foregroundStyle(.secondary).frame(width: 110, alignment: .trailing)
                    HStack {
                        Text(privateKeyFilename.isEmpty ? "No file selected" : privateKeyFilename)
                            .foregroundStyle(privateKeyFilename.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Choose .p8…") { selectP8() }
                    }
                }
            }
            Text("Tip: the Key ID is the 10-character chunk in the .p8 filename — `AuthKey_ABCDE12345.p8` → `ABCDE12345`. We'll fill it in for you when you choose the file.")
                .font(.caption).foregroundStyle(.tertiary)
        }
    }

    private func selectP8() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let p8 = UTType(filenameExtension: "p8") {
            panel.allowedContentTypes = [p8]
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) else {
                errorMessage = "The selected file isn't UTF-8 text — make sure you picked the .p8 from Search Ads."
                return
            }
            privateKeyPEM = text
            privateKeyFilename = url.lastPathComponent
            // Auto-extract Key ID from filename if it matches the AuthKey_XXXXXXXXXX.p8 convention.
            if keyId.isEmpty,
               let extracted = url.deletingPathExtension().lastPathComponent.components(separatedBy: "_").last,
               extracted.count == 10 {
                keyId = extracted
            }
        } catch {
            errorMessage = "Couldn't read the .p8 file: \(error.localizedDescription)"
        }
    }

    // MARK: - Step 4: verify

    private var verifyContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if verifying {
                ProgressView("Talking to Apple ID and Search Ads…")
            } else if !verifiedAcls.isEmpty {
                Text("Apple confirmed access to:").font(.headline)
                ForEach(verifiedAcls, id: \.orgId) { acl in
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        VStack(alignment: .leading) {
                            Text(acl.orgName).font(.callout.weight(.medium))
                            Text("Org ID \(acl.orgId)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(8)
                    .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 6))
                }
                Text("Looks good. Click **Connect** to save these credentials.")
                    .padding(.top, 8)
            } else {
                Text("Click **Verify** to test the credentials against Apple. Nothing is saved until verification succeeds.")
            }
        }
    }

    // MARK: - Step 5: done

    private var doneContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)
            Text("Connected.").font(.title2.weight(.semibold))
            Text("Orbion will refresh popularity scores for your tracked keywords on the next sync, and reuse them every 7 days. You can manage credentials in Settings → Search Ads.")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Footer controls

    @ViewBuilder
    private var controls: some View {
        HStack {
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Spacer()

            switch step {
            case .intro:
                Button("Continue") { step = .createApiClient }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            case .createApiClient:
                Button("Back") { step = .intro }
                Button("I have my credentials") { step = .credentials }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            case .credentials:
                Button("Back") { step = .createApiClient }
                Button("Verify") {
                    Task { await verify() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!credentialsComplete)
            case .verify:
                Button("Back") { step = .credentials }
                Button("Connect") {
                    Task { await save() }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(verifiedAcls.isEmpty)
            case .done:
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var credentialsComplete: Bool {
        !orgId.isEmpty
            && !clientId.isEmpty
            && !teamId.isEmpty
            && !keyId.isEmpty
            && !privateKeyPEM.isEmpty
    }

    private func verify() async {
        verifying = true
        defer { verifying = false }
        step = .verify
        errorMessage = nil
        verifiedAcls = []

        let bundle = SearchAdsCredentialsBundle(
            orgId: orgId.trimmingCharacters(in: .whitespacesAndNewlines),
            clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
            teamId: teamId.trimmingCharacters(in: .whitespacesAndNewlines),
            keyId: keyId.trimmingCharacters(in: .whitespacesAndNewlines),
            privateKeyPEM: privateKeyPEM
        )
        do {
            await SearchAdsOAuthClient.shared.invalidate()
            verifiedAcls = try await SearchAdsClient.shared.acls(credentials: bundle)
            if verifiedAcls.isEmpty {
                errorMessage = "Apple accepted the credentials but returned no Org memberships. Make sure the API user has at least one Org assigned."
            }
        } catch let err as SearchAdsError {
            errorMessage = err.errorDescription
            step = .credentials
        } catch {
            errorMessage = error.localizedDescription
            step = .credentials
        }
    }

    private func save() async {
        do {
            try SearchAdsCredentials.save(
                orgId: orgId.trimmingCharacters(in: .whitespacesAndNewlines),
                clientId: clientId.trimmingCharacters(in: .whitespacesAndNewlines),
                teamId: teamId.trimmingCharacters(in: .whitespacesAndNewlines),
                keyId: keyId.trimmingCharacters(in: .whitespacesAndNewlines),
                privateKeyPEM: privateKeyPEM,
                in: context
            )
            step = .done
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Step instructions helper

    private func stepRow(_ number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
            Text(.init(text))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
