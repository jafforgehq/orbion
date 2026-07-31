//
//  iTunesSearchClient.swift
//  Orbion
//
//  Ported from src/lib/itunes/search.ts
//

import Foundation

public struct RankResult: Equatable, Sendable {
    public let position: Int?
    public let isFound: Bool
    public let resultLimit: Int
}

public actor iTunesSearchClient {
    public static let shared = iTunesSearchClient()

    private let endpoint = URL(string: "https://itunes.apple.com/search")!
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func search(term: String, country: String = "us", limit: Int = 200) async throws -> (results: [ItunesAppResult], raw: Data) {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "media", value: "software"),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(ItunesUserAgent.value, forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await AppleRequestRetry.data(for: request, session: session)
        } catch {
            throw ItunesError.network(underlying: error)
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ItunesError.http(status: http.statusCode, message: HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }

        do {
            let parsed = try JSONDecoder().decode(ItunesSearchResponse.self, from: data)
            return (parsed.results, data)
        } catch {
            throw ItunesError.decoding(underlying: error)
        }
    }

    /// Returns the 1-based rank of `targetAppStoreId` in `results`, or `nil` if not found.
    nonisolated static func findAppRank(in results: [ItunesAppResult], targetAppStoreId: String, resultLimit: Int = 200) -> RankResult {
        for (index, result) in results.enumerated() {
            if String(result.trackId) == targetAppStoreId {
                return RankResult(position: index + 1, isFound: true, resultLimit: resultLimit)
            }
        }
        return RankResult(position: nil, isFound: false, resultLimit: resultLimit)
    }
}
