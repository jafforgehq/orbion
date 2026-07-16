import Foundation
import SwiftData

enum ReviewAccessError: Error, LocalizedError {
    case ownershipNotConfirmed
    case competitorReviewAnalysisUnavailable

    var errorDescription: String? {
        switch self {
        case .ownershipNotConfirmed:
            "Confirm that you own or manage this app before collecting or analyzing its written reviews."
        case .competitorReviewAnalysisUnavailable:
            "Orbion does not collect or analyze competitor review text."
        }
    }
}

@Model
final class Review {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var country: String
    var sourceReviewId: String
    var title: String?
    var body: String
    var rating: Int
    var authorName: String?
    var appVersion: String?
    var submittedAt: Date
    var fetchedAt: Date

    var app: TrackedApp?
    var competitor: Competitor?
    var theme: ReviewTheme?

    init(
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
