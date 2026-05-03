//
//  SearchAdsClient.swift
//  Orbion
//
//  High-level client for the Search Ads v5 API. Handles Bearer-token refresh
//  on 401 and adds the required X-AP-Context header.
//

import Foundation

actor SearchAdsClient {
    static let shared = SearchAdsClient()

    private let baseURL = URL(string: "https://api.searchads.apple.com/api/v5")!
    private let session: URLSession
    private let oauth = SearchAdsOAuthClient.shared

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - Public endpoints

    /// Lists ACLs (org memberships) for the credentials. Used during onboarding to
    /// verify the user can authenticate and to populate the Org ID picker.
    func acls(credentials: SearchAdsCredentialsBundle) async throws -> [SearchAdsACL] {
        let url = baseURL.appendingPathComponent("acls")
        let data = try await execute(.init(url: url, method: "GET", body: nil), credentials: credentials, includeOrgContext: false)
        return try decode(SearchAdsACLsResponse.self, from: data).data
    }

    func popularity(keywords: [PopularityKeyword], credentials: SearchAdsCredentialsBundle) async throws -> [PopularityRow] {
        let url = baseURL.appendingPathComponent("search-ads/keywords/popularity")
        let body = try JSONEncoder().encode(PopularityRequest(keywords: keywords))
        let data = try await execute(.init(url: url, method: "POST", body: body), credentials: credentials, includeOrgContext: true)
        return try decode(PopularityResponse.self, from: data).data
    }

    func recommendations(adamId: Int, countries: [String], credentials: SearchAdsCredentialsBundle) async throws -> [RecommendationRow] {
        let url = baseURL.appendingPathComponent("search-ads/keywords/recommendation")
        let body = try JSONEncoder().encode(RecommendationRequest(adamId: adamId, countryOrRegions: countries))
        let data = try await execute(.init(url: url, method: "POST", body: body), credentials: credentials, includeOrgContext: true)
        return try decode(RecommendationResponse.self, from: data).data
    }

    // MARK: - Internal HTTP

    private struct Endpoint {
        let url: URL
        let method: String
        let body: Data?
    }

    private func execute(_ endpoint: Endpoint, credentials: SearchAdsCredentialsBundle, includeOrgContext: Bool) async throws -> Data {
        var attempts = 0
        while true {
            attempts += 1
            let token = try await oauth.token(credentials: credentials)
            var request = URLRequest(url: endpoint.url)
            request.httpMethod = endpoint.method
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue(ItunesUserAgent.value, forHTTPHeaderField: "User-Agent")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let body = endpoint.body {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = body
            }
            if includeOrgContext {
                request.setValue("orgId=\(credentials.orgId)", forHTTPHeaderField: "X-AP-Context")
            }

            let (data, response): (Data, URLResponse)
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                throw SearchAdsError.network(underlying: error)
            }

            guard let http = response as? HTTPURLResponse else { return data }

            // 401 once → invalidate token and retry once (covers expired-token races).
            if http.statusCode == 401 && attempts == 1 {
                await oauth.invalidate()
                continue
            }
            if !(200..<300).contains(http.statusCode) {
                throw SearchAdsError.http(status: http.statusCode, body: String(data: data, encoding: .utf8) ?? "")
            }
            return data
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw SearchAdsError.decoding(underlying: error)
        }
    }
}
