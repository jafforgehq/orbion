//
//  PaywallView.swift
//  Orbion
//
//  Shown full-screen when the 7-day trial has lapsed with no subscription,
//  and as a sheet from the trial countdown. One tier, honest copy.
//

import SwiftUI
import StoreKit

struct PaywallView: View {
    @State private var manager = SubscriptionManager.shared

    /// Set when presented as a sheet during the trial (dismissable);
    /// nil when shown as the post-trial gate (not dismissable).
    var onDismiss: (() -> Void)?

    private var priceText: String {
        manager.monthlyProduct?.displayPrice ?? "$4.99"
    }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(systemName: "scope")
                    .font(.system(size: 44))
                    .foregroundStyle(.tint)
                Text(onDismiss == nil ? "Your free week is up" : "Orbion Pro")
                    .font(.title.weight(.semibold))
                Text("One plan, everything included. Your data stays on your Mac either way.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                benefit("chart.line.uptrend.xyaxis", "Daily observed-position tracking across 50 storefronts")
                benefit("checkmark.seal", "The PROVE loop — every rewrite tracked to a 7/14/28-day verdict")
                benefit("sparkles", "Metadata rewriter, review replies, weekly plans — on-device AI on macOS 26+, deterministic drafts everywhere")
                benefit("megaphone", "Apple Ads popularity with your own credentials (beta)")
                benefit("person.2", "Competitor discovery and metadata-change alerts")
            }
            .padding(20)
            .frame(maxWidth: 460, alignment: .leading)
            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))

            VStack(spacing: 10) {
                Button {
                    Task { await manager.purchaseMonthly() }
                } label: {
                    Group {
                        if manager.purchaseInFlight {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Subscribe — \(priceText)/month")
                        }
                    }
                    .frame(maxWidth: 300)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(manager.purchaseInFlight)

                Text("Auto-renews monthly until cancelled in App Store settings. No separate account — the subscription lives with your Apple ID.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)

                HStack(spacing: 16) {
                    Button("Restore Purchases") {
                        Task { await manager.restorePurchases() }
                    }
                    .buttonStyle(.link)
                    if let onDismiss {
                        Button("Not now") { onDismiss() }
                            .buttonStyle(.link)
                    }
                }
                .font(.callout)

                if let error = manager.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            await manager.loadProductIfNeeded()
            await manager.refreshEntitlement()
        }
    }

    private func benefit(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(.tint)
                .frame(width: 22)
            Text(text)
                .font(.callout)
        }
    }
}
