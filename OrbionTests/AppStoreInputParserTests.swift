import Foundation
import Testing
@testable import Orbion
@testable import OrbionKit

@Test("bare numeric ID parses with no country")
func parser_bareNumericId() throws {
    let r = try AppStoreInputParser.parse("1234567890")
    #expect(r.appStoreId == "1234567890")
    #expect(r.country == nil)
}

@Test("id-prefixed input parses with no country")
func parser_idPrefixed() throws {
    let r = try AppStoreInputParser.parse("id1234567890")
    #expect(r.appStoreId == "1234567890")
    #expect(r.country == nil)
}

@Test("id-prefixed input is case-insensitive")
func parser_idPrefixedUppercase() throws {
    let r = try AppStoreInputParser.parse("ID1234567890")
    #expect(r.appStoreId == "1234567890")
}

@Test("full apps.apple.com URL parses id and lowercased country")
func parser_fullUrl() throws {
    let r = try AppStoreInputParser.parse(
        "https://apps.apple.com/US/app/example-app/id1234567890"
    )
    #expect(r.appStoreId == "1234567890")
    #expect(r.country == "us")
}

@Test("apps.apple.com URL without country still parses")
func parser_urlNoCountry() throws {
    let r = try AppStoreInputParser.parse("https://apps.apple.com/app/id1234567890")
    #expect(r.appStoreId == "1234567890")
    #expect(r.country == nil)
}

@Test("legacy itunes.apple.com host is accepted")
func parser_itunesHost() throws {
    let r = try AppStoreInputParser.parse(
        "https://itunes.apple.com/de/app/foo/id1234567890"
    )
    #expect(r.appStoreId == "1234567890")
    #expect(r.country == "de")
}

@Test("empty input throws invalidInput")
func parser_emptyThrows() {
    #expect(throws: ItunesError.self) { try AppStoreInputParser.parse("") }
    #expect(throws: ItunesError.self) { try AppStoreInputParser.parse("   ") }
}

@Test("non-Apple host is rejected")
func parser_rejectsNonAppleHost() {
    #expect(throws: ItunesError.self) {
        try AppStoreInputParser.parse("https://example.com/app/id1234567890")
    }
}

@Test("URL without an id segment is rejected")
func parser_urlWithoutId() {
    #expect(throws: ItunesError.self) {
        try AppStoreInputParser.parse("https://apps.apple.com/us/app/example-app/")
    }
}
