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
    case notFound(appStoreId: String, country: String)
    case invalidInput(String)
    case http(status: Int, message: String)
    case decoding(underlying: Error)
    case network(underlying: Error)

    var errorDescription: String? {
        switch self {
        case .notFound(let id, let country):
            return "App \(id) is not available in the \(country.uppercased()) App Store storefront."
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

/// Retries transient Apple endpoint failures with a small bounded exponential
/// backoff. Callers still receive the final HTTP response so they can preserve
/// endpoint-specific behavior such as Lookup's 404 handling.
enum AppleRequestRetry {
    static let maximumRetries = 2

    static func data(for request: URLRequest, session: URLSession) async throws -> (Data, URLResponse) {
        var attempt = 0

        while true {
            do {
                let output = try await session.data(for: request)
                if shouldRetry(response: output.1), attempt < maximumRetries {
                    try await pause(after: attempt)
                    attempt += 1
                    continue
                }
                return output
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch {
                guard attempt < maximumRetries else { throw error }
                try await pause(after: attempt)
                attempt += 1
            }
        }
    }

    static func shouldRetry(statusCode: Int) -> Bool {
        statusCode == 429 || (500...599).contains(statusCode)
    }

    private static func shouldRetry(response: URLResponse) -> Bool {
        guard let http = response as? HTTPURLResponse else { return false }
        return shouldRetry(statusCode: http.statusCode)
    }

    private static func pause(after attempt: Int) async throws {
        // 0.4 s, then 0.8 s. Keeping this short avoids making a manual sync
        // appear hung while still avoiding an immediate retry burst.
        let nanoseconds = UInt64(400_000_000 * (1 << attempt))
        try await Task.sleep(nanoseconds: nanoseconds)
    }
}

/// Shared user-agent for all calls to itunes.apple.com.
enum ItunesUserAgent {
    static let value = "Orbion/0.1 (+https://orbion.app)"
}
