//
//  SearchAdsCredentials.swift
//  Orbion
//
//  Reads credentials from UserSettings (orgId/clientId/teamId/keyId) plus the
//  .p8 PEM from Keychain, returns a fully-populated bundle for OAuth.
//

import Foundation
import SwiftData

enum SearchAdsCredentials {
    /// Builds a credentials bundle, or returns nil if the user hasn't connected yet.
    @MainActor
    static func bundle(in context: ModelContext) throws -> SearchAdsCredentialsBundle {
        let settings = UserSettingsRepository.current(in: context)
        guard
            let orgId = nonEmpty(settings.searchAdsOrgId),
            let clientId = nonEmpty(settings.searchAdsClientId),
            let teamId = nonEmpty(settings.searchAdsTeamId),
            let keyId = nonEmpty(settings.searchAdsKeyId)
        else {
            throw SearchAdsError.notConfigured
        }
        guard let pem = Keychain.string(account: KeychainAccount.searchAdsPrivateKey),
              !pem.isEmpty
        else {
            throw SearchAdsError.missingPrivateKey
        }
        return SearchAdsCredentialsBundle(
            orgId: orgId,
            clientId: clientId,
            teamId: teamId,
            keyId: keyId,
            privateKeyPEM: pem
        )
    }

    @MainActor
    static func save(orgId: String, clientId: String, teamId: String, keyId: String, privateKeyPEM: String, in context: ModelContext) throws {
        try Keychain.setString(privateKeyPEM, account: KeychainAccount.searchAdsPrivateKey)
        try UserSettingsRepository.update(in: context) {
            $0.searchAdsOrgId = orgId
            $0.searchAdsClientId = clientId
            $0.searchAdsTeamId = teamId
            $0.searchAdsKeyId = keyId
            $0.searchAdsConnected = true
        }
    }

    @MainActor
    static func disconnect(in context: ModelContext) {
        Keychain.delete(account: KeychainAccount.searchAdsPrivateKey)
        try? UserSettingsRepository.update(in: context) {
            $0.searchAdsOrgId = nil
            $0.searchAdsClientId = nil
            $0.searchAdsTeamId = nil
            $0.searchAdsKeyId = nil
            $0.searchAdsConnected = false
        }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
        return v
    }
}
