import Foundation
import SwiftData

@Model
public final class AppMetadataSnapshot {
    @Attribute(.unique) public var id: UUID
    public var externalAppStoreId: String
    public var platform: String
    public var country: String
    public var name: String?
    public var subtitle: String?
    public var appDescription: String?
    public var keywordsField: String?
    public var releaseNotes: String?
    public var version: String?
    public var iconUrl: URL?
    public var screenshotUrls: [URL]
    public var averageRating: Decimal?
    public var ratingCount: Int?
    public var price: Decimal?
    public var currency: String?
    public var rawJSON: Data?
    public var contentHash: String
    public var fetchedAt: Date

    public var app: TrackedApp?
    public var competitor: Competitor?

    public init(
        id: UUID = UUID(),
        externalAppStoreId: String,
        platform: String = "ios",
        country: String,
        name: String? = nil,
        subtitle: String? = nil,
        appDescription: String? = nil,
        keywordsField: String? = nil,
        releaseNotes: String? = nil,
        version: String? = nil,
        iconUrl: URL? = nil,
        screenshotUrls: [URL] = [],
        averageRating: Decimal? = nil,
        ratingCount: Int? = nil,
        price: Decimal? = nil,
        currency: String? = nil,
        rawJSON: Data? = nil,
        contentHash: String,
        fetchedAt: Date = .now,
        app: TrackedApp? = nil,
        competitor: Competitor? = nil
    ) {
        self.id = id
        self.externalAppStoreId = externalAppStoreId
        self.platform = platform
        self.country = country
        self.name = name
        self.subtitle = subtitle
        self.appDescription = appDescription
        self.keywordsField = keywordsField
        self.releaseNotes = releaseNotes
        self.version = version
        self.iconUrl = iconUrl
        self.screenshotUrls = screenshotUrls
        self.averageRating = averageRating
        self.ratingCount = ratingCount
        self.price = price
        self.currency = currency
        self.rawJSON = rawJSON
        self.contentHash = contentHash
        self.fetchedAt = fetchedAt
        self.app = app
        self.competitor = competitor
    }
}
