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
public final class PendingMetadataChange {
    @Attribute(.unique) public var id: UUID
    /// One of: "title", "subtitle", "keywords", "description". Stored as String
    /// to mirror the SwiftData-friendly pattern used elsewhere (statusRaw etc.).
    public var fieldRaw: String
    public var candidateText: String
    /// Lowercased keywords this rewrite targets. Outcome is scored against these.
    public var targetKeywords: [String]
    /// Copy-time storefront and observed ranks. Unobserved keywords are omitted.
    public var baselineRanksJSON: Data
    public var copiedAt: Date
    public var adoptedAt: Date?
    /// JSON-encoded `OutcomeReport`. Populated once we have ≥7 days of post-
    /// adoption rank data.
    public var outcomeJSON: Data?
    /// User dismissed the wins-ledger row for this change.
    public var dismissed: Bool
    /// Last verdict we sent a push for. Prevents re-notifying on every sync
    /// once the verdict is established (or if it flips back briefly).
    public var notifiedVerdictRaw: String?
    /// Set once we've nudged the user about a non-auto-detectable rewrite
    /// (subtitle/keywords) that's been pending >7 days. One nudge per change.
    public var nudgedAt: Date?

    public var app: TrackedApp?

    public var field: MetadataChangeField {
        get { MetadataChangeField(rawValue: fieldRaw) ?? .subtitle }
        set { fieldRaw = newValue.rawValue }
    }

    /// Whether this field is auto-detectable from iTunes data. False for
    /// subtitle and keywords - those need a manual "Mark as shipped" tap.
    public var fieldIsAutoDetectable: Bool { field.isAutoDetectable }

    public init(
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

public enum MetadataChangeField: String, Codable, CaseIterable, Sendable {
    case title, subtitle, keywords, description

    public var displayName: String {
        switch self {
        case .title: return "Title"
        case .subtitle: return "Subtitle"
        case .keywords: return "Keywords"
        case .description: return "Description"
        }
    }

    public var isAutoDetectable: Bool {
        switch self {
        case .title, .description: return true
        case .subtitle, .keywords: return false
        }
    }
}

/// Encoded into `PendingMetadataChange.outcomeJSON`. Computed by OutcomeScorer
/// once a change has been adopted for ≥7 days. Verdict is based on average
/// delta across `targetKeywords` - negative delta = improved rank.
public struct OutcomeReport: Codable, Sendable {
    public init(
        computedAt: Date,
        windows: [Window],
        verdict: Verdict,
        bestKeyword: String?,
        bestDelta: Int?,
        storefront: String? = nil
    ) {
        self.computedAt = computedAt
        self.windows = windows
        self.verdict = verdict
        self.bestKeyword = bestKeyword
        self.bestDelta = bestDelta
        self.storefront = storefront
    }

    public enum Verdict: String, Codable, Sendable { case worked, inconclusive, regressed }

    /// Per-window snapshot. `avgDelta` is mean rank change across the target
    /// keywords that were actually observed near the window's end (negative =
    /// improved). `keywordsImproved` counts how many of those moved up by at
    /// least 1 position. `keywordsMeasured` says how many of `keywordsTotal`
    /// had a usable observation; nil on reports written before this field
    /// existed.
    public struct Window: Codable, Sendable {
        public init(
            days: Int,
            avgDelta: Double,
            keywordsImproved: Int,
            keywordsTotal: Int,
            keywordsMeasured: Int? = nil
        ) {
            self.days = days
            self.avgDelta = avgDelta
            self.keywordsImproved = keywordsImproved
            self.keywordsTotal = keywordsTotal
            self.keywordsMeasured = keywordsMeasured
        }

        public let days: Int
        public let avgDelta: Double
        public let keywordsImproved: Int
        public let keywordsTotal: Int
        public let keywordsMeasured: Int?
    }

    public let storefront: String?
    public let computedAt: Date
    public let windows: [Window]
    /// Verdict picked from the latest available window (28 if available, else
    /// 14, else 7). Threshold: ≤ -3 → worked, ≥ +3 → regressed, else inconclusive.
    public let verdict: Verdict
    /// Best single keyword/delta pair across the latest window - for the "Best:
    /// 'foo' +6" line in the wins ledger.
    public let bestKeyword: String?
    public let bestDelta: Int?
}

extension PendingMetadataChange {
    /// Old cached verdicts aren't safe to show before the first refresh.
    public var verifiedOutcome: OutcomeReport? {
        guard let outcomeJSON,
              let report = try? JSONDecoder().decode(OutcomeReport.self, from: outcomeJSON),
              let country = report.storefront, country == app?.country.lowercased() else { return nil }
        return report
    }
}
