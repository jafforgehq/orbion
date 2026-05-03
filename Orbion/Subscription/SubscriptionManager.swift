//
//  SubscriptionManager.swift
//  Orbion
//
//  Wraps StoreKit 2 entitlement reads. v1 ships with the StoreKit configuration
//  pending — until then the manager exposes a manual override toggle that lets
//  the developer flip plans for QA. When the App Store Connect SKUs are
//  registered, swap the override for `Transaction.currentEntitlements`.
//

import Foundation
import StoreKit
import SwiftData

@MainActor
final class SubscriptionManager {
    static let shared = SubscriptionManager()

    /// Product IDs as they will be registered in App Store Connect.
    static let monthlyProductId = "app.orbion.pro.monthly"
    static let annualProductId = "app.orbion.pro.annual"

    /// Re-read entitlements and update the singleton settings row.
    func refresh(in context: ModelContext) async {
        var status: SubscriptionStatus = .free
        var expires: Date?

        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == Self.monthlyProductId
                || transaction.productID == Self.annualProductId {
                status = .pro
                expires = transaction.expirationDate
            }
        }

        try? UserSettingsRepository.update(in: context) {
            $0.subscriptionStatus = status
            $0.subscriptionExpiresAt = expires
        }
    }

    /// Dev-mode override: flip plan without going through the App Store.
    /// Removes when StoreKit configuration is wired up.
    func setStatusOverride(_ status: SubscriptionStatus, in context: ModelContext) {
        try? UserSettingsRepository.update(in: context) {
            $0.subscriptionStatus = status
            $0.subscriptionExpiresAt = status == .pro ? Calendar.current.date(byAdding: .year, value: 1, to: .now) : nil
        }
    }
}
