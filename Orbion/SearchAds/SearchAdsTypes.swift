//
//  SearchAdsTypes.swift
//  Orbion
//

import Foundation

/// Errors surfaced by the Apple Search Ads client. Distinguish "not configured"
/// (user hasn't connected) from "auth failed" (credentials are wrong/expired)
/// from "transport" (network/HTTP) so the UI can react appropriately.
enum SearchAdsError: Error, LocalizedError {
    case notConfigured
    case missingPrivateKey
    case invalidPrivateKey
    case oauthFailed(status: Int, body: String)
    case http(status: Int, body: String)
    case decoding(underlying: Error)
    case network(underlying: Error)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Apple Search Ads credentials are not configured. Add them in Settings → Search Ads."
        case .missingPrivateKey:
            return "The Apple Search Ads private key (.p8) is missing from Keychain. Re-upload it in Settings."
        case .invalidPrivateKey:
            return "Couldn't parse the Apple Search Ads private key. Make sure you uploaded the .p8 file from Search Ads → Account → API."
        case .oauthFailed(let status, let body):
            return "Apple rejected the Search Ads token request (HTTP \(status)). Response: \(body)"
        case .http(let status, let body):
            return "Search Ads API returned HTTP \(status). \(body)"
        case .decoding(let e):
            return "Search Ads response decode failed: \(e.localizedDescription)"
        case .network(let e):
            return "Network error: \(e.localizedDescription)"
        }
    }
}

// MARK: - OAuth response

struct SearchAdsToken: Decodable, Sendable {
    let accessToken: String
    let tokenType: String
    let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
    }
}

// MARK: - ACLs (used during onboarding to verify credentials and discover Org IDs)

struct SearchAdsACLsResponse: Decodable, Sendable {
    let data: [SearchAdsACL]
}

struct SearchAdsACL: Decodable, Hashable, Sendable {
    let orgId: Int
    let parentOrgId: Int?
    let orgName: String
    let currency: String?
    let timeZone: String?
    let roleNames: [String]?
}

// MARK: - Keyword popularity

struct PopularityRequest: Encodable, Sendable {
    let keywords: [PopularityKeyword]
}

struct PopularityKeyword: Encodable, Sendable {
    let text: String
    /// 2-letter country code in upper case, e.g. "US".
    let countryCode: String
    /// Two-letter language code, e.g. "en".
    let languageCode: String?
}

struct PopularityResponse: Decodable, Sendable {
    let data: [PopularityRow]
}

/// One row of popularity for `(keyword, country)`. The score is 0–100 in spirit;
/// Apple sometimes returns numbers outside that range — the UI just renders them as-is.
struct PopularityRow: Decodable, Sendable {
    let keyword: String?
    let countryCode: String?
    let popularity: Int?
    let bidAmount: BidAmount?
}

struct BidAmount: Decodable, Sendable {
    let amount: String?
    let currency: String?
}

// MARK: - Keyword recommendation

struct RecommendationRequest: Encodable, Sendable {
    let adamId: Int
    let countryOrRegions: [String]
}

struct RecommendationResponse: Decodable, Sendable {
    let data: [RecommendationRow]
}

struct RecommendationRow: Decodable, Sendable {
    let keyword: String?
    let countryOrRegion: String?
    let popularity: Int?
}
