//
//  NotificationManager.swift
//  Orbion
//

import Foundation
import UserNotifications

@MainActor
final class NotificationManager {
    static let shared = NotificationManager()

    private(set) var authorized = false

    func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            do {
                authorized = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            } catch {
                authorized = false
            }
        case .authorized, .provisional, .ephemeral:
            authorized = true
        case .denied:
            authorized = false
        @unknown default:
            authorized = false
        }
    }

    func notify(title: String, body: String, identifier: String = UUID().uuidString) async {
        guard authorized else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Sync-event alerts

    func notifyRankCrash(keyword: String, appName: String, fromPosition: Int, toPosition: Int) async {
        let delta = toPosition - fromPosition
        await notify(
            title: "\(appName): rank dropped \(delta) for '\(keyword)'",
            body: "Now #\(toPosition), was #\(fromPosition).",
            identifier: "orbion.rank-crash.\(appName).\(keyword)"
        )
    }

    func notifyCompetitorChange(competitorName: String, appName: String, what: String) async {
        await notify(
            title: "\(competitorName) changed their listing",
            body: "\(what) — competing with \(appName).",
            identifier: "orbion.competitor-change.\(competitorName).\(Int(Date().timeIntervalSince1970))"
        )
    }

    func notifyOneStarReviews(count: Int, appName: String) async {
        await notify(
            title: "\(count) new 1-star review\(count == 1 ? "" : "s") for \(appName)",
            body: "Open the Reviews tab to read them and draft replies.",
            identifier: "orbion.one-star.\(appName).\(Int(Date().timeIntervalSince1970))"
        )
    }
}
