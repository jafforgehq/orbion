//
//  SearchAdsOAuthClient.swift
//  Orbion
//
//  Exchanges a signed JWT for a 1-hour Bearer token from Apple ID.
//  Caches the token in memory; refreshes when expired or on a 401 from the API.
//

import Foundation

actor SearchAdsOAuthClient {
    static let shared = SearchAdsOAuthClient()

    private let endpoint = URL(string: "https://appleid.apple.com/auth/oauth2/token")!
    private let session: URLSession

    private struct CachedToken {
        let value: String
        let expiresAt: Date
    }

    private var cache: CachedToken?

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Returns a valid Bearer token, refreshing if necessary.
    func token(credentials: SearchAdsCredentialsBundle) async throws -> String {
        if let cached = cache, cached.expiresAt > Date().addingTimeInterval(60) {
            return cached.value
        }
        let new = try await fetchFresh(credentials: credentials)
        cache = new
        return new.value
    }

    /// Force a refresh on the next call (e.g., after a 401).
    func invalidate() {
        cache = nil
    }

    private func fetchFresh(credentials: SearchAdsCredentialsBundle) async throws -> CachedToken {
        let jwt = try SearchAdsJWT.make(
            teamId: credentials.teamId,
            clientId: credentials.clientId,
            keyId: credentials.keyId,
            privateKeyPEM: credentials.privateKeyPEM
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(ItunesUserAgent.value, forHTTPHeaderField: "User-Agent")

        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "client_id", value: credentials.clientId),
            URLQueryItem(name: "client_secret", value: jwt),
            URLQueryItem(name: "grant_type", value: "client_credentials"),
            URLQueryItem(name: "scope", value: "searchadsorg"),
        ]
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SearchAdsError.network(underlying: error)
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw SearchAdsError.oauthFailed(status: http.statusCode, body: body)
        }

        let token: SearchAdsToken
        do {
            token = try JSONDecoder().decode(SearchAdsToken.self, from: data)
        } catch {
            throw SearchAdsError.decoding(underlying: error)
        }
        return CachedToken(
            value: token.accessToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(token.expiresIn))
        )
    }
}

/// In-memory bundle of everything needed to mint a token. Built by
/// `SearchAdsCredentials.bundle(in:)` from SwiftData + Keychain.
struct SearchAdsCredentialsBundle: Sendable {
    let orgId: String
    let clientId: String
    let teamId: String
    let keyId: String
    let privateKeyPEM: String
}
