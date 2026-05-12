import Foundation
import SwiftData

@Model
final class KeywordResearchSnapshot {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var verdictRaw: String
    var verdictReason: String
    var resultJSON: Data
    var savedName: String?
    var pinned: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        keyword: String,
        country: String,
        verdictRaw: String,
        verdictReason: String,
        resultJSON: Data,
        savedName: String? = nil,
        pinned: Bool = false,
        createdAt: Date = .now
    ) {
        self.id = id
        self.keyword = keyword
        self.country = country
        self.verdictRaw = verdictRaw
        self.verdictReason = verdictReason
        self.resultJSON = resultJSON
        self.savedName = savedName
        self.pinned = pinned
        self.createdAt = createdAt
    }
}
