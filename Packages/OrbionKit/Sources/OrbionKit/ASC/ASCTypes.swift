import Foundation

public enum ASCError: Error, LocalizedError {
    case notConfigured
    case http(status: Int, message: String)
    case decoding(underlying: Error)
    case jwt(underlying: Error)
    case network(underlying: Error)

    public var errorDescription: String? {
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
public enum ASCResourceType {
    public static let appInfoLocalizations = "appInfoLocalizations"
    public static let appStoreVersionLocalizations = "appStoreVersionLocalizations"
}

/// Standard JSON:API envelope: primary `data` resource and optional sideloaded
/// `included` rows. Use `ASCNoIncluded` when an endpoint doesn't sideload.
public struct ASCResponse<Data: Decodable, Included: Decodable>: Decodable {
    public let data: Data
    public let included: [Included]?
}

public struct ASCNoIncluded: Decodable {}

// MARK: - App info localizations (name + subtitle)

public struct ASCAppInfoAttributes: Decodable {
    public let appStoreState: String?
}

public struct ASCAppInfoLocalizationAttributes: Decodable {
    public let locale: String?
    public let name: String?
    public let subtitle: String?
}

// MARK: - App Store version localizations (description + keywords)

public struct ASCAppStoreVersionAttributes: Decodable {
    public let platform: String?
    public let versionString: String?
    public let appStoreState: String?
}

public struct ASCAppStoreVersionLocalizationAttributes: Decodable {
    public let locale: String?
    public let description: String?
    public let keywords: String?
    public let whatsNew: String?
}

/// Per-locale rollup of (name, subtitle, description, keywords) - the AppInfo
/// side carries name + subtitle, the version side carries description +
/// keywords; we join them on `locale` so the rest of Orbion can treat one row
/// as the authoritative source for a given (app, locale).
public struct ASCLocalizedMetadata: Equatable, Sendable {
    // Optional `var` properties carry `= nil` here to match the defaults Swift's
    // synthesised memberwise init provided before this type became public.
    public init(locale: String, name: String? = nil, subtitle: String? = nil,
                description: String? = nil, keywords: String? = nil) {
        self.locale = locale
        self.name = name
        self.subtitle = subtitle
        self.description = description
        self.keywords = keywords
    }

    public let locale: String
    public var name: String?
    public var subtitle: String?
    public var description: String?
    public var keywords: String?
}
