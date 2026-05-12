import Foundation
import SwiftData

@Model
final class KeywordRanking {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var position: Int?
    var isFound: Bool
    var resultLimit: Int
    var checkedAt: Date

    var trackedKeyword: TrackedKeyword?
    var app: TrackedApp?

    init(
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
