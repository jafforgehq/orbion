import Foundation
import SwiftData

public enum ReviewSentiment: String, Codable, CaseIterable {
    case complaint
    case praise
    case featureRequest = "feature_request"
}

@Model
public final class ReviewTheme {
    @Attribute(.unique) public var id: UUID
    public var label: String
    public var sentimentRaw: String
    public var sampleQuotes: [String]
    public var reviewCount: Int
    public var lastSeenAt: Date

    public var app: TrackedApp?
    public var competitor: Competitor?

    @Relationship(deleteRule: .nullify, inverse: \Review.theme)
    public var reviews: [Review] = []

    public var sentiment: ReviewSentiment {
        get { ReviewSentiment(rawValue: sentimentRaw) ?? .complaint }
        set { sentimentRaw = newValue.rawValue }
    }

    public init(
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
