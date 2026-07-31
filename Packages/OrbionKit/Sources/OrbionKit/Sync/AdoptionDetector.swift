//
//  AdoptionDetector.swift
//  Orbion
//
//  Closes half of the rewrite-to-rank loop: when the user copies a metadata
//  candidate from the Rewriter sheet, we persist a PendingMetadataChange.
//  After every metadata snapshot sweep, this detector compares the new
//  live metadata against pending candidates and marks adopted ones.
//
//  Auto-detection runs for any field whose live text the latest snapshot has
//  captured. Title and description always populate via iTunes Lookup; subtitle
//  and keywords populate only when App Store Connect is connected (the metadata
//  sweep enriches the snapshot via ASCMetadataFetcher). When a field has no
//  live text, the detector falls through to the manual mark-as-shipped path
//  and nudges the user after 7 days.
//

import Foundation
import SwiftData
import OSLog

public enum AdoptionDetector {
    private static let log = Logger(subsystem: "app.orbion", category: "adoption")

    /// Lookback window - pending changes older than this are abandoned. 14 days
    /// is enough for a typical "copy → submit App Review → ship" cycle.
    public static let lookbackDays: Int = 14

    /// Days a pending non-auto-detectable rewrite can sit before we nudge the
    /// user about marking it shipped. Picked to give the user a normal
    /// "submit → review → release" cycle plus a couple days of slack.
    public static let nudgeAfterDays: Int = 7

    @MainActor
    public static func detectAdoptions(in context: ModelContext) async {
        let cutoff = Date().addingTimeInterval(-Double(lookbackDays) * 86_400)
        let descriptor = FetchDescriptor<PendingMetadataChange>(
            predicate: #Predicate { $0.adoptedAt == nil && $0.copiedAt > cutoff }
        )
        let pending = (try? context.fetch(descriptor)) ?? []
        if pending.isEmpty { return }

        let notificationsOn = UserSettingsRepository.current(in: context).notificationsEnabled
        let nudgeCutoff = Date().addingTimeInterval(-Double(nudgeAfterDays) * 86_400)

        // Group by (app, field). Within a group, the most recently copied
        // candidate is checked first - if several drafts substring-match the
        // same live text we can only attribute the adoption to one.
        let groups = Dictionary(grouping: pending) { change -> String in
            "\(change.app?.id.uuidString ?? "no-app")|\(change.fieldRaw)"
        }
        for (_, group) in groups {
            let sorted = group.sorted { $0.copiedAt > $1.copiedAt }
            var alreadyAttributed = false
            for change in sorted {
                guard let app = change.app else { continue }
                let latest = app.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }.first
                let liveText = Self.liveText(for: change.field, in: latest)

                if let liveText, !liveText.isEmpty {
                    if !alreadyAttributed,
                       matches(candidate: change.candidateText, in: liveText)
                    {
                        change.adoptedAt = .now
                        alreadyAttributed = true
                        log.info("Detected adoption of \(change.fieldRaw, privacy: .public) for app \(app.name, privacy: .public)")
                    }
                    continue
                }

                // No live text for this field (subtitle/keywords without ASC).
                // Nudge once after 7 days so the user remembers to mark it.
                if notificationsOn,
                   change.nudgedAt == nil,
                   change.copiedAt < nudgeCutoff
                {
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
        }
        try? context.save()
    }

    /// Manual confirmation for fields without populated live text (e.g.
    /// subtitle/keywords when ASC is not connected). Sets `adoptedAt = now`.
    /// Caller is responsible for the UI confirmation.
    @MainActor
    public static func markAsShipped(_ change: PendingMetadataChange, in context: ModelContext) {
        guard change.adoptedAt == nil else { return }
        change.adoptedAt = .now
        try? context.save()
    }

    /// Resolves the "live" text on the most recent snapshot for a given field.
    /// Returns nil when the field isn't represented in the snapshot at all
    /// (subtitle/keywords without ASC).
    public static func liveText(
        for field: MetadataChangeField,
        in snapshot: AppMetadataSnapshot?
    ) -> String? {
        guard let snapshot else { return nil }
        switch field {
        case .title: return snapshot.name
        case .description: return snapshot.appDescription
        case .subtitle: return snapshot.subtitle
        case .keywords: return snapshot.keywordsField
        }
    }

    /// Substring match with light normalization. The Rewriter sheet copies the
    /// exact candidate text and most users paste verbatim; if they edit, the
    /// half-prefix fallback covers single-line fields (title) and the middle
    /// slice fallback covers long fields (description) where the user might
    /// have tweaked the opening lines and pasted the rest.
    /// Internal so the test target can exercise edge cases.
    public static func matches(candidate: String, in live: String) -> Bool {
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

    public static func normalize(_ s: String) -> String {
        s.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
