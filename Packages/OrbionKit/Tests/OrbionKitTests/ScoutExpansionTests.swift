import Foundation
import Testing
@testable import OrbionKit

// MARK: - Fixtures

func makeApp(
    id: Int, name: String, ratings: Int? = 1000, rating: Double? = 4.5
) -> ItunesAppResult {
    ItunesAppResult(
        trackId: id, bundleId: "com.example.a\(id)", trackName: name,
        artistName: "Dev \(id)", artistId: id, trackViewUrl: nil,
        artworkUrl60: nil, artworkUrl100: nil, artworkUrl512: nil,
        primaryGenreName: "Productivity", genres: nil, price: 0, currency: "USD",
        averageUserRating: rating, userRatingCount: ratings, version: "1.0",
        releaseNotes: nil, description: nil, screenshotUrls: nil,
        ipadScreenshotUrls: nil, supportedDevices: nil, releaseDate: nil,
        currentVersionReleaseDate: nil)
}

/// A real response captured from the live endpoint, so parsing is verified
/// against Apple's actual payload rather than a hand-written approximation.
let realHintsPlist = """
<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<!DOCTYPE plist PUBLIC "-//Apple Computer//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>title</key>
    <string>Suggestions</string>
    <key>hints</key>
    <array>
      <dict>
        <key>term</key>
        <string>habit tracker</string>
        <key>url</key>
        <string>https://example.invalid/1</string>
      </dict>
      <dict>
        <key>term</key>
        <string>plainhabit: habit tracker</string>
        <key>url</key>
        <string>https://example.invalid/2</string>
      </dict>
      <dict>
        <key>term</key>
        <string>habit tracker widget</string>
        <key>url</key>
        <string>https://example.invalid/3</string>
      </dict>
    </array>
  </dict>
</plist>
""".data(using: .utf8)!

// MARK: - Hints parsing

struct AppleHintsClientTests {

    @Test func parsesRealApplePayload() {
        let hints = AppleHintsClient.parse(plist: realHintsPlist)
        #expect(hints.count == 3)
        #expect(hints[0].term == "habit tracker")
        #expect(hints[0].rank == 0)
        #expect(hints[2].term == "habit tracker widget")
        #expect(hints[2].rank == 2)
    }

    @Test func dropsTheSeedItself() {
        let hints = AppleHintsClient.parse(plist: realHintsPlist, excluding: "Habit Tracker")
        #expect(!hints.contains { $0.term.lowercased() == "habit tracker" })
        // Ranks stay contiguous after the seed is removed.
        #expect(hints.map(\.rank) == Array(0..<hints.count))
    }

    @Test func emptyHintsArrayIsNotAnError() {
        let empty = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>hints</key><array/></dict></plist>
        """.data(using: .utf8)!
        #expect(AppleHintsClient.parse(plist: empty).isEmpty)
    }

    @Test func malformedPayloadDegradesToEmpty() {
        #expect(AppleHintsClient.parse(plist: Data("not a plist".utf8)).isEmpty)
        #expect(AppleHintsClient.parse(plist: Data()).isEmpty)
    }

    @Test func onlyVerifiedStorefrontsAreClaimed() {
        // A wrong ID silently returns another market's suggestions, which is
        // worse than returning nothing -- so unmapped countries must report false.
        #expect(AppleHintsClient.supports(country: "us"))
        #expect(AppleHintsClient.supports(country: "BR"))
        #expect(AppleHintsClient.supports(country: "zz") == false)
        for (_, id) in AppleHintsClient.storefronts {
            #expect(id > 143_000 && id < 144_000)
        }
    }
}

// MARK: - N-gram expansion

struct KeywordExpanderTests {

    @Test func requiresCorroborationAcrossTitles() {
        let results = [
            makeApp(id: 1, name: "Budget Planner Pro"),
            makeApp(id: 2, name: "Budget Planner - Money"),
            makeApp(id: 3, name: "Uniquely Branded Thing"),
        ]
        let grams = KeywordExpander.nGrams(from: results, seed: "budget")
        let terms = grams.map(\.term)

        #expect(terms.contains("budget planner"), "a phrase two apps chose is a category term")
        #expect(!terms.contains("uniquely branded thing"),
                "a phrase only one app uses is branding, not a keyword")
    }

    @Test func excludesSeedAndStopWordEdges() {
        let results = (1...3).map {
            makeApp(id: $0, name: "The Best Habit Tracker for You")
        }
        let terms = KeywordExpander.nGrams(from: results, seed: "habit tracker").map(\.term)

        #expect(!terms.contains("habit tracker"), "the seed is not its own expansion")
        #expect(!terms.contains { $0.hasPrefix("the ") || $0.hasSuffix(" for") },
                "phrases must not begin or end on a stop word")
        #expect(terms.contains("habit tracker") == false)
    }

    @Test func countsEachPhraseOncePerTitle() {
        // "budget budget budget" in one title is not three independent signals.
        let results = [makeApp(id: 1, name: "Budget Budget Budget Planner")]
        let grams = KeywordExpander.nGrams(from: results, seed: "x", minOccurrences: 2)
        #expect(grams.isEmpty, "repetition within one title must not fake corroboration")
    }

    @Test func mergePrefersHintsAndDedupes() {
        let merged = KeywordExpander.merge(
            seed: "budget",
            hints: [AppleHintSuggestion(term: "Budget Planner", rank: 0)],
            nGrams: [KeywordCandidate(term: "budget planner", source: .serpNGram)],
            limit: 10)

        #expect(merged.first?.source == .seed)
        let planner = merged.filter { $0.term == "budget planner" }
        #expect(planner.count == 1, "the same term must not appear from two sources")
        #expect(planner.first?.source == .appleHint,
                "the hint wins because it carries an ordinal position")
        #expect(planner.first?.hintRank == 0)
    }

    @Test func mergeRespectsLimit() {
        let hints = (0..<50).map { AppleHintSuggestion(term: "term \($0)", rank: $0) }
        let merged = KeywordExpander.merge(seed: "s", hints: hints, nGrams: [], limit: 10)
        #expect(merged.count == 10)
    }
}
