import Foundation

public enum ASCCredentials {
    public struct Credentials: Equatable {
        public init(issuerId: String, keyId: String, privateKeyPEM: String) {
            self.issuerId = issuerId
            self.keyId = keyId
            self.privateKeyPEM = privateKeyPEM
        }

        public let issuerId: String
        public let keyId: String
        public let privateKeyPEM: String
    }

    public static func save(_ credentials: Credentials) throws {
        try Keychain.setString(credentials.issuerId, account: KeychainAccount.ascIssuerId)
        try Keychain.setString(credentials.keyId, account: KeychainAccount.ascKeyId)
        try Keychain.setString(credentials.privateKeyPEM, account: KeychainAccount.ascPrivateKey)
    }

    public static func load() -> Credentials? {
        guard
            let issuer = Keychain.string(account: KeychainAccount.ascIssuerId),
            let key = Keychain.string(account: KeychainAccount.ascKeyId),
            let pem = Keychain.string(account: KeychainAccount.ascPrivateKey)
        else { return nil }
        return Credentials(issuerId: issuer, keyId: key, privateKeyPEM: pem)
    }

    public static var isConfigured: Bool { load() != nil }

    public static func clear() {
        Keychain.delete(account: KeychainAccount.ascIssuerId)
        Keychain.delete(account: KeychainAccount.ascKeyId)
        Keychain.delete(account: KeychainAccount.ascPrivateKey)
    }
}
