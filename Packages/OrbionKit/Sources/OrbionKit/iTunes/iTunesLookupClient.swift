//
//  iTunesLookupClient.swift
//  Orbion
//
//  Ported from src/lib/itunes/lookup.ts
//

import Foundation

public actor iTunesLookupClient {
    public static let shared = iTunesLookupClient()

    private let endpoint = URL(string: "https://itunes.apple.com/lookup")!
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Looks up an app by its App Store ID in the requested country.
    ///
    /// A listing that is unavailable in that storefront is intentionally not
    /// substituted with a US response. A fallback would make storefront
    /// comparisons look more complete than they are.
    /// Returns both the parsed `ItunesAppResult` and the raw payload so callers can persist `rawJSON`.
    public func lookup(appStoreId: String, country: String = "us") async throws -> (result: ItunesAppResult, raw: Data) {
        if let direct = try await fetch(id: appStoreId, country: country) { return direct }
        throw ItunesError.notFound(appStoreId: appStoreId, country: country)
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
            (data, response) = try await AppleRequestRetry.data(for: request, session: session)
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
