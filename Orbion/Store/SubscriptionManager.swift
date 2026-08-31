//
//  SubscriptionManager.swift
//  Orbion
//
//  StoreKit 2 subscription state for Orbion Pro.
//
//  Model: 7-day free trial from first launch (app-managed, no payment info
//  required up front), then a $4.99/month auto-renewable subscription is the
//  only tier. The trial is stamped into UserSettings so it survives
//  reinstalls of the same database; deleting the store restarts the trial,
//  which is an accepted tradeoff for keeping everything local and
//  account-free.
//
//  Fail-open on ambiguity: entitlement only blocks the app when we're sure
//  the trial has lapsed AND no verified transaction exists. StoreKit hiccups
//  must never lock out a paying user.
//

import Foundation
import StoreKit
import Observation

@Observable
@MainActor
final class SubscriptionManager {
    static let shared = SubscriptionManager()

    static let monthlyProductID = "app.orbion.pro.monthly"
    static let trialLength: TimeInterval = 7 * 86_400

    enum Entitlement: Equatable {
        /// Not yet determined - treated as access granted (fail-open).
        case unknown
        case subscribed
        case trial(daysLeft: Int)
        case expired

        var hasAccess: Bool {
            switch self {
            case .unknown, .subscribed, .trial: return true
            case .expired: return false
            }
        }
    }

    private(set) var entitlement: Entitlement = .unknown
    private(set) var monthlyProduct: Product?
    private(set) var purchaseInFlight = false
    var lastError: String?

    private var trialStartedAt: Date?
    private var updatesTask: Task<Void, Never>?

    /// Called once from RootView with the persisted trial start. Idempotent.
    func configure(trialStartedAt: Date) {
        self.trialStartedAt = trialStartedAt
        if updatesTask == nil {
            updatesTask = Task { [weak self] in
                for await update in Transaction.updates {
                    if case .verified(let transaction) = update {
                        await transaction.finish()
                    }
                    await self?.refreshEntitlement()
                }
            }
        }
        Task {
            await loadProductIfNeeded()
            await refreshEntitlement()
        }
    }

    func refreshEntitlement() async {
        var subscribed = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == Self.monthlyProductID, transaction.revocationDate == nil {
                subscribed = true
            }
        }
        if subscribed {
            entitlement = .subscribed
            return
        }
        guard let trialStartedAt else {
            entitlement = .unknown
            return
        }
        let trialEnd = trialStartedAt.addingTimeInterval(Self.trialLength)
        let remaining = trialEnd.timeIntervalSinceNow
        if remaining > 0 {
            entitlement = .trial(daysLeft: max(1, Int(ceil(remaining / 86_400))))
        } else {
            entitlement = .expired
        }
    }

    func loadProductIfNeeded() async {
        guard monthlyProduct == nil else { return }
        do {
            monthlyProduct = try await Product.products(for: [Self.monthlyProductID]).first
        } catch {
            // Paywall falls back to static price copy; purchase button retries.
            lastError = "Couldn't load the subscription from the App Store: \(error.localizedDescription)"
        }
    }

    func purchaseMonthly() async {
        purchaseInFlight = true
        defer { purchaseInFlight = false }
        lastError = nil
        await loadProductIfNeeded()
        guard let product = monthlyProduct else {
            lastError = lastError ?? "The subscription isn't available right now. Check your connection and try again."
            return
        }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                }
                await refreshEntitlement()
            case .userCancelled:
                break
            case .pending:
                lastError = "Purchase is pending approval (Ask to Buy). Access unlocks once it's approved."
            @unknown default:
                break
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func restorePurchases() async {
        lastError = nil
        do {
            try await AppStore.sync()
        } catch {
            lastError = "Restore failed: \(error.localizedDescription)"
        }
        await refreshEntitlement()
    }
}
