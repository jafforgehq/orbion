import Foundation
import SwiftData

@Model
public final class KeywordResearchSnapshot {
    @Attribute(.unique) public var id: UUID
    public var keyword: String
    public var country: String
    public var verdictRaw: String
    public var verdictReason: String
    public var resultJSON: Data
    public var savedName: String?
    public var pinned: Bool
    public var createdAt: Date

    public init(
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
