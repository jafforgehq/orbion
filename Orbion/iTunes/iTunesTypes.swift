//
//  iTunesTypes.swift
//  Orbion
//

import Foundation

/// One result row from iTunes lookup or search.
/// All fields except `trackId` and `trackName` are optional because the API
/// genuinely omits them for some apps. `rawJSON` preserves the unparsed payload.
struct ItunesAppResult: Codable, Sendable, Hashable {
    let trackId: Int
    let bundleId: String?
    let trackName: String
    let artistName: String?
    let artistId: Int?
    let trackViewUrl: String?
    let artworkUrl60: String?
    let artworkUrl100: String?
    let artworkUrl512: String?
    let primaryGenreName: String?
    let genres: [String]?
    let price: Double?
    let currency: String?
    let averageUserRating: Double?
    let userRatingCount: Int?
    let version: String?
    let releaseNotes: String?
    let description: String?
    let screenshotUrls: [String]?
    let ipadScreenshotUrls: [String]?
    let supportedDevices: [String]?
    let releaseDate: String?
    let currentVersionReleaseDate: String?
}

struct ItunesLookupResponse: Codable, Sendable {
    let resultCount: Int
    let results: [ItunesAppResult]
}

struct ItunesSearchResponse: Codable, Sendable {
    let resultCount: Int
    let results: [ItunesAppResult]
}

/// Errors raised by the iTunes clients. Surface these to the user via a
/// localized message rather than as a bare `Error.localizedDescription`.
enum ItunesError: Error, LocalizedError {
    case notFound(appStoreId: String)
    case invalidInput(String)
    case http(status: Int, message: String)
    case decoding(underlying: Error)
    case network(underlying: Error)

    var errorDescription: String? {
        switch self {
        case .notFound(let id):
            return "App \(id) was not found in iTunes."
        case .invalidInput(let m):
            return m
        case .http(let s, let m):
            return "iTunes returned HTTP \(s): \(m)"
        case .decoding(let e):
            return "Could not decode iTunes response: \(e.localizedDescription)"
        case .network(let e):
            return "Network error: \(e.localizedDescription)"
        }
    }
}

/// Shared user-agent for all calls to itunes.apple.com.
enum ItunesUserAgent {
    static let value = "Orbion/0.1 (+https://orbion.app)"
}
