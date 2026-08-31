//
//  AppleAdsClientTests.swift
//  OrbionKitTests
//
//  Covers the Apple Ads client-secret JWT, the popularity request/response
//  wire shapes, the popularity lookup table, month-window math, and rate
//  limiter routing. No network involved.
//

import Foundation
import Testing
import CryptoKit
@testable import OrbionKit

@Suite("Apple Ads client secret")
struct AppleAdsClientSecretTests {
    private static func makeTestKeyPEM() -> String {
        P256.Signing.PrivateKey().pemRepresentation
    }

    @Test func clientSecretCarriesDocumentedClaims() throws {
        let pem = Self.makeTestKeyPEM()
        let creds = AppleAdsCredentials.Credentials(
            clientId: "SEARCHADS.client-1234",
            teamId: "SEARCHADS.team-5678",
            keyId: "key-abcd",
            privateKeyPEM: pem
        )
        let now = Date(timeIntervalSince1970: 1_756_600_000)
        let jwt = try AppleAdsClient.makeClientSecret(credentials: creds, now: now)

        let decoded = try #require(JWTSigner.decodeUnverified(jwt))
        #expect(decoded.header["alg"] as? String == "ES256")
        #expect(decoded.header["kid"] as? String == "key-abcd")
        #expect(decoded.payload["sub"] as? String == "SEARCHADS.client-1234")
        #expect(decoded.payload["iss"] as? String == "SEARCHADS.team-5678")
        #expect(decoded.payload["aud"] as? String == "https://appleid.apple.com")

        let iat = try #require(decoded.payload["iat"] as? Int)
        let exp = try #require(decoded.payload["exp"] as? Int)
        #expect(iat == 1_756_600_000)
        #expect(exp > iat)
        // Apple caps client-secret lifetime at 180 days.
        #expect(exp - iat <= 180 * 24 * 3600)
    }

    @Test func clientSecretSignatureVerifiesAgainstPublicKey() throws {
        let key = P256.Signing.PrivateKey()
        let creds = AppleAdsCredentials.Credentials(
            clientId: "c", teamId: "t", keyId: "k",
            privateKeyPEM: key.pemRepresentation
        )
        let jwt = try AppleAdsClient.makeClientSecret(credentials: creds)
        let parts = jwt.split(separator: ".")
        #expect(parts.count == 3)

        func b64urlDecode(_ s: Substring) -> Data? {
            var str = s.replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            str += String(repeating: "=", count: (4 - str.count % 4) % 4)
            return Data(base64Encoded: str)
        }
        let signingInput = Data("\(parts[0]).\(parts[1])".utf8)
        let rawSig = try #require(b64urlDecode(parts[2]))
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: rawSig)
        #expect(key.publicKey.isValidSignature(signature, for: signingInput))
    }

    @Test func invalidKeyThrowsJWTError() {
        let creds = AppleAdsCredentials.Credentials(
            clientId: "c", teamId: "t", keyId: "k",
            privateKeyPEM: "not a key"
        )
        #expect(throws: (any Error).self) {
            _ = try AppleAdsClient.makeClientSecret(credentials: creds)
        }
    }

    @Test func tokenFormBodyIsPercentEncoded() {
        let data = AppleAdsClient.formEncoded([
            ("grant_type", "client_credentials"),
            ("client_secret", "abc+/=Ω"),
        ])
        let body = String(decoding: data, as: UTF8.self)
        #expect(body.contains("grant_type=client_credentials"))
        #expect(!body.contains("+/="))
        #expect(body.contains("client_secret=abc%2B%2F%3D%CE%A9"))
    }
}

@Suite("Apple Ads popularity wire shapes")
struct AppleAdsPopularityWireTests {
    @Test func requestEncodesDocumentedShape() throws {
        let request = AppleAdsPopularityRequest(
            filters: [.init(field: "countryOrRegion", operator: "IN", value: ["US"])],
            timeRange: .init(start: "2026-07-01", end: "2026-07-31", granularity: "MONTHLY"),
            pagination: .init(offset: 0, pageSize: 5000),
            fields: ["rankInGenre", "searchPopularity1to100"]
        )
        let data = try JSONEncoder().encode(request)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        let filters = try #require(json["filters"] as? [[String: Any]])
        #expect(filters.first?["field"] as? String == "countryOrRegion")
        #expect(filters.first?["operator"] as? String == "IN")
        #expect(filters.first?["value"] as? [String] == ["US"])

        let timeRange = try #require(json["timeRange"] as? [String: Any])
        #expect(timeRange["start"] as? String == "2026-07-01")
        #expect(timeRange["end"] as? String == "2026-07-31")
        #expect(timeRange["granularity"] as? String == "MONTHLY")

        let pagination = try #require(json["pagination"] as? [String: Any])
        #expect(pagination["pageSize"] as? Int == 5000)
        #expect((json["fields"] as? [String])?.contains("searchPopularity1to100") == true)
    }

