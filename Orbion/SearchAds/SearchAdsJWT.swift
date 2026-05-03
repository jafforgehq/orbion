//
//  SearchAdsJWT.swift
//  Orbion
//
//  ES256 JWT signing for the Apple Search Ads OAuth client-credentials flow.
//  The signed JWT is sent to https://appleid.apple.com/auth/oauth2/token as the
//  `client_secret` field, which Apple exchanges for a 1-hour Bearer token.
//

import Foundation
import CryptoKit

enum SearchAdsJWT {
    /// Builds a signed JWT suitable for use as the `client_secret` in the
    /// OAuth client-credentials request to Apple ID.
    ///
    /// - Parameters:
    ///   - teamId:       Search Ads Team ID (issuer).
    ///   - clientId:     Search Ads Client ID (subject).
    ///   - keyId:        Key identifier from the .p8 filename (e.g. `AuthKey_ABCDE12345.p8` → `ABCDE12345`).
    ///   - privateKeyPEM: PEM-encoded ES256 private key contents (the .p8 file).
    static func make(teamId: String, clientId: String, keyId: String, privateKeyPEM: String) throws -> String {
        let now = Int(Date().timeIntervalSince1970)
        let header: [String: Any] = ["alg": "ES256", "kid": keyId, "typ": "JWT"]
        let payload: [String: Any] = [
            "iss": teamId,
            "iat": now,
            "exp": now + 86_400 * 180,    // Apple caps client_secret lifetime at 180 days.
            "aud": "https://appleid.apple.com",
            "sub": clientId,
        ]

        let headerData = try JSONSerialization.data(
            withJSONObject: header,
            options: [.sortedKeys]
        )
        let payloadData = try JSONSerialization.data(
            withJSONObject: payload,
            options: [.sortedKeys]
        )
        let signingInput = "\(headerData.base64URLEncodedString()).\(payloadData.base64URLEncodedString())"

        let key: P256.Signing.PrivateKey
        do {
            key = try P256.Signing.PrivateKey(pemRepresentation: privateKeyPEM)
        } catch {
            throw SearchAdsError.invalidPrivateKey
        }
        let signature = try key.signature(for: Data(signingInput.utf8))
        return "\(signingInput).\(signature.rawRepresentation.base64URLEncodedString())"
    }
}

private extension Data {
    /// JWT-style base64url encoding: replace `+`/`/` and strip `=` padding.
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
