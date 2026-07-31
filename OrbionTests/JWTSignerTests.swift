import Foundation
import Testing
import CryptoKit
@testable import Orbion
@testable import OrbionKit

// A throwaway P-256 key, freshly generated per test run, exported as PKCS#8
// PEM. This mirrors the .p8 format Apple emits.
private func makeTestPEM() -> (pem: String, publicKey: P256.Signing.PublicKey) {
    let key = P256.Signing.PrivateKey()
    return (key.pemRepresentation, key.publicKey)
}

@Test("sign produces a three-part JWT with ES256 in the header")
func jwt_threeParts() throws {
    let (pem, _) = makeTestPEM()
    let jwt = try JWTSigner.sign(privateKeyPEM: pem, keyId: "ABC1234567", issuerId: "00000000-0000-0000-0000-000000000001")
    let parts = jwt.split(separator: ".")
    #expect(parts.count == 3)
    let decoded = JWTSigner.decodeUnverified(jwt)
    #expect(decoded?.header["alg"] as? String == "ES256")
    #expect(decoded?.header["typ"] as? String == "JWT")
    #expect(decoded?.header["kid"] as? String == "ABC1234567")
}

@Test("payload carries iss, aud, iat, exp with a ≤20 minute lifetime")
func jwt_payloadShape() throws {
    let (pem, _) = makeTestPEM()
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let jwt = try JWTSigner.sign(
        privateKeyPEM: pem,
        keyId: "ABC1234567",
        issuerId: "ISSUER-UUID",
        now: now
    )
    let decoded = try #require(JWTSigner.decodeUnverified(jwt))
    #expect(decoded.payload["iss"] as? String == "ISSUER-UUID")
    #expect(decoded.payload["aud"] as? String == "appstoreconnect-v1")
    let iat = decoded.payload["iat"] as? Int
    let exp = decoded.payload["exp"] as? Int
    #expect(iat == Int(now.timeIntervalSince1970))
    let life = (exp ?? 0) - (iat ?? 0)
    #expect(life > 0)
    #expect(life <= 20 * 60)
}

@Test("signature verifies against the public key for the same input")
func jwt_signatureRoundTrip() throws {
    let (pem, pub) = makeTestPEM()
    let jwt = try JWTSigner.sign(privateKeyPEM: pem, keyId: "K", issuerId: "I")
    let parts = jwt.split(separator: ".").map(String.init)
    #expect(parts.count == 3)
    let signingInput = "\(parts[0]).\(parts[1])"
    let rawSig = base64URLDecode(parts[2])!
    let signature = try P256.Signing.ECDSASignature(rawRepresentation: rawSig)
    #expect(pub.isValidSignature(signature, for: Data(signingInput.utf8)))
}

@Test("invalid PEM throws invalidPrivateKey")
func jwt_invalidPem() {
    #expect(throws: JWTSignerError.self) {
        _ = try JWTSigner.sign(privateKeyPEM: "not-a-key", keyId: "X", issuerId: "Y")
    }
}

// MARK: - Helpers

private func base64URLDecode(_ s: String) -> Data? {
    var t = s
        .replacingOccurrences(of: "-", with: "+")
        .replacingOccurrences(of: "_", with: "/")
    let pad = (4 - t.count % 4) % 4
    t.append(String(repeating: "=", count: pad))
    return Data(base64Encoded: t)
}
