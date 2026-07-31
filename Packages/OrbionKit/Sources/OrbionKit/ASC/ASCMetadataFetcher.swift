import Foundation
import OSLog

/// Fetches the fields iTunes Lookup hides - subtitle and the keywords field -
/// for a tracked app via App Store Connect, so AdoptionDetector can
/// auto-confirm subtitle / keywords rewrites in the PROVE loop. Only invoked
/// when ASCCredentials are configured.
public enum ASCMetadataFetcher {
    private static let log = Logger(subsystem: "app.orbion", category: "asc.metadata")

    /// Returns the localized metadata for `appStoreId` that best matches
    /// `country`, or nil if either ASC has no entry for the app or no
    /// reasonable locale match exists.
    public static func fetchLocalized(
        appStoreId: String,
        country: String,
        client: ASCClient = .shared
    ) async -> ASCLocalizedMetadata? {
        do {
            // Two independent GETs - kick them off together so we pay one
            // round-trip's latency instead of two.
            async let appInfoTask = loadAppInfoLocalizations(appStoreId: appStoreId, client: client)
            async let versionTask = loadAppStoreVersionLocalizations(appStoreId: appStoreId, client: client)
            let (appInfoSide, versionSide) = try await (appInfoTask, versionTask)

            var byLocale: [String: ASCLocalizedMetadata] = [:]
            for row in appInfoSide {
                guard let locale = row.locale else { continue }
                var entry = byLocale[locale] ?? ASCLocalizedMetadata(locale: locale)
                entry.name = row.name
                entry.subtitle = row.subtitle
                byLocale[locale] = entry
            }
            for row in versionSide {
                guard let locale = row.locale else { continue }
                var entry = byLocale[locale] ?? ASCLocalizedMetadata(locale: locale)
                entry.description = row.description
                entry.keywords = row.keywords
                byLocale[locale] = entry
            }

            return pickBestLocale(byLocale, country: country)
        } catch ASCError.notConfigured {
            return nil
        } catch {
            log.error("ASC metadata fetch failed for \(appStoreId, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Picks the localization row whose `locale` best matches `country`.
    /// Order: country-suffix match, language-only fallback, en-US fallback,
    /// then alphabetically-first (deterministic) for anything left.
    public static func pickBestLocale(
        _ byLocale: [String: ASCLocalizedMetadata],
        country: String
    ) -> ASCLocalizedMetadata? {
        if byLocale.isEmpty { return nil }
        let lowerCountry = country.lowercased()

        let suffixMatch = byLocale.first { (key, _) in
            let lower = key.lowercased()
            if lower.hasSuffix("-\(lowerCountry)") { return true }
            return languageOnlyToCountry[lower] == lowerCountry
        }
        if let suffixMatch { return suffixMatch.value }

        if let enUS = byLocale.first(where: { $0.key.lowercased() == "en-us" }) {
            return enUS.value
        }

        let sorted = byLocale.keys.sorted()
        if let firstKey = sorted.first { return byLocale[firstKey] }
        return nil
    }

    /// Small handful of ASC language-only locale codes that don't carry a
    /// country suffix; used by the fallback above so `country: "jp"` finds `"ja"`.
    private static let languageOnlyToCountry: [String: String] = [
        "ja": "jp",
        "ko": "kr",
        "zh-hans": "cn",
        "zh-hant": "tw",
    ]

    private static func loadAppInfoLocalizations(
        appStoreId: String,
        client: ASCClient
    ) async throws -> [ASCAppInfoLocalizationAttributes] {
        struct AppInfoRef: Decodable {
            let id: String
            let attributes: ASCAppInfoAttributes?
        }
        struct LocalizationRow: Decodable {
            let type: String
            let attributes: ASCAppInfoLocalizationAttributes
        }
        let resource = ASCResourceType.appInfoLocalizations
        let path = "/v1/apps/\(appStoreId)/appInfos"
            + "?include=\(resource)"
            + "&fields[\(resource)]=locale,name,subtitle"
        let response = try await client.get(
            path,
            as: ASCResponse<[AppInfoRef], LocalizationRow>.self
        )
        return (response.included ?? [])
            .filter { $0.type == resource }
            .map(\.attributes)
    }

    private static func loadAppStoreVersionLocalizations(
        appStoreId: String,
        client: ASCClient
    ) async throws -> [ASCAppStoreVersionLocalizationAttributes] {
        struct VersionRef: Decodable {
            let id: String
            let attributes: ASCAppStoreVersionAttributes?
        }
        struct LocalizationRow: Decodable {
            let type: String
            let attributes: ASCAppStoreVersionLocalizationAttributes
        }
        let resource = ASCResourceType.appStoreVersionLocalizations
        let path = "/v1/apps/\(appStoreId)/appStoreVersions"
            + "?include=\(resource)"
            + "&fields[\(resource)]=locale,description,keywords"
            + "&limit=1"
            + "&sort=-versionString"
        let response = try await client.get(
            path,
            as: ASCResponse<[VersionRef], LocalizationRow>.self
        )
        return (response.included ?? [])
            .filter { $0.type == resource }
            .map(\.attributes)
    }
}
