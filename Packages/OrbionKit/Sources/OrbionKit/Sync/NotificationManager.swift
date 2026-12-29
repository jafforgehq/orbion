//
//  NotificationManager.swift
//  Orbion
//

import Foundation
import UserNotifications

@MainActor
public final class NotificationManager {
    public static let shared = NotificationManager()

    private(set) var authorized = false

    public func requestAuthorizationIfNeeded() async {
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

    public func notify(title: String, body: String, identifier: String = UUID().uuidString) async {
        guard authorized else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Sync-event alerts

    public func notifyRankCrash(keyword: String, appName: String, fromPosition: Int, toPosition: Int) async {
        let delta = toPosition - fromPosition
        await notify(
            title: "\(appName): observed position dropped \(delta) for '\(keyword)'",
            body: "Now #\(toPosition), was #\(fromPosition).",
            identifier: "orbion.rank-crash.\(appName).\(keyword)"
        )
    }

    public func notifyCompetitorChange(competitorName: String, appName: String, what: String) async {
        await notify(
            title: "\(competitorName) changed their listing",
            body: "\(what) - competing with \(appName).",
            identifier: "orbion.competitor-change.\(competitorName).\(Int(Date().timeIntervalSince1970))"
        )
    }

    public func notifyOneStarReviews(count: Int, appName: String) async {
        await notify(
            title: "\(count) new 1-star review\(count == 1 ? "" : "s") for \(appName)",
            body: "Open the Reviews tab to read them and draft replies.",
            identifier: "orbion.one-star.\(appName).\(Int(Date().timeIntervalSince1970))"
        )
    }

    public func notifyAppleChartEvent(
        _ event: AppleChartTrackedEvent,
        chartName: String,
        country: String,
        observationID: UUID
    ) async {
        let title: String
        let body: String
        let appStoreID: String
        switch event {
        case .entered(let id, let appName, let position):
            appStoreID = id
            title = "\(appName) entered Apple’s \(chartName)"
            body = "Observed at #\(position) in \(country.uppercased())."
        case .exited(let id, let appName, let previousPosition):
            appStoreID = id
            title = "\(appName) left Apple’s returned chart"
            body = "Previously observed at #\(previousPosition) in \(country.uppercased())."
        case .moved(let id, let appName, let previousPosition, let currentPosition):
            appStoreID = id
            let direction = currentPosition < previousPosition ? "rose" : "fell"
            title = "\(appName) \(direction) on Apple’s \(chartName)"
            body = "Now #\(currentPosition), previously #\(previousPosition) in \(country.uppercased())."
        }
        await notify(
            title: title,
            body: body,
            identifier: "orbion.apple-chart.\(observationID.uuidString).\(appStoreID)"
        )
    }

    // MARK: - PROVE loop

    /// Fired the first time OutcomeScorer marks a rewrite as `.worked`. The
    /// identifier is keyed off the change UUID so we never re-notify on the
    /// same change.
    public func notifyOutcomeWorked(appName: String, fieldName: String, bestKeyword: String?, bestDelta: Int?, changeID: UUID) async {
        let body: String
        if let kw = bestKeyword, let delta = bestDelta, delta < 0 {
            body = "‘\(kw)’ rose \(abs(delta)) positions after the \(fieldName) change on \(appName)."
        } else {
            body = "Average observed positions improved after the \(fieldName) change on \(appName)."
        }
        await notify(
            title: "Search positions improved",
            body: body,
            identifier: "orbion.outcome.worked.\(changeID.uuidString)"
        )
    }

    /// Fired the first time OutcomeScorer marks a rewrite as `.regressed`.
    /// Suggests the user review/revert.
    public func notifyOutcomeRegressed(appName: String, fieldName: String, changeID: UUID) async {
        await notify(
            title: "Search positions declined",
            body: "Average observed positions declined after the \(fieldName) change on \(appName). Review the comparison before deciding what to change.",
            identifier: "orbion.outcome.regressed.\(changeID.uuidString)"
        )
    }

    /// Fired once when a non-auto-detectable pending rewrite (subtitle/keywords)
    /// has been waiting >7 days without adoption. Reminds the user to either
    /// mark it shipped or dismiss.
    public func notifyPendingNudge(appName: String, fieldName: String, daysSinceCopy: Int, changeID: UUID) async {
        await notify(
            title: "Did you ship the \(fieldName) rewrite?",
            body: "Copied \(daysSinceCopy) days ago for \(appName). Tap Mark as shipped in the Rewriter sheet so Orbion can score it.",
            identifier: "orbion.pending-nudge.\(changeID.uuidString)"
        )
    }
}
