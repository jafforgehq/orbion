import Foundation
import Testing
@testable import Orbion
@testable import OrbionKit

@Test("locale picker prefers a country-suffix match")
func ascPicker_suffixMatch() {
    let byLocale: [String: ASCLocalizedMetadata] = [
        "en-US": ASCLocalizedMetadata(locale: "en-US", subtitle: "Subtitle US"),
        "en-GB": ASCLocalizedMetadata(locale: "en-GB", subtitle: "Subtitle GB"),
        "de-DE": ASCLocalizedMetadata(locale: "de-DE", subtitle: "Untertitel"),
    ]
    let pick = ASCMetadataFetcher.pickBestLocale(byLocale, country: "gb")
    #expect(pick?.locale == "en-GB")
}

@Test("locale picker handles language-only codes like ja for jp")
func ascPicker_languageOnly() {
    let byLocale: [String: ASCLocalizedMetadata] = [
        "en-US": ASCLocalizedMetadata(locale: "en-US", subtitle: "US"),
        "ja": ASCLocalizedMetadata(locale: "ja", subtitle: "JP"),
    ]
    let pick = ASCMetadataFetcher.pickBestLocale(byLocale, country: "jp")
    #expect(pick?.locale == "ja")
}

@Test("locale picker falls back to en-US when no country match exists")
func ascPicker_fallbackEnUS() {
    let byLocale: [String: ASCLocalizedMetadata] = [
        "en-US": ASCLocalizedMetadata(locale: "en-US", subtitle: "US"),
        "fr-FR": ASCLocalizedMetadata(locale: "fr-FR", subtitle: "FR"),
    ]
    let pick = ASCMetadataFetcher.pickBestLocale(byLocale, country: "br")
    #expect(pick?.locale == "en-US")
}

@Test("locale picker returns nil for empty input")
func ascPicker_empty() {
    let pick = ASCMetadataFetcher.pickBestLocale([:], country: "us")
    #expect(pick == nil)
}

@Test("locale picker is deterministic when no country and no en-US")
func ascPicker_deterministicFallback() {
    let byLocale: [String: ASCLocalizedMetadata] = [
        "zz-ZZ": ASCLocalizedMetadata(locale: "zz-ZZ", subtitle: "ZZ"),
        "aa-AA": ASCLocalizedMetadata(locale: "aa-AA", subtitle: "AA"),
    ]
    let pick = ASCMetadataFetcher.pickBestLocale(byLocale, country: "us")
    #expect(pick?.locale == "aa-AA")
}
