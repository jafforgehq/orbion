//
//  AppleAdsCredentials.swift
//  OrbionKit
//
//  Keychain-backed storage for the user's own Apple Ads Platform API
//  credentials. Mirrors ASCCredentials: everything stays in the local
//  Keychain, nothing is transmitted anywhere except to Apple's own endpoints.
//
//  The integration is strictly optional - Apple Ads accounts are free but not
//  available in every country or region, so nothing in Orbion may assume these
//  credentials exist.
//

import Foundation

public enum AppleAdsCredentials {
    public struct Credentials: Equatable {
        public init(clientId: String, teamId: String, keyId: String, privateKeyPEM: String) {
            self.clientId = clientId
            self.teamId = teamId
            self.keyId = keyId
            self.privateKeyPEM = privateKeyPEM
        }

        public let clientId: String
        public let teamId: String
        public let keyId: String
        public let privateKeyPEM: String
    }

    public static func save(_ credentials: Credentials) throws {
        try Keychain.setString(credentials.clientId, account: KeychainAccount.appleAdsClientId)
        try Keychain.setString(credentials.teamId, account: KeychainAccount.appleAdsTeamId)
        try Keychain.setString(credentials.keyId, account: KeychainAccount.appleAdsKeyId)
        try Keychain.setString(credentials.privateKeyPEM, account: KeychainAccount.appleAdsPrivateKey)
    }

    public static func load() -> Credentials? {
        guard
            let clientId = Keychain.string(account: KeychainAccount.appleAdsClientId),
            let teamId = Keychain.string(account: KeychainAccount.appleAdsTeamId),
            let keyId = Keychain.string(account: KeychainAccount.appleAdsKeyId),
            let pem = Keychain.string(account: KeychainAccount.appleAdsPrivateKey)
        else { return nil }
        return Credentials(clientId: clientId, teamId: teamId, keyId: keyId, privateKeyPEM: pem)
    }

    public static var isConfigured: Bool { load() != nil }

    public static func clear() {
        Keychain.delete(account: KeychainAccount.appleAdsClientId)
        Keychain.delete(account: KeychainAccount.appleAdsTeamId)
        Keychain.delete(account: KeychainAccount.appleAdsKeyId)
        Keychain.delete(account: KeychainAccount.appleAdsPrivateKey)
        Keychain.delete(account: KeychainAccount.appleAdsAdAccountId)
    }

    /// Ad account discovered via `GET /v1/acls` at connect time. Cached so the
    /// daily sweep doesn't need a discovery round-trip; re-resolved on demand
    /// if missing.
    public static var cachedAdAccountId: String? {
        Keychain.string(account: KeychainAccount.appleAdsAdAccountId)
    }

    public static func cacheAdAccountId(_ id: String) {
        try? Keychain.setString(id, account: KeychainAccount.appleAdsAdAccountId)
    }
}
