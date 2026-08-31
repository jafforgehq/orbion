import Foundation
import CryptoKit

public enum JWTSignerError: Error, LocalizedError {
    case invalidPrivateKey(underlying: Error)
    case serialization(Error)

    public var errorDescription: String? {
        switch self {
        case .invalidPrivateKey(let e):
            return "Could not load the .p8 private key: \(e.localizedDescription)"
        case .serialization(let e):
            return "Could not encode the JWT payload: \(e.localizedDescription)"
        }
    }
}

public enum JWTSigner {
    /// ASC's hard upper bound on token lifetime is 20 minutes. We mint at 19m
    /// so a request with a fresh-from-cache token still has time to reach
    /// Apple before its server clock declares it expired.
    public static let defaultLifetime: TimeInterval = 19 * 60

    /// Produces a complete ES256 JWT for App Store Connect.
    public static func sign(
        privateKeyPEM: String,
        keyId: String,
        issuerId: String,
        now: Date = .now,
        lifetime: TimeInterval = defaultLifetime
    ) throws -> String {
        try signES256(
            privateKeyPEM: privateKeyPEM,
            header: ["alg": "ES256", "kid": keyId, "typ": "JWT"],
            payload: [
                "iss": issuerId,
                "iat": Int(now.timeIntervalSince1970),
                "exp": Int(now.addingTimeInterval(lifetime).timeIntervalSince1970),
                "aud": "appstoreconnect-v1",
            ]
        )
    }

    /// Signs an arbitrary header/payload pair with ES256. Used by every
    /// Apple JWT credential flow (App Store Connect, Apple Ads client secret).
    public static func signES256(
        privateKeyPEM: String,
        header: [String: String],
        payload: [String: Any]
    ) throws -> String {
        let key: P256.Signing.PrivateKey
        do {
            key = try P256.Signing.PrivateKey(pemRepresentation: privateKeyPEM)
        } catch {
            throw JWTSignerError.invalidPrivateKey(underlying: error)
        }

        let headerData: Data
        let payloadData: Data
        do {
            headerData = try JSONSerialization.data(withJSONObject: header, options: [.sortedKeys])
            payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        } catch {
            throw JWTSignerError.serialization(error)
        }

        let headerB64 = base64URL(headerData)
        let payloadB64 = base64URL(payloadData)
        let signingInput = "\(headerB64).\(payloadB64)"
        let signature = try key.signature(for: Data(signingInput.utf8))
        let signatureB64 = base64URL(signature.rawRepresentation)
        return "\(signingInput).\(signatureB64)"
    }

    /// Decodes a JWT into its three components without verifying the signature.
    /// For tests and debugging only.
    public static func decodeUnverified(_ jwt: String) -> (header: [String: Any], payload: [String: Any])? {
        let parts = jwt.split(separator: ".")
        guard parts.count == 3,
              let headerData = base64URLDecode(String(parts[0])),
              let payloadData = base64URLDecode(String(parts[1])),
              let header = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any],
              let payload = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any]
        else { return nil }
        return (header, payload)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func base64URLDecode(_ string: String) -> Data? {
        var s = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let pad = (4 - s.count % 4) % 4
        s.append(String(repeating: "=", count: pad))
        return Data(base64Encoded: s)
    }
}
