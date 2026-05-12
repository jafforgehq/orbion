import Foundation
import SwiftData

enum KeywordStatus: String, Codable, CaseIterable {
    case active
    case paused
    case deleted
}

@Model
final class TrackedKeyword {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var statusRaw: String
    var addedManually: Bool
    var notes: String?
    var createdAt: Date
    var updatedAt: Date

    var app: TrackedApp?

    @Relationship(deleteRule: .cascade, inverse: \KeywordRanking.trackedKeyword)
    var rankings: [KeywordRanking] = []

    @Relationship(deleteRule: .nullify, inverse: \KeywordPopularity.trackedKeyword)
    var popularitySamples: [KeywordPopularity] = []

    @Relationship(deleteRule: .cascade, inverse: \CompetitorKeywordOverlap.trackedKeyword)
    var overlaps: [CompetitorKeywordOverlap] = []

    var status: KeywordStatus {
        get { KeywordStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    init(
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
