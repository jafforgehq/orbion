import Foundation
import SwiftData

public enum AppleChartKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case topFree = "top-free"
    case topPaid = "top-paid"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .topFree: "Top Free Apps"
        case .topPaid: "Top Paid Apps"
        }
    }
}

@Model
public final class AppleChartSnapshot {
    @Attribute(.unique) public var id: UUID
    public var country: String
    public var chartKindRaw: String
    public var sourceURL: URL
    public var feedUpdatedAt: Date?
    public var fetchedAt: Date
    public var rawJSON: Data?

    @Relationship(deleteRule: .cascade, inverse: \AppleChartEntry.snapshot)
    public var entries: [AppleChartEntry] = []

    public var chartKind: AppleChartKind {
        get { AppleChartKind(rawValue: chartKindRaw) ?? .topFree }
        set { chartKindRaw = newValue.rawValue }
    }

    public init(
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
public final class AppleChartEntry {
    @Attribute(.unique) public var id: UUID
    public var externalAppStoreId: String
    public var position: Int
    public var name: String
    public var developerName: String?
    public var artworkURL: URL?
    public var appStoreURL: URL?
    public var releaseDate: Date?

    public var snapshot: AppleChartSnapshot?

    public init(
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