    @Test func requestOmitsFieldsWhenNil() throws {
        let request = AppleAdsPopularityRequest(
            filters: [],
            timeRange: .init(start: "2026-07-01", end: "2026-07-31"),
            pagination: .init(offset: 0, pageSize: 100),
            fields: nil
        )
        let data = try JSONEncoder().encode(request)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["fields"] == nil)
    }

    @Test func responseDecodesRowsWithAndWithoutMetrics() throws {
        let payload = """
        {
          "result": {
            "rows": [
              {
                "month": "2026-07",
                "countryOrRegion": "US",
                "genre": "PRODUCTIVITY_UTILITIES",
                "searchTerm": "habit tracker",
                "rankInGenre": 12,
                "searchPopularityInGenre": 88,
                "searchPopularity1to100": 64,
                "searchPopularity1to5": 4
              },
              {
                "month": "2026-07",
                "countryOrRegion": "US",
                "genre": "HEALTH_FITNESS",
                "searchTerm": "sleep sounds"
              }
            ]
          },
          "pagination": { "offset": 0, "pageSize": 5000, "totalCount": 2 }
        }
        """
        let response = try JSONDecoder().decode(
            AppleAdsPopularityResponse.self,
            from: Data(payload.utf8)
        )
        #expect(response.rows.count == 2)
        #expect(response.pagination?.totalCount == 2)

        let full = response.rows[0]
        #expect(full.searchTerm == "habit tracker")
        #expect(full.searchPopularity1to100 == 64)
        #expect(full.rankInGenre == 12)

        let dimensionOnly = response.rows[1]
        #expect(dimensionOnly.searchTerm == "sleep sounds")
        #expect(dimensionOnly.searchPopularity1to100 == nil)
    }

    @Test func aclsEnvelopeDecodes() throws {
        let payload = """
        { "data": [ { "adAccount": { "id": 987654, "name": "My Account", "orgId": 42 }, "roles": ["API Read Only"] } ] }
        """
        let envelope = try JSONDecoder().decode(
            AppleAdsListEnvelope<AppleAdsAcl>.self,
            from: Data(payload.utf8)
        )
        #expect(envelope.data?.count == 1)
        #expect(envelope.data?.first?.adAccount.id == 987654)
        #expect(envelope.data?.first?.roles == ["API Read Only"])
    }
}

@Suite("Apple Ads popularity table")
struct AppleAdsPopularityTableTests {
    @Test func collapsesDuplicateTermsAcrossGenres() {
        let rows = [
            AppleAdsPopularityRow(
                month: "2026-07", countryOrRegion: "US", genre: "PRODUCTIVITY_UTILITIES",
                searchTerm: "Habit Tracker", rankInGenre: 40, searchPopularity1to100: 64
            ),
            AppleAdsPopularityRow(
                month: "2026-07", countryOrRegion: "US", genre: "HEALTH_FITNESS",
                searchTerm: "habit tracker", rankInGenre: 7, searchPopularity1to100: 64
            ),
        ]
        let table = AppleAdsPopularityTable(rows: rows)
        #expect(table.count == 1)
        let entry = table.entry(forKeyword: "habit tracker")
        #expect(entry?.searchPopularity1to100 == 64)
        #expect(entry?.bestRankInGenre == 7)
        #expect(entry?.bestGenre == "HEALTH_FITNESS")
    }

    @Test func skipsRowsWithoutOverallScore() {
        let rows = [
            AppleAdsPopularityRow(countryOrRegion: "US", genre: "GAMES", searchTerm: "no metrics here")
        ]
        let table = AppleAdsPopularityTable(rows: rows)
        #expect(table.isEmpty)
        #expect(table.entry(forKeyword: "no metrics here") == nil)
    }

    @Test func lookupNormalizesLikeTrackedKeyword() {
        let rows = [
            AppleAdsPopularityRow(
                countryOrRegion: "US", genre: "GAMES",
                searchTerm: "  Idle   RPG ", searchPopularity1to100: 51
            )
        ]
        let table = AppleAdsPopularityTable(rows: rows)
        #expect(table.entry(forKeyword: "idle rpg")?.searchPopularity1to100 == 51)
        #expect(table.entry(forKeyword: "IDLE RPG")?.searchPopularity1to100 == 51)
        #expect(table.entry(forKeyword: "idlerpg") == nil)
    }

    @Test func absenceMeansBelowCoverageNotZero() {
        let table = AppleAdsPopularityTable(rows: [])
        #expect(table.entry(forKeyword: "anything") == nil)
    }
}

@Suite("Apple Ads month window")
struct AppleAdsMonthWindowTests {
    private func date(_ iso: String) -> Date {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: iso)!
    }

    @Test func lastCompleteMonthFromMidMonth() throws {
        let window = try #require(AppleAdsMonthWindow.window(monthsBack: 1, now: date("2026-08-31T12:00:00Z")))
        #expect(window.start == "2026-07-01")
        #expect(window.end == "2026-07-31")
    }

    @Test func crossesYearBoundary() throws {
        let window = try #require(AppleAdsMonthWindow.window(monthsBack: 1, now: date("2026-01-05T00:00:00Z")))
        #expect(window.start == "2025-12-01")
        #expect(window.end == "2025-12-31")
    }

    @Test func fallbackMonthIsOneEarlier() throws {
        let window = try #require(AppleAdsMonthWindow.window(monthsBack: 2, now: date("2026-08-15T00:00:00Z")))
        #expect(window.start == "2026-06-01")
        #expect(window.end == "2026-06-30")
    }

    @Test func handlesFebruaryLengths() throws {
        let window = try #require(AppleAdsMonthWindow.window(monthsBack: 1, now: date("2024-03-10T00:00:00Z")))
        #expect(window.start == "2024-02-01")
        #expect(window.end == "2024-02-29")
    }
}

@Suite("Apple Ads rate limiting")
struct AppleAdsRateLimiterRoutingTests {
    @Test func adsHostsRouteToAdsBucket() {
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://api.ads.apple.com/v1/insights/apps/search-term-popularity/query")
        ) == .adsApi)
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://appleid.apple.com/auth/oauth2/token")
        ) == .adsApi)
    }

    @Test func existingRoutingIsUnchanged() {
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://itunes.apple.com/search?term=x")
        ) == .search)
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://api.appstoreconnect.apple.com/v1/apps")
        ) == .appStoreConnect)
    }
}
