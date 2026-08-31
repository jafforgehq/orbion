import Foundation
import SwiftData

public enum KeywordStatus: String, Codable, CaseIterable {
    case active
    case paused
    case deleted
}

@Model
public final class TrackedKeyword {
    @Attribute(.unique) public var id: UUID
    public var keyword: String
    public var country: String
    public var statusRaw: String
    public var addedManually: Bool
    public var notes: String?
    public var createdAt: Date
    public var updatedAt: Date

    public var app: TrackedApp?

    @Relationship(deleteRule: .cascade, inverse: \KeywordRanking.trackedKeyword)
    public var rankings: [KeywordRanking] = []

    /// Cascade: popularity samples have no meaning without their keyword, and
    /// nullify left permanently-orphaned rows behind on keyword deletion.
    /// (Unlike `rankings`, there is no second cascade path converging here.)
    @Relationship(deleteRule: .cascade, inverse: \KeywordPopularity.trackedKeyword)
    public var popularitySamples: [KeywordPopularity] = []

    @Relationship(deleteRule: .cascade, inverse: \CompetitorKeywordOverlap.trackedKeyword)
    public var overlaps: [CompetitorKeywordOverlap] = []

    public var status: KeywordStatus {
        get { KeywordStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    public init(
        id: UUID = UUID(),
        keyword: String,
        country: String,
        status: KeywordStatus = .active,
        addedManually: Bool = true,
        notes: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        app: TrackedApp? = nil
    ) {
        self.id = id
        self.keyword = keyword.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        self.country = country.lowercased()
        self.statusRaw = status.rawValue
        self.addedManually = addedManually
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.app = app
    }
}
