//
//  iTunesLookupClient.swift
//  Orbion
//
//  Ported from src/lib/itunes/lookup.ts
//

import Foundation

actor iTunesLookupClient {
    static let shared = iTunesLookupClient()

    private let endpoint = URL(string: "https://itunes.apple.com/lookup")!
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Looks up an app by its App Store ID in the given country, with a fallback to `us` if empty.
    /// Returns both the parsed `ItunesAppResult` and the raw payload so callers can persist `rawJSON`.
    func lookup(appStoreId: String, country: String = "us") async throws -> (result: ItunesAppResult, raw: Data) {
        if let direct = try await fetch(id: appStoreId, country: country) {
            return direct
        }
        if country.lowercased() != "us" {
            if let fallback = try await fetch(id: appStoreId, country: "us") {
                return fallback
            }
        }
        throw ItunesError.notFound(appStoreId: appStoreId)
    }

    private func fetch(id: String, country: String) async throws -> (ItunesAppResult, Data)? {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "country", value: country),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(ItunesUserAgent.value, forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ItunesError.network(underlying: error)
        }

        if let http = response as? HTTPURLResponse {
            if http.statusCode == 404 { return nil }
            guard (200..<300).contains(http.statusCode) else {
                throw ItunesError.http(status: http.statusCode, message: HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
            }
        }

        let decoder = JSONDecoder()
        let parsed: ItunesLookupResponse
        do {
            parsed = try decoder.decode(ItunesLookupResponse.self, from: data)
        } catch {
            throw ItunesError.decoding(underlying: error)
        }

        guard parsed.resultCount > 0, let first = parsed.results.first else {
            return nil
        }
        return (first, data)
    }
}
