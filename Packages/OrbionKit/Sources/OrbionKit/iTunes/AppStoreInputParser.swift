//
//  AppStoreInputParser.swift
//  Orbion
//
//  Ported from src/lib/itunes/parse-url.ts
//

import Foundation

public struct AppStoreInput: Equatable, Sendable {
    public let appStoreId: String
    /// 2-letter country extracted from the URL, lowercased. `nil` if input was bare ID.
    public let country: String?

    public init(appStoreId: String, country: String?) {
        self.appStoreId = appStoreId
        self.country = country
    }
}

public enum AppStoreInputParser {
    /// Accepts:
    ///   https://apps.apple.com/us/app/example-app/id1234567890
    ///   https://apps.apple.com/app/id1234567890
    ///   id1234567890
    ///   1234567890
    public static func parse(_ raw: String) throws -> AppStoreInput {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ItunesError.invalidInput("Empty input")
        }

        // Bare numeric ID
        if matches(trimmed, pattern: #"^\d{6,12}$"#) {
            return AppStoreInput(appStoreId: trimmed, country: nil)
        }

        // id-prefixed
        if let id = capture(trimmed, pattern: #"^id(\d{6,12})$"#, group: 1, options: [.caseInsensitive]) {
            return AppStoreInput(appStoreId: id, country: nil)
        }

        // URL - must be apps.apple.com or itunes.apple.com
        guard let url = URL(string: trimmed) else {
            throw ItunesError.invalidInput("Not a valid URL or App Store ID")
        }
        let host = url.host?.lowercased() ?? ""
        let isAppleHost =
            host == "apps.apple.com"
            || host.hasSuffix(".apps.apple.com")
            || host == "itunes.apple.com"
        guard isAppleHost else {
            throw ItunesError.invalidInput(
                "Only Apple App Store URLs are supported in v1 (got \(host))")
        }

        guard let id = capture(url.path, pattern: #"/id(\d{6,12})"#, group: 1, options: [.caseInsensitive]) else {
            throw ItunesError.invalidInput("Could not find App Store ID in URL")
        }

        let segments = url.pathComponents.filter { $0 != "/" }
        let country: String? = (segments.first.flatMap { $0.count == 2 ? $0.lowercased() : nil })

        return AppStoreInput(appStoreId: id, country: country)
    }

    // MARK: - Regex helpers

    private static func matches(_ string: String, pattern: String, options: NSRegularExpression.Options = []) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
        let range = NSRange(string.startIndex..., in: string)
        return regex.firstMatch(in: string, range: range) != nil
    }

    private static func capture(_ string: String, pattern: String, group: Int, options: NSRegularExpression.Options = []) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(string.startIndex..., in: string)
        guard let match = regex.firstMatch(in: string, range: range), match.numberOfRanges > group else { return nil }
        guard let r = Range(match.range(at: group), in: string) else { return nil }
        return String(string[r])
    }
}
