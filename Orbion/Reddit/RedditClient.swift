//
//  RedditClient.swift
//  Orbion
//
//  Read-only public Reddit JSON. No OAuth needed but Reddit is sensitive to
//  user agents — Orbion identifies itself clearly per Reddit's API rules.
//

import Foundation

actor RedditClient {
    static let shared = RedditClient()

    private let session: URLSession
    private let baseURL = URL(string: "https://www.reddit.com")!
    /// Per Reddit's rules, identify the app + maintainer in the User-Agent.
    private let userAgent = "macos:app.orbion:0.1 (by Orbion)"

    init(session: URLSession = .shared) {
        self.session = session
    }

    enum RedditError: Error, LocalizedError {
        case http(status: Int)
        case decoding(underlying: Error)
        case network(underlying: Error)
        case rateLimited

        var errorDescription: String? {
            switch self {
            case .http(let status): return "Reddit returned HTTP \(status)."
            case .decoding(let e): return "Reddit response decode failed: \(e.localizedDescription)"
            case .network(let e): return "Network error: \(e.localizedDescription)"
            case .rateLimited: return "Reddit rate-limited the request."
            }
        }
    }

    /// Returns the number of search results for `query` posted within the last
    /// `windowDays` days. Capped at 100 (Reddit's max per search call).
    func searchCount(query: String, windowDays: Int = 90) async throws -> Int {
        var components = URLComponents(url: baseURL.appendingPathComponent("search.json"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "sort", value: "new"),
            URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "t", value: timeFilter(for: windowDays)),
            URLQueryItem(name: "type", value: "link"),
            URLQueryItem(name: "include_over_18", value: "off"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw RedditError.network(underlying: error)
        }

        if let http = response as? HTTPURLResponse {
            if http.statusCode == 429 { throw RedditError.rateLimited }
            guard (200..<300).contains(http.statusCode) else {
                throw RedditError.http(status: http.statusCode)
            }
        }

        let parsed: Listing
        do {
            parsed = try JSONDecoder().decode(Listing.self, from: data)
        } catch {
            throw RedditError.decoding(underlying: error)
        }

        let cutoff = Date().addingTimeInterval(-Double(windowDays) * 86_400)
        let count = parsed.data.children.filter { child in
            Date(timeIntervalSince1970: child.data.createdUtc) >= cutoff
        }.count
        return count
    }

    private func timeFilter(for days: Int) -> String {
        switch days {
        case ..<2: return "day"
        case ..<8: return "week"
        case ..<32: return "month"
        case ..<366: return "year"
        default: return "all"
        }
    }

    // MARK: - Reddit JSON shapes

    private struct Listing: Decodable {
        let data: ListingData
    }
    private struct ListingData: Decodable {
        let children: [Child]
    }
    private struct Child: Decodable {
        let data: ChildData
    }
    private struct ChildData: Decodable {
        let createdUtc: Double

        enum CodingKeys: String, CodingKey {
            case createdUtc = "created_utc"
        }
    }
}
