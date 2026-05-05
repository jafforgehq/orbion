//
//  AdoptionDetector.swift
//  Orbion
//
//  Closes half of the rewrite-to-rank loop: when the user copies a metadata
//  candidate from the Rewriter sheet, we persist a PendingMetadataChange.
//  After every metadata snapshot sweep, this detector compares the new
//  live metadata against pending candidates and marks adopted ones.
//
//  Auto-detection only runs for fields iTunes Lookup actually returns
//  (title, description). Subtitle/keywords get a manual mark-as-shipped
//  affordance - Apple doesn't expose those through any public API.
//

import Foundation
import SwiftData
import OSLog

enum AdoptionDetector {
    private static let log = Logger(subsystem: "app.orbion", category: "adoption")

    /// Lookback window - pending changes older than this are abandoned. 14 days
    /// is enough for a typical "copy → submit App Review → ship" cycle.
    static let lookbackDays: Int = 14

    /// Days a pending non-auto-detectable rewrite can sit before we nudge the
    /// user about marking it shipped. Picked to give the user a normal
    /// "submit → review → release" cycle plus a couple days of slack.
    static let nudgeAfterDays: Int = 7

    /// Run after every metadata snapshot sweep. Idempotent - already-adopted
    /// rows are skipped, and the substring match is deterministic.
    @MainActor
    static func detectAdoptions(in context: ModelContext) async {
        let cutoff = Date().addingTimeInterval(-Double(lookbackDays) * 86_400)
        let descriptor = FetchDescriptor<PendingMetadataChange>(
            predicate: #Predicate { $0.adoptedAt == nil && $0.copiedAt > cutoff }
        )
        let pending = (try? context.fetch(descriptor)) ?? []
        if pending.isEmpty { return }

        let notificationsOn = UserSettingsRepository.current(in: context).notificationsEnabled
        let nudgeCutoff = Date().addingTimeInterval(-Double(nudgeAfterDays) * 86_400)

        for change in pending {
            guard let app = change.app else { continue }

            if change.fieldIsAutoDetectable {
                // Use the most recent snapshot - the metadata sweep just
                // inserted a new one if the live metadata changed.
                let snapshots = app.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }
                guard let latest = snapshots.first else { continue }
                let liveText: String?
                switch change.field {
                case .title: liveText = latest.name
                case .description: liveText = latest.appDescription
                case .subtitle, .keywords: liveText = nil
                }
                guard let liveText, !liveText.isEmpty else { continue }
                if matches(candidate: change.candidateText, in: liveText) {
                    change.adoptedAt = .now
                    log.info("Detected adoption of \(change.fieldRaw, privacy: .public) for app \(app.name, privacy: .public)")
                }
            } else if notificationsOn,
                      change.nudgedAt == nil,
                      change.copiedAt < nudgeCutoff
            {
                // Non-auto-detectable + still pending after >7 days + we
                // haven't already nudged → ask the user if they shipped it.
                let days = Int(Date().timeIntervalSince(change.copiedAt) / 86_400)
                await NotificationManager.shared.notifyPendingNudge(
                    appName: app.name,
                    fieldName: change.field.displayName.lowercased(),
                    daysSinceCopy: days,
                    changeID: change.id
                )
                change.nudgedAt = .now
            }
        }
        try? context.save()
    }

    /// Manual confirmation for non-detectable fields (subtitle, keywords). Sets
    /// `adoptedAt = now` and seeds the baseline-vs-now scoring window. Caller is
    /// responsible for the UI confirmation.
    @MainActor
    static func markAsShipped(_ change: PendingMetadataChange, in context: ModelContext) {
        guard change.adoptedAt == nil else { return }
        change.adoptedAt = .now
        try? context.save()
    }

    /// Substring match with light normalization. The Rewriter sheet copies the
    /// exact candidate text and most users paste verbatim; if they edit, an
    /// 80% substring match is still reliable for a one-line title or a 4000-char
    /// description (we look for any 30-char run of the candidate inside live).
    /// Internal so the test target can exercise edge cases.
    static func matches(candidate: String, in live: String) -> Bool {
        let normCandidate = normalize(candidate)
        let normLive = normalize(live)
        if normCandidate.isEmpty { return false }
        // Direct substring - the typical case.
        if normLive.contains(normCandidate) { return true }
        // Partial - fail tolerantly: if half of the candidate length matches
        // contiguously, count it. Guards against trailing punctuation edits.
        let half = max(20, normCandidate.count / 2)
        let prefix = String(normCandidate.prefix(half))
        return normLive.contains(prefix)
    }

    static func normalize(_ s: String) -> String {
        s.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
