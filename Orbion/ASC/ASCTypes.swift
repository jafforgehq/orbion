import Foundation

enum ASCError: Error, LocalizedError {
    case notConfigured
    case http(status: Int, message: String)
    case decoding(underlying: Error)
    case jwt(underlying: Error)
    case network(underlying: Error)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "App Store Connect is not connected yet."
        case .http(let status, let message):
            return "App Store Connect returned HTTP \(status). \(message)"
        case .decoding(let e):
            return "Could not decode the App Store Connect response: \(e.localizedDescription)"
        case .jwt(let e):
            return "Could not mint an App Store Connect token: \(e.localizedDescription)"
        case .network(let e):
            return "Network error talking to App Store Connect: \(e.localizedDescription)"
        }
    }
}

/// Single source of truth for the ASC resource type strings used in both query
/// strings (`?include=…&fields[type]=…`) and `included[].type` filters - keeps
/// the two sides from drifting and silently returning empty filters.
enum ASCResourceType {
    static let appInfoLocalizations = "appInfoLocalizations"
    static let appStoreVersionLocalizations = "appStoreVersionLocalizations"
}

/// Standard JSON:API envelope: primary `data` resource and optional sideloaded
/// `included` rows. Use `ASCNoIncluded` when an endpoint doesn't sideload.
struct ASCResponse<Data: Decodable, Included: Decodable>: Decodable {
    let data: Data
    let included: [Included]?
}

struct ASCNoIncluded: Decodable {}

// MARK: - App info localizations (name + subtitle)

struct ASCAppInfoAttributes: Decodable {
    let appStoreState: String?
}

struct ASCAppInfoLocalizationAttributes: Decodable {
    let locale: String?
    let name: String?
    let subtitle: String?
}

// MARK: - App Store version localizations (description + keywords)

struct ASCAppStoreVersionAttributes: Decodable {
    let platform: String?
    let versionString: String?
    let appStoreState: String?
}

struct ASCAppStoreVersionLocalizationAttributes: Decodable {
    let locale: String?
    let description: String?
    let keywords: String?
    let whatsNew: String?
}

/// Per-locale rollup of (name, subtitle, description, keywords) - the AppInfo
/// side carries name + subtitle, the version side carries description +
/// keywords; we join them on `locale` so the rest of Orbion can treat one row
/// as the authoritative source for a given (app, locale).
struct ASCLocalizedMetadata: Equatable, Sendable {
    let locale: String
    var name: String?
    var subtitle: String?
    var description: String?
    var keywords: String?
}
