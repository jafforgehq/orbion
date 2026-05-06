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

        // Auto-detectable group (title, description) - if multiple candidates
        // for the same (app, field) all substring-match the same live text we
        // can only attribute the adoption to one of them. Pick the most
        // recently copied. Otherwise outcome scoring would multi-count and
        // outcome notifications would fire repeatedly for one shipped change.
        let autoDetectable = pending.filter { $0.fieldIsAutoDetectable }
        let groups = Dictionary(grouping: autoDetectable) { change -> String in
            "\(change.app?.id.uuidString ?? "no-app")|\(change.fieldRaw)"
        }
        for (_, group) in groups {
            // Most recent first - that's the candidate the user most likely
            // shipped if they iterated through several drafts.
            let sorted = group.sorted { $0.copiedAt > $1.copiedAt }
            var alreadyAttributed = false
            for change in sorted {
                guard !alreadyAttributed, let app = change.app else { continue }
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
                    alreadyAttributed = true
                    log.info("Detected adoption of \(change.fieldRaw, privacy: .public) for app \(app.name, privacy: .public)")
                }
            }
        }

        // Non-auto-detectable group (subtitle, keywords) - never auto-mark,
        // but nudge once after 7 days to ask the user to mark as shipped.
        let nonDetectable = pending.filter { !$0.fieldIsAutoDetectable }
        for change in nonDetectable {
            guard let app = change.app,
                  notificationsOn,
                  change.nudgedAt == nil,
                  change.copiedAt < nudgeCutoff
            else { continue }
            let days = Int(Date().timeIntervalSince(change.copiedAt) / 86_400)
            await NotificationManager.shared.notifyPendingNudge(
                appName: app.name,
                fieldName: change.field.displayName.lowercased(),
                daysSinceCopy: days,
                changeID: change.id
            )
            change.nudgedAt = .now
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
    /// exact candidate text and most users paste verbatim; if they edit, the
    /// half-prefix fallback covers single-line fields (title) and the middle
    /// slice fallback covers long fields (description) where the user might
    /// have tweaked the opening lines and pasted the rest.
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
        if normLive.contains(prefix) { return true }
        // For long candidates (descriptions can be up to 4000 chars), check
        // three slices at 25/50/75% of the candidate length. Catches edits
        // anywhere outside the kept body without requiring the user to keep
        // the exact midpoint untouched.
        if normCandidate.count > 100 {
            let sliceLen = 60
            for fraction in [0.25, 0.5, 0.75] {
                let center = Int(Double(normCandidate.count) * fraction)
                let lower = max(0, center - sliceLen / 2)
                let upper = min(normCandidate.count, lower + sliceLen)
                guard upper - lower >= 30 else { continue }
                let startIdx = normCandidate.index(normCandidate.startIndex, offsetBy: lower)
                let endIdx = normCandidate.index(normCandidate.startIndex, offsetBy: upper)
                let slice = String(normCandidate[startIdx..<endIdx])
                if normLive.contains(slice) { return true }
            }
        }
        return false
    }

    static func normalize(_ s: String) -> String {
        s.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
