import Foundation
import SwiftData

@Model
final class SerpSnapshot {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var platform: String
    var resultLimit: Int
    var resultAppIds: [String]
    var resultHash: String
    var rawJSON: Data?
    var fetchedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \SerpResult.snapshot)
    var results: [SerpResult] = []

    init(
        id: UUID = UUID(),
        keyword: String,
        country: String,
        platform: String = "ios",
        resultLimit: Int = 200,
        resultAppIds: [String],
        resultHash: String,
        rawJSON: Data? = nil,
        fetchedAt: Date = .now
    ) {
        self.id = id
        self.keyword = keyword
        self.country = country
        self.platform = platform
        self.resultLimit = resultLimit
        self.resultAppIds = resultAppIds
        self.resultHash = resultHash
        self.rawJSON = rawJSON
        self.fetchedAt = fetchedAt
    }
}

@Model
final class SerpResult {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var position: Int
    var name: String?
    var developerName: String?
    var iconUrl: URL?
    var averageRating: Decimal?
    var ratingCount: Int?

    var snapshot: SerpSnapshot?

    init(
        id: UUID = UUID(),
        externalAppStoreId: String,
        position: Int,
        name: String? = nil,
        developerName: String? = nil,
        iconUrl: URL? = nil,
        averageRating: Decimal? = nil,
        ratingCount: Int? = nil,
        snapshot: SerpSnapshot? = nil
    ) {
        self.id = id
        self.externalAppStoreId = externalAppStoreId
        self.position = position
        self.name = name
        self.developerName = developerName
        self.iconUrl = iconUrl
        self.averageRating = averageRating
        self.ratingCount = ratingCount
        self.snapshot = snapshot
    }
}
