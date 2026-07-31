import Foundation
import SwiftData

@Model
public final class KeywordRanking {
    @Attribute(.unique) public var id: UUID
    public var keyword: String
    public var country: String
    public var position: Int?
    public var isFound: Bool
    public var resultLimit: Int
    public var checkedAt: Date

    public var trackedKeyword: TrackedKeyword?
    public var app: TrackedApp?

    public init(
        id: UUID = UUID(),
        keyword: String,
        country: String,
        position: Int?,
        isFound: Bool,
        resultLimit: Int = 200,
        checkedAt: Date = .now,
        trackedKeyword: TrackedKeyword? = nil,
        app: TrackedApp? = nil
    ) {
        self.id = id
        self.keyword = keyword
        self.country = country
        self.position = position
        self.isFound = isFound
        self.resultLimit = resultLimit
        self.checkedAt = checkedAt
        self.trackedKeyword = trackedKeyword
        self.app = app
    }
}
