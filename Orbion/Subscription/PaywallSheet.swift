//
//  PaywallSheet.swift
//  Orbion
//
//  Soft paywall: explains the gated feature, shows the price, and CTAs to start
//  the StoreKit purchase flow once the App Store products are configured.
//

import SwiftUI
import SwiftData

struct PaywallSheet: View {
    @Environment(\.dismiss) private var dismiss
    let feature: String
    let reason: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                Text(feature)
                    .font(.title.weight(.semibold))
                Text(reason)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                priceRow(label: "Monthly", price: "$7.99 / month", subline: "14-day free trial")
                priceRow(label: "Annual", price: "$79 / year", subline: "30-day free trial • save 17%")
            }

            Spacer()

            HStack {
                Button("Maybe later") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Start free trial") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(true)
            }
            Text("StoreKit purchase wiring lands once App Store Connect products are registered.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(20)
        .frame(minWidth: 480, minHeight: 380)
    }

    private func priceRow(label: String, price: String, subline: String) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(label).font(.headline)
                Text(price).font(.system(.title3, design: .rounded).weight(.semibold))
                Text(subline).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 10))
    }
}
