import Foundation
import SwiftData

/// One autonomous Scout job.
///
/// Persisted rather than held in memory because a run takes minutes, spans
/// hundreds of throttled requests, and is normally started by an agent over MCP
/// that disconnects and asks for the result later. It must survive app restarts
/// and be resumable and cancellable.
@Model
public final class ScoutRun {
    @Attribute(.unique) public var id: UUID
    /// The seed keyword. Empty when the run started from a chart instead.
    public var seed: String
    public var homeCountry: String
    /// Storefronts included in the multi-market stage, comma separated.
    public var marketsRaw: String
    public var statusRaw: String
    public var stageRaw: String
    /// 0...1 for UI progress.
    public var progress: Double
    /// Requests actually issued, so cost is visible rather than guessed at.
    public var requestCount: Int
    public var startedAt: Date
    public var finishedAt: Date?
    public var errorMessage: String?
    /// Human-readable notes about anything skipped or degraded, so a truncated
    /// run never reads as a complete one.
    public var limitationsRaw: String

    @Relationship(deleteRule: .cascade, inverse: \ScoutFinding.run)
    public var findings: [ScoutFinding] = []

    public init(
        id: UUID = UUID(),
        seed: String,
        homeCountry: String,
        markets: [String],
        status: ScoutStatus = .running,
        stage: ScoutStage = .expanding,
        progress: Double = 0,
        requestCount: Int = 0,
        startedAt: Date = .now,
        finishedAt: Date? = nil,
        errorMessage: String? = nil,
        limitations: [String] = []
    ) {
        self.id = id
        self.seed = seed
        self.homeCountry = homeCountry
        self.marketsRaw = markets.joined(separator: ",")
        self.statusRaw = status.rawValue
        self.stageRaw = stage.rawValue
        self.progress = progress
        self.requestCount = requestCount
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.errorMessage = errorMessage
        self.limitationsRaw = limitations.joined(separator: "\n")
    }

    public var markets: [String] {
        marketsRaw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
    }

    public var status: ScoutStatus {
        get { ScoutStatus(rawValue: statusRaw) ?? .running }
        set { statusRaw = newValue.rawValue }
    }

    public var stage: ScoutStage {
        get { ScoutStage(rawValue: stageRaw) ?? .expanding }
        set { stageRaw = newValue.rawValue }
    }

    public var limitations: [String] {
        get { limitationsRaw.split(separator: "\n").map(String.init).filter { !$0.isEmpty } }
        set { limitationsRaw = newValue.joined(separator: "\n") }
    }

    public func note(limitation: String) {
        var current = limitations
        guard !current.contains(limitation) else { return }
        current.append(limitation)
        limitations = current
    }
}

public enum ScoutStatus: String, Codable, Sendable, CaseIterable {
    case running
    case completed
    case failed
    case cancelled
}

public enum ScoutStage: String, Codable, Sendable, CaseIterable {
    case expanding
    case triaging
    case deepening
    case mining
    case synthesizing
    case done

    public var displayName: String {
        switch self {
        case .expanding: return "Expanding keywords"
        case .triaging: return "Triaging candidates"
        case .deepening: return "Comparing markets"
        case .mining: return "Mining competitor reviews"
        case .synthesizing: return "Writing briefs"
        case .done: return "Done"
        }
    }

    /// Fraction of the run complete when this stage finishes. Weighted by the
    /// request count each stage issues, not by stage index.
    public var completionFraction: Double {
        switch self {
        case .expanding: return 0.05
        case .triaging: return 0.30
        case .deepening: return 0.75
        case .mining: return 0.92
        case .synthesizing: return 0.99
        case .done: return 1.0
        }
    }
}

/// One scored keyword opportunity within a run.
@Model
public final class ScoutFinding {
    @Attribute(.unique) public var id: UUID
    public var keyword: String
    /// Where this candidate came from: seed, Apple hint, or mined n-gram.
    public var sourceRaw: String
    public var homeCountry: String
    public var discoveryScore: Double
    public var verdictRaw: String
    public var verdictReason: String
    /// Best market found, which is often not the home market.
    public var bestCountry: String
    public var bestCountryScore: Double
    /// JSON: per-market DiscoveryScore + verdict, for the evidence table.
    public var marketBreakdownJSON: Data?
    /// JSON: complaint themes mined from incumbent reviews.
    public var complaintThemesJSON: Data?
    /// Narrative written by Foundation Models. Prose only — every number in the
    /// report comes from the stored fields above, never from the model.
    public var briefText: String?
    public var counterCaseText: String?
    public var aiProvider: String?
    public var createdAt: Date

    public var run: ScoutRun?

    public init(
        id: UUID = UUID(),
        keyword: String,
        source: KeywordCandidate.Source = .seed,
        homeCountry: String,
        discoveryScore: Double,
        verdictRaw: String,
        verdictReason: String,
        bestCountry: String,
        bestCountryScore: Double,
        marketBreakdownJSON: Data? = nil,
        complaintThemesJSON: Data? = nil,
        briefText: String? = nil,
        counterCaseText: String? = nil,
        aiProvider: String? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.keyword = keyword
        self.sourceRaw = source.rawValue
        self.homeCountry = homeCountry
        self.discoveryScore = discoveryScore
        self.verdictRaw = verdictRaw
        self.verdictReason = verdictReason
        self.bestCountry = bestCountry
        self.bestCountryScore = bestCountryScore
        self.marketBreakdownJSON = marketBreakdownJSON
        self.complaintThemesJSON = complaintThemesJSON
        self.briefText = briefText
        self.counterCaseText = counterCaseText
        self.aiProvider = aiProvider
        self.createdAt = createdAt
    }

    public var source: KeywordCandidate.Source {
        KeywordCandidate.Source(rawValue: sourceRaw) ?? .seed
    }

    public var verdict: ResearchVerdict {
        ResearchVerdict(rawValue: verdictRaw) ?? .workable
    }
}
