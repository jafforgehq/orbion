import Foundation
import SwiftData

enum ReviewSentiment: String, Codable, CaseIterable {
    case complaint
    case praise
    case featureRequest = "feature_request"
}

@Model
final class ReviewTheme {
    @Attribute(.unique) var id: UUID
    var label: String
    var sentimentRaw: String
    var sampleQuotes: [String]
    var reviewCount: Int
    var lastSeenAt: Date

    var app: TrackedApp?
    var competitor: Competitor?

    @Relationship(deleteRule: .nullify, inverse: \Review.theme)
    var reviews: [Review] = []

    var sentiment: ReviewSentiment {
        get { ReviewSentiment(rawValue: sentimentRaw) ?? .complaint }
        set { sentimentRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        label: String,
        sentiment: ReviewSentiment,
        sampleQuotes: [String] = [],
        reviewCount: Int = 0,
        lastSeenAt: Date = .now,
        app: TrackedApp? = nil,
        competitor: Competitor? = nil
    ) {
        self.id = id
        self.label = label
        self.sentimentRaw = sentiment.rawValue
        self.sampleQuotes = sampleQuotes
        self.reviewCount = reviewCount
        self.lastSeenAt = lastSeenAt
        self.app = app
        self.competitor = competitor
    }
}
