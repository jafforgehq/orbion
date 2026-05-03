//
//  MetadataDiffer.swift
//  Orbion
//
//  Ported from src/lib/diff/metadata.ts
//

import Foundation

struct NormalizedMetadata: Equatable, Sendable {
    let name: String?
    let appDescription: String?
    let releaseNotes: String?
    let version: String?
    let iconUrl: URL?
    let screenshotUrls: [URL]
    let averageRating: Double?
    let ratingCount: Int?
    let price: Double?
    let currency: String?
}

enum MetadataChangeType: String, Sendable {
    case name
    case description
    case releaseNotes = "release_notes"
    case version
    case icon
    case screenshots
    case ratingCount = "rating_count"
    case ratingAverage = "rating_average"
    case price
}

struct MetadataChange: Identifiable, Sendable {
    let id = UUID()
    let field: MetadataChangeType
    let beforeText: String
    let afterText: String
}

enum MetadataDiffer {
    static func normalize(_ result: ItunesAppResult) -> NormalizedMetadata {
        let screenshots = (result.screenshotUrls ?? []) + (result.ipadScreenshotUrls ?? [])
        return NormalizedMetadata(
            name: result.trackName,
            appDescription: result.description,
            releaseNotes: result.releaseNotes,
            version: result.version,
            iconUrl: URL(string: result.artworkUrl512 ?? result.artworkUrl100 ?? result.artworkUrl60 ?? ""),
            screenshotUrls: screenshots.compactMap(URL.init(string:)),
            averageRating: result.averageUserRating,
            ratingCount: result.userRatingCount,
            price: result.price,
            currency: result.currency
        )
    }

    /// Stable hash that excludes rating count/avg (those tick every day and would
    /// trigger spurious "changed" events).
    static func contentHash(_ meta: NormalizedMetadata) -> String {
        var parts: [String] = []
        parts.append(meta.name ?? "")
        parts.append(meta.appDescription ?? "")
        parts.append(meta.releaseNotes ?? "")
        parts.append(meta.version ?? "")
        parts.append(meta.iconUrl?.absoluteString ?? "")
        parts.append(meta.screenshotUrls.map(\.absoluteString).joined(separator: ","))
        parts.append(meta.price.map { String($0) } ?? "")
        parts.append(meta.currency ?? "")
        return Hashing.sha256(parts.joined(separator: "\n"))
    }

    static func detectChanges(previous: NormalizedMetadata?, next: NormalizedMetadata) -> [MetadataChange] {
        guard let previous else { return [] }
        var out: [MetadataChange] = []

        if previous.name != next.name {
            out.append(.init(field: .name, beforeText: previous.name ?? "", afterText: next.name ?? ""))
        }
        if previous.appDescription != next.appDescription {
            out.append(.init(field: .description, beforeText: previous.appDescription ?? "", afterText: next.appDescription ?? ""))
        }
        if previous.releaseNotes != next.releaseNotes {
            out.append(.init(field: .releaseNotes, beforeText: previous.releaseNotes ?? "", afterText: next.releaseNotes ?? ""))
        }
        if previous.version != next.version {
            out.append(.init(field: .version, beforeText: previous.version ?? "", afterText: next.version ?? ""))
        }
        if previous.iconUrl != next.iconUrl {
            out.append(.init(field: .icon, beforeText: previous.iconUrl?.absoluteString ?? "", afterText: next.iconUrl?.absoluteString ?? ""))
        }
        if previous.screenshotUrls != next.screenshotUrls {
            out.append(.init(
                field: .screenshots,
                beforeText: previous.screenshotUrls.map(\.absoluteString).joined(separator: "\n"),
                afterText: next.screenshotUrls.map(\.absoluteString).joined(separator: "\n")))
        }
        if previous.price != next.price {
            out.append(.init(field: .price,
                             beforeText: previous.price.map { String($0) } ?? "",
                             afterText: next.price.map { String($0) } ?? ""))
        }
        return out
    }
}
