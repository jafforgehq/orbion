import Foundation
import OSLog

public actor ASCClient {
    public static let shared = ASCClient()

    /// Cushion subtracted from the JWT's declared expiry when deciding whether
    /// to reuse the cached token; protects against clock skew between us and
    /// Apple's auth check.
    private static let tokenRefreshMargin: TimeInterval = 60

    private struct CachedToken {
        let token: String
        let expiresAt: Date
    }

    private let session: URLSession
    private let log = Logger(subsystem: "app.orbion", category: "asc")
    private let baseURL = URL(string: "https://api.appstoreconnect.apple.com")!
    private let decoder: JSONDecoder
    private var cached: CachedToken?

    public init(session: URLSession = .shared) {
        self.session = session
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
    }

    /// Drops the cached JWT. Call after disconnecting credentials.
    public func invalidateToken() { cached = nil }

    /// GET an endpoint with one bearer-auth retry on 401.
    public func get<D: Decodable, I: Decodable>(
        _ path: String,
        as type: ASCResponse<D, I>.Type
    ) async throws -> ASCResponse<D, I> {
        try await getInternal(path, as: type, retried: false)
    }

    private func getInternal<D: Decodable, I: Decodable>(
        _ path: String,
        as type: ASCResponse<D, I>.Type,
        retried: Bool
    ) async throws -> ASCResponse<D, I> {
        let token = try mintToken()

        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw ASCError.http(status: -1, message: "Invalid path: \(path)")
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            try await AppleRateLimiter.shared.acquire(.appStoreConnect)
            (data, response) = try await session.data(for: request)
        } catch {
            throw ASCError.network(underlying: error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ASCError.http(status: -1, message: "Unexpected response shape")
        }

        if http.statusCode == 401, !retried {
            cached = nil
            return try await getInternal(path, as: type, retried: true)
        }

        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            log.error("ASC \(http.statusCode) for \(path, privacy: .public): \(body, privacy: .public)")
            throw ASCError.http(status: http.statusCode, message: body)
        }

        do {
            return try decoder.decode(ASCResponse<D, I>.self, from: data)
        } catch {
            throw ASCError.decoding(underlying: error)
        }
    }

    /// Connect-time sanity check. Throws on any auth or network failure.
    public func verifyConnection() async throws {
        struct AppRef: Decodable { let id: String }
        _ = try await get("/v1/apps?limit=1", as: ASCResponse<[AppRef], ASCNoIncluded>.self)
    }

    /// Confirms that the connected App Store Connect account can access the
    /// app resource. A false result is not an ownership judgment; it only
    /// means this credential cannot verify the supplied App Store ID.
    public func canAccessApp(appStoreId: String) async -> Bool {
        struct AppRef: Decodable { let id: String }
        do {
            _ = try await get("/v1/apps/\(appStoreId)", as: ASCResponse<AppRef, ASCNoIncluded>.self)
            return true
        } catch {
            return false
        }
    }

    private func mintToken() throws -> String {
        if let cached, cached.expiresAt > Date().addingTimeInterval(Self.tokenRefreshMargin) {
            return cached.token
        }
        guard let credentials = ASCCredentials.load() else {
            throw ASCError.notConfigured
        }
        do {
            let now = Date()
            let token = try JWTSigner.sign(
                privateKeyPEM: credentials.privateKeyPEM,
                keyId: credentials.keyId,
                issuerId: credentials.issuerId,
                now: now
            )
            cached = CachedToken(
                token: token,
                expiresAt: now.addingTimeInterval(JWTSigner.defaultLifetime)
            )
            return token
        } catch {
            throw ASCError.jwt(underlying: error)
        }
    }
}
