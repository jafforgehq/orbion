import Foundation
import SwiftData

public enum ReviewAccessError: Error, LocalizedError {
    case ownershipNotConfirmed
    case competitorReviewAnalysisUnavailable

    public var errorDescription: String? {
        switch self {
        case .ownershipNotConfirmed:
            "Confirm that you own or manage this app before collecting or analyzing its written reviews."
        case .competitorReviewAnalysisUnavailable:
            "Orbion does not collect or analyze competitor review text."
        }
    }
}

@Model
public final class Review {
    @Attribute(.unique) public var id: UUID
    public var externalAppStoreId: String
    public var country: String
    public var sourceReviewId: String
    public var title: String?
    public var body: String
    public var rating: Int
    public var authorName: String?
    public var appVersion: String?
    public var submittedAt: Date
    public var fetchedAt: Date

    public var app: TrackedApp?
    public var competitor: Competitor?
    public var theme: ReviewTheme?

    public init(
        id: UUID = UUID(),
        externalAppStoreId: String,
        country: String,
        sourceReviewId: String,
        title: String? = nil,
        body: String,
        rating: Int,
        authorName: String? = nil,
        appVersion: String? = nil,
        submittedAt: Date,
        fetchedAt: Date = .now,
        app: TrackedApp? = nil,
        competitor: Competitor? = nil,
        theme: ReviewTheme? = nil
    ) {
        self.id = id
        self.externalAppStoreId = externalAppStoreId
        self.country = country
        self.sourceReviewId = sourceReviewId
        self.title = title
        self.body = body
        self.rating = rating
        self.authorName = authorName
        self.appVersion = appVersion
        self.submittedAt = submittedAt
        self.fetchedAt = fetchedAt
        self.app = app
        self.competitor = competitor
        self.theme = theme
    }
}
