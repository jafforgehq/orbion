//
//  OnboardingView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]
    @State private var step = 0
    @State private var selectedCountry = "us"
    @State private var showAddApp = false
    @Query private var apps: [TrackedApp]

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "scope")
                .font(.system(size: 64))
                .foregroundStyle(.tint)

            switch step {
            case 0: welcome
            case 1: countryStep
            case 2: addAppStep
            default: doneStep
            }

            Spacer()

            controls
        }
        .padding(40)
        .frame(minWidth: 560, minHeight: 480)
        .sheet(isPresented: $showAddApp) {
            AddAppView { _ in
                step = 3
            }
        }
        .onChange(of: apps.count) { _, count in
            if step == 2, count > 0 { step = 3 }
        }
    }

    private var welcome: some View {
        VStack(spacing: 12) {
            Text("Welcome to Orbion")
                .font(.largeTitle.weight(.semibold))
                .accessibilityIdentifier("onboarding.welcome")
            Text("Find what to build. Grow what you shipped. Prove it's working.")
                .multilineTextAlignment(.center)
                .font(.title3)
                .foregroundStyle(.primary)
                .frame(maxWidth: 460)
            Text("On-device ASO for indie devs - research markets before you build, rewrite metadata after you ship, and watch how observed Apple Search positions move.")
                .multilineTextAlignment(.center)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)
        }
    }

    private var countryStep: some View {
        VStack(spacing: 16) {
            Text("Pick your primary App Store country")
                .font(.title2.weight(.semibold))
            Text("You can track multiple countries later. This is the default for new keywords and research.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)

            Picker("Primary country", selection: $selectedCountry) {
                ForEach(Countries.supported) { c in
                    Text("\(c.flag) \(c.name)").tag(c.code)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 320)
        }
    }

    private var addAppStep: some View {
        VStack(spacing: 16) {
            Text("Add your first app")
                .font(.title2.weight(.semibold))
            Text("Paste an App Store URL or ID. We'll fetch its metadata and seed a few starter keywords.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)

            Button {
                showAddApp = true
            } label: {
                Label("Add App", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var doneStep: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)
            Text("You're set up.")
                .font(.title2.weight(.semibold))
            Text("Orbion refreshes while it is open. Hit ⌘R any time to collect fresh observations.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var controls: some View {
        HStack {
            if step > 0 && step < 3 {
                Button("Back") { step -= 1 }
                    .keyboardShortcut(.cancelAction)
            }
            Spacer()
            switch step {
            case 0:
                Button("Get Started") { step = 1 }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("onboarding.getStarted")
            case 1:
                Button("Continue") {
                    try? UserSettingsRepository.update(in: context) { $0.primaryCountry = selectedCountry }
                    step = 2
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("onboarding.continue")
            case 2:
                Button("Skip for now") { step = 3 }
                    .accessibilityIdentifier("onboarding.skipApp")
            default:
                Button("Open Orbion") {
                    try? UserSettingsRepository.update(in: context) { $0.onboardingCompleted = true }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("onboarding.openApp")
            }
        }
        .padding(.horizontal, 40)
    }
}
