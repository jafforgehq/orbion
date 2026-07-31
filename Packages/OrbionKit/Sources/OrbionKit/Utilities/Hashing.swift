//
//  Hashing.swift
//  Orbion
//

import Foundation
import CryptoKit

public enum Hashing {
    /// Hex-encoded SHA-256 of the input string (UTF-8).
    public static func sha256(_ string: String) -> String {
        sha256(Data(string.utf8))
    }

    public static func sha256(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Stable hash of a list of String IDs (joined with `|`).
    public static func sha256(joining ids: [String]) -> String {
        sha256(ids.joined(separator: "|"))
    }
}
