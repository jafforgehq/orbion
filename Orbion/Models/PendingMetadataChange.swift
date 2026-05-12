import Foundation
import SwiftData

/// A metadata candidate the user copied from the Rewriter sheet. We capture
/// baseline ranks at copy-time so we can score what the rewrite did once the
/// change ships and the next sync cycle picks it up.
///
/// Adoption detection auto-runs only for fields iTunes Lookup actually returns
/// (title via trackName, description). Subtitle and keywords-field rewrites
/// require the user to mark them shipped manually - Apple doesn't expose those.
@Model
final class PendingMetadataChange {
    @Attribute(.unique) var id: UUID
    /// One of: "title", "subtitle", "keywords", "description". Stored as String
    /// to mirror the SwiftData-friendly pattern used elsewhere (statusRaw etc.).
    var fieldRaw: String
    var candidateText: String
    /// Lowercased keywords this rewrite targets. Outcome is scored against these.
    var targetKeywords: [String]
    /// JSON-encoded `[String: Int?]` keyword → rank position at copy time.
    /// `nil` rank = not found in top-200 (we still score the delta).
    var baselineRanksJSON: Data
    var copiedAt: Date
    var adoptedAt: Date?
    /// JSON-encoded `OutcomeReport`. Populated once we have ≥7 days of post-
    /// adoption rank data.
    var outcomeJSON: Data?
    /// User dismissed the wins-ledger row for this change.
    var dismissed: Bool
    /// Last verdict we sent a push for. Prevents re-notifying on every sync
    /// once the verdict is established (or if it flips back briefly).
    var notifiedVerdictRaw: String?
    /// Set once we've nudged the user about a non-auto-detectable rewrite
    /// (subtitle/keywords) that's been pending >7 days. One nudge per change.
    var nudgedAt: Date?

    var app: TrackedApp?

    var field: MetadataChangeField {
        get { MetadataChangeField(rawValue: fieldRaw) ?? .subtitle }
        set { fieldRaw = newValue.rawValue }
    }

    /// Whether this field is auto-detectable from iTunes data. False for
    /// subtitle and keywords - those need a manual "Mark as shipped" tap.
    var fieldIsAutoDetectable: Bool { field.isAutoDetectable }

    init(
        id: UUID = UUID(),
        field: MetadataChangeField,
        candidateText: String,
        targetKeywords: [String],
        baselineRanksJSON: Data,
        copiedAt: Date = .now,
        adoptedAt: Date? = nil,
        outcomeJSON: Data? = nil,
        dismissed: Bool = false,
        notifiedVerdictRaw: String? = nil,
        nudgedAt: Date? = nil,
        app: TrackedApp? = nil
    ) {
        self.id = id
        self.fieldRaw = field.rawValue
        self.candidateText = candidateText
        self.targetKeywords = targetKeywords.map { $0.lowercased() }
        self.baselineRanksJSON = baselineRanksJSON
        self.copiedAt = copiedAt
        self.adoptedAt = adoptedAt
        self.outcomeJSON = outcomeJSON
        self.dismissed = dismissed
        self.notifiedVerdictRaw = notifiedVerdictRaw
        self.nudgedAt = nudgedAt
        self.app = app
    }
}

enum MetadataChangeField: String, Codable, CaseIterable, Sendable {
    case title, subtitle, keywords, description

    var displayName: String {
        switch self {
        case .title: return "Title"
        case .subtitle: return "Subtitle"
        case .keywords: return "Keywords"
        case .description: return "Description"
        }
    }

    var isAutoDetectable: Bool {
        switch self {
        case .title, .description: return true
        case .subtitle, .keywords: return false
        }
    }
}

/// Encoded into `PendingMetadataChange.outcomeJSON`. Computed by OutcomeScorer
/// once a change has been adopted for ≥7 days. Verdict is based on average
/// delta across `targetKeywords` - negative delta = improved rank.
struct OutcomeReport: Codable, Sendable {
    enum Verdict: String, Codable, Sendable { case worked, inconclusive, regressed }

    /// Per-window snapshot. `avgDelta` is mean rank change across all target
    /// keywords (negative = improved). `keywordsImproved` counts how many target
    /// keywords moved up by at least 1 position.
    struct Window: Codable, Sendable {
        let days: Int
        let avgDelta: Double
        let keywordsImproved: Int
        let keywordsTotal: Int
    }

    let computedAt: Date
    let windows: [Window]
    /// Verdict picked from the latest available window (28 if available, else
    /// 14, else 7). Threshold: ≤ -3 → worked, ≥ +3 → regressed, else inconclusive.
    let verdict: Verdict
    /// Best single keyword/delta pair across the latest window - for the "Best:
    /// 'foo' +6" line in the wins ledger.
    let bestKeyword: String?
    let bestDelta: Int?
}
