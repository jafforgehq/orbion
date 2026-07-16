import Foundation
import SwiftData

enum AppleChartKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case topFree = "top-free"
    case topPaid = "top-paid"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .topFree: "Top Free Apps"
        case .topPaid: "Top Paid Apps"
        }
    }
}

@Model
final class AppleChartSnapshot {
    @Attribute(.unique) var id: UUID
    var country: String
    var chartKindRaw: String
    var sourceURL: URL
    var feedUpdatedAt: Date?
    var fetchedAt: Date
    var rawJSON: Data?

    @Relationship(deleteRule: .cascade, inverse: \AppleChartEntry.snapshot)
    var entries: [AppleChartEntry] = []

    var chartKind: AppleChartKind {
        get { AppleChartKind(rawValue: chartKindRaw) ?? .topFree }
        set { chartKindRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        country: String,
        chartKind: AppleChartKind,
        sourceURL: URL,
        feedUpdatedAt: Date? = nil,
        fetchedAt: Date = .now,
        rawJSON: Data? = nil
    ) {
        self.id = id
        self.country = country.lowercased()
        self.chartKindRaw = chartKind.rawValue
        self.sourceURL = sourceURL
        self.feedUpdatedAt = feedUpdatedAt
        self.fetchedAt = fetchedAt
        self.rawJSON = rawJSON
    }
}

@Model
final class AppleChartEntry {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var position: Int
    var name: String
    var developerName: String?
    var artworkURL: URL?
    var appStoreURL: URL?
    var releaseDate: Date?

    var snapshot: AppleChartSnapshot?

    init(
        id: UUID = UUID(),
        externalAppStoreId: String,
        position: Int,
        name: String,
        developerName: String? = nil,
        artworkURL: URL? = nil,
        appStoreURL: URL? = nil,
        releaseDate: Date? = nil,
        snapshot: AppleChartSnapshot? = nil
    ) {
        self.id = id
        self.externalAppStoreId = externalAppStoreId
        self.position = position
        self.name = name
        self.developerName = developerName
        self.artworkURL = artworkURL
        self.appStoreURL = appStoreURL
        self.releaseDate = releaseDate
        self.snapshot = snapshot
    }
}
