import Foundation

enum ASCCredentials {
    struct Credentials: Equatable {
        let issuerId: String
        let keyId: String
        let privateKeyPEM: String
    }

    static func save(_ credentials: Credentials) throws {
        try Keychain.setString(credentials.issuerId, account: KeychainAccount.ascIssuerId)
        try Keychain.setString(credentials.keyId, account: KeychainAccount.ascKeyId)
        try Keychain.setString(credentials.privateKeyPEM, account: KeychainAccount.ascPrivateKey)
    }

    static func load() -> Credentials? {
        guard
            let issuer = Keychain.string(account: KeychainAccount.ascIssuerId),
            let key = Keychain.string(account: KeychainAccount.ascKeyId),
            let pem = Keychain.string(account: KeychainAccount.ascPrivateKey)
        else { return nil }
        return Credentials(issuerId: issuer, keyId: key, privateKeyPEM: pem)
    }

    static var isConfigured: Bool { load() != nil }

    static func clear() {
        Keychain.delete(account: KeychainAccount.ascIssuerId)
        Keychain.delete(account: KeychainAccount.ascKeyId)
        Keychain.delete(account: KeychainAccount.ascPrivateKey)
    }
}
