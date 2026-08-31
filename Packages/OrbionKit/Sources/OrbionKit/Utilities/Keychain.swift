//
//  Keychain.swift
//  Orbion
//
//  Thin wrapper around Security framework for storing secrets.
//
//  All items use kSecAttrAccessibleWhenUnlockedThisDeviceOnly so they never
//  leave this Mac (CloudKit Keychain sync is explicitly disabled).
//

import Foundation
import Security

public enum Keychain {
    /// Service identifier scoped to Orbion. Used as the keychain `kSecAttrService`.
    public static let service = "app.orbion"

    public enum KeychainError: Error, LocalizedError {
        case unhandled(OSStatus)

        public var errorDescription: String? {
            switch self {
            case .unhandled(let status):
                return "Keychain error \(status): \(SecCopyErrorMessageString(status, nil) as String? ?? "unknown")"
            }
        }
    }

    public static func setString(_ value: String, account: String) throws {
        try setData(Data(value.utf8), account: account)
    }

    public static func string(account: String) -> String? {
        guard let data = data(account: account) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func setData(_ value: Data, account: String) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        // Try to update first; if missing, insert.
        let updateAttrs: [String: Any] = [
            kSecValueData as String: value,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(base as CFDictionary, updateAttrs as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var insert = base
            insert[kSecValueData as String] = value
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let addStatus = SecItemAdd(insert as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw KeychainError.unhandled(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw KeychainError.unhandled(updateStatus)
        }
    }

    public static func data(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    public static func delete(account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

/// Stable account identifiers used across the app - keeps keychain string
/// constants out of feature code.
public enum KeychainAccount {
    public static let anthropicAPIKey = "anthropic.api-key"
    public static let ascIssuerId = "asc.issuerId"
    public static let ascKeyId = "asc.keyId"
    public static let ascPrivateKey = "asc.privateKeyPEM"
    public static let appleAdsClientId = "appleads.clientId"
    public static let appleAdsTeamId = "appleads.teamId"
    public static let appleAdsKeyId = "appleads.keyId"
    public static let appleAdsPrivateKey = "appleads.privateKeyPEM"
    public static let appleAdsAdAccountId = "appleads.adAccountId"
}
