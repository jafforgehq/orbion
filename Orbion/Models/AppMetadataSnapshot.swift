import Foundation
import SwiftData

@Model
final class AppMetadataSnapshot {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var platform: String
    var country: String
    var name: String?
    var subtitle: String?
    var appDescription: String?
    var keywordsField: String?
    var releaseNotes: String?
    var version: String?
    var iconUrl: URL?
    var screenshotUrls: [URL]
    var averageRating: Decimal?
    var ratingCount: Int?
    var price: Decimal?
    var currency: String?
    var rawJSON: Data?
    var contentHash: String
    var fetchedAt: Date

    var app: TrackedApp?
    var competitor: Competitor?

    init(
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
