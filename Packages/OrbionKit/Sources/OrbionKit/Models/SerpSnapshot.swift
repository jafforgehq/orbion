import Foundation
import SwiftData

@Model
public final class SerpSnapshot {
    @Attribute(.unique) public var id: UUID
    public var keyword: String
    public var country: String
    public var platform: String
    public var resultLimit: Int
    public var resultAppIds: [String]
    public var resultHash: String
    public var rawJSON: Data?
    public var fetchedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \SerpResult.snapshot)
    public var results: [SerpResult] = []

    public init(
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
public final class SerpResult {
    @Attribute(.unique) public var id: UUID
    public var externalAppStoreId: String
    public var position: Int
    public var name: String?
    public var developerName: String?
    public var iconUrl: URL?
    public var averageRating: Decimal?
    public var ratingCount: Int?

    public var snapshot: SerpSnapshot?

    public init(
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
