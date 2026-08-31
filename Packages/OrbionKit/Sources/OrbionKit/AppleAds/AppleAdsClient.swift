//
//  AppleAdsClient.swift
//  OrbionKit
//
//  Client for the Apple Ads Platform API's Search Term Popularity insights
//  endpoint (api.ads.apple.com/v1).
//
//  Auth is the documented OAuth2 client-credentials flow: an ES256-signed
//  client secret (JWT) built from the user's own Apple Ads API credentials is
//  exchanged at appleid.apple.com for a one-hour bearer token. Insights calls
//  additionally carry `X-AP-Context: adAccountId=…`, discovered once via
//  `GET /v1/acls` and cached. No ad spend is required to call Insights.
//
//  Everything runs against the user's own free Apple Ads account with
//  credentials from the local Keychain - Orbion operates no server and holds
//  no shared account.
//

import Foundation
import OSLog

public actor AppleAdsClient {
    public static let shared = AppleAdsClient()

    /// Cushion subtracted from the token's declared expiry when deciding
    /// whether to reuse it; protects against clock skew.
    private static let tokenRefreshMargin: TimeInterval = 120

    /// The client secret only authenticates the token request, so a short
    /// lifetime is plenty (Apple allows up to 180 days).
    private static let clientSecretLifetime: TimeInterval = 3600

    /// The endpoint caps pageSize at 5000; ~15 genres × up to 500 terms per
    /// country means two pages cover a full storefront.
    private static let pageSize = 5000

    /// Hard cap on pagination loops per query - a runaway-response backstop.
    private static let maxPages = 5

    private struct CachedToken {
        let token: String
        let expiresAt: Date
    }

    private let session: URLSession
    private let log = Logger(subsystem: "app.orbion", category: "appleads")
    private let baseURL = URL(string: "https://api.ads.apple.com/v1")!
    private let tokenURL = URL(string: "https://appleid.apple.com/auth/oauth2/token")!
    private var cached: CachedToken?

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Drops the cached bearer token. Call after disconnecting credentials.
    public func invalidateToken() { cached = nil }

    // MARK: - Public surface

    /// Connect-time sanity check: authenticates, lists accessible ad accounts,
    /// caches the first one for insights calls. Returns the ad account's
    /// display name when Apple provides one.
    ///
    /// With `probeInsights` it also issues one minimal search-term popularity
    /// query - "Connected" must mean the endpoint the feature depends on
    /// actually answers, not merely that authentication succeeded.
    @discardableResult
    public func verifyConnection(probeInsights: Bool = true) async throws -> String {
        let acls = try await fetchAcls()
        guard let first = acls.first else { throw AppleAdsError.noAdAccount }
        AppleAdsCredentials.cacheAdAccountId(String(first.adAccount.id))
        if probeInsights, let window = AppleAdsMonthWindow.window(monthsBack: 1) {
            _ = try await popularityPage(
                country: "US", window: window, offset: 0, includeFields: true, pageSize: 1
            )
        }
        return first.adAccount.name ?? String(first.adAccount.id)
    }

    /// Fetches the storefront's popularity report and collapses it into a
    /// lookup table inside the actor, keeping the O(rows) work off the caller
    /// (the sync coordinator runs on the main actor).
    public func popularityTable(country: String) async throws -> AppleAdsPopularityTable {
        AppleAdsPopularityTable(rows: try await searchTermPopularity(country: country))
    }

    /// Apple's search-term popularity table for one storefront: every eligible
    /// term across all genres for the most recent complete month (falling back
    /// one month when the newer report hasn't been published yet). Terms
    /// outside Apple's coverage have no row - callers must treat absence as
    /// "below coverage", never as zero.
    public func searchTermPopularity(country: String) async throws -> [AppleAdsPopularityRow] {
        for monthsBack in 1...2 {
            guard let window = AppleAdsMonthWindow.window(monthsBack: monthsBack) else { continue }
            let rows = try await popularityRows(country: country, window: window)
            if !rows.isEmpty { return rows }
        }
        return []
    }

    // MARK: - Insights query

    private func popularityRows(
        country: String,
        window: (start: String, end: String)
    ) async throws -> [AppleAdsPopularityRow] {
        var all: [AppleAdsPopularityRow] = []
        var offset = 0
        for _ in 0..<Self.maxPages {
            let page = try await popularityPage(country: country, window: window, offset: offset, includeFields: true)
            all.append(contentsOf: page.rows)
            let total = page.pagination?.totalCount ?? all.count
            offset = all.count
            if all.count >= total || page.rows.isEmpty { break }
        }
        return all
    }

    private func popularityPage(
        country: String,
        window: (start: String, end: String),
        offset: Int,
        includeFields: Bool,
        pageSize: Int = AppleAdsClient.pageSize
    ) async throws -> AppleAdsPopularityResponse {
        let body = AppleAdsPopularityRequest(
            filters: [
                .init(field: "countryOrRegion", operator: "IN", value: [country.uppercased()])
            ],
            timeRange: .init(start: window.start, end: window.end, granularity: "MONTHLY"),
            pagination: .init(offset: offset, pageSize: pageSize),
            fields: includeFields
                ? ["rankInGenre", "searchPopularityInGenre", "searchPopularity1to100", "searchPopularity1to5"]
                : nil
        )

        do {
            return try await post(
                path: "insights/apps/search-term-popularity/query",
                body: body,
                as: AppleAdsPopularityResponse.self,
                requiresAdAccountContext: true
            )
        } catch AppleAdsError.http(let status, let message) where status == 400 && includeFields {
            // The metric-column selector is documented inconsistently; if this
            // server build rejects the `fields` property, ask again without it
            // and take whichever columns come back.
            log.info("Apple Ads rejected fields selector (\(message, privacy: .public)); retrying without it")
            return try await popularityPage(
                country: country, window: window, offset: offset,
                includeFields: false, pageSize: pageSize
            )
        }
    }

    // MARK: - ACLs

    private func fetchAcls() async throws -> [AppleAdsAcl] {
        let token = try await bearerToken()
        var request = URLRequest(url: baseURL.appendingPathComponent("acls"))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else {
            throw AppleAdsError.http(status: status, message: Self.trimmedBody(data))
        }
        do {
            let envelope = try JSONDecoder().decode(AppleAdsListEnvelope<AppleAdsAcl>.self, from: data)
            return envelope.data ?? []
        } catch {
            throw AppleAdsError.decoding(message: error.localizedDescription)
        }
    }

    // MARK: - Transport

    private func post<Body: Encodable, Response: Decodable>(
        path: String,
        body: Body,
        as type: Response.Type,
        requiresAdAccountContext: Bool,
        retriedAuth: Bool = false
    ) async throws -> Response {
        let token = try await bearerToken()
        guard let url = URL(string: "https://api.ads.apple.com/v1/\(path)") else {
            throw AppleAdsError.http(status: -1, message: "Invalid path: \(path)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if requiresAdAccountContext {
            let adAccountId = try await resolveAdAccountId()
            request.setValue("adAccountId=\(adAccountId)", forHTTPHeaderField: "X-AP-Context")
        }
        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw AppleAdsError.decoding(message: "Could not encode request: \(error.localizedDescription)")
        }

        let (data, status) = try await send(request)

        if status == 401, !retriedAuth {
            cached = nil
            return try await post(
                path: path,
                body: body,
                as: type,
                requiresAdAccountContext: requiresAdAccountContext,
                retriedAuth: true
            )
        }
        guard (200..<300).contains(status) else {
            let message = Self.trimmedBody(data)
            log.error("Apple Ads \(status) for \(path, privacy: .public): \(message, privacy: .public)")
            throw AppleAdsError.http(status: status, message: message)
        }
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw AppleAdsError.decoding(message: error.localizedDescription)
        }
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await AppleRequestRetry.data(for: request, session: session)
            guard let http = response as? HTTPURLResponse else {
                throw AppleAdsError.http(status: -1, message: "Unexpected response shape")
            }
            return (data, http.statusCode)
        } catch let error as AppleAdsError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AppleAdsError.network(message: error.localizedDescription)
        }
    }

    private func resolveAdAccountId() async throws -> String {
        if let cached = AppleAdsCredentials.cachedAdAccountId { return cached }
        let acls = try await fetchAcls()
        guard let first = acls.first else { throw AppleAdsError.noAdAccount }
        let id = String(first.adAccount.id)
        AppleAdsCredentials.cacheAdAccountId(id)
        return id
    }

    // MARK: - OAuth

    private func bearerToken() async throws -> String {
        if let cached, cached.expiresAt > Date().addingTimeInterval(Self.tokenRefreshMargin) {
            return cached.token
        }
        guard let credentials = AppleAdsCredentials.load() else {
            throw AppleAdsError.notConfigured
        }

        let secret: String
        do {
            secret = try Self.makeClientSecret(credentials: credentials)
        } catch {
            throw AppleAdsError.jwt(message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }

        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncoded([
            ("grant_type", "client_credentials"),
            ("client_id", credentials.clientId),
            ("client_secret", secret),
            ("scope", "searchadsorg"),
        ])

        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else {
            throw AppleAdsError.http(status: status, message: Self.trimmedBody(data))
        }

        struct TokenResponse: Decodable {
            let accessToken: String
            let expiresIn: Int?

            enum CodingKeys: String, CodingKey {
                case accessToken = "access_token"
                case expiresIn = "expires_in"
            }
        }
        let parsed: TokenResponse
        do {
            parsed = try JSONDecoder().decode(TokenResponse.self, from: data)
        } catch {
            throw AppleAdsError.decoding(message: "Token response: \(error.localizedDescription)")
        }
        let token = CachedToken(
            token: parsed.accessToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(parsed.expiresIn ?? 3600))
        )
        cached = token
        return token.token
    }

    /// The Apple Ads client secret: an ES256 JWT with `sub` = clientId,
    /// `iss` = teamId, `aud` = appleid.apple.com, signed by the user's
    /// uploaded key. Exposed for tests.
    public static func makeClientSecret(
        credentials: AppleAdsCredentials.Credentials,
        now: Date = .now
    ) throws -> String {
        try JWTSigner.signES256(
            privateKeyPEM: credentials.privateKeyPEM,
            header: ["alg": "ES256", "kid": credentials.keyId],
            payload: [
                "sub": credentials.clientId,
                "iss": credentials.teamId,
                "aud": "https://appleid.apple.com",
                "iat": Int(now.timeIntervalSince1970),
                "exp": Int(now.addingTimeInterval(clientSecretLifetime).timeIntervalSince1970),
            ]
        )
    }

    static func formEncoded(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = pairs
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
        return Data(body.utf8)
    }

    private static func trimmedBody(_ data: Data) -> String {
        let text = String(data: data, encoding: .utf8) ?? ""
        return String(text.prefix(600))
    }
}
