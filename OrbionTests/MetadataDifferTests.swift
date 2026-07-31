import Foundation
import Testing
@testable import Orbion
@testable import OrbionKit

private func meta(
    name: String? = "Orbion",
    appDescription: String? = nil,
    releaseNotes: String? = nil,
    version: String? = "1.0",
    iconUrl: URL? = nil,
    screenshotUrls: [URL] = [],
    averageRating: Double? = 4.5,
    ratingCount: Int? = 100,
    price: Double? = 0,
    currency: String? = "USD"
) -> NormalizedMetadata {
    NormalizedMetadata(
        name: name,
        appDescription: appDescription,
        releaseNotes: releaseNotes,
        version: version,
        iconUrl: iconUrl,
        screenshotUrls: screenshotUrls,
        averageRating: averageRating,
        ratingCount: ratingCount,
        price: price,
        currency: currency
    )
}

@Test("contentHash ignores rating count and average")
func differ_hashIgnoresRatings() {
    let a = meta(averageRating: 4.5, ratingCount: 100)
    let b = meta(averageRating: 4.8, ratingCount: 9_999)
    #expect(MetadataDiffer.contentHash(a) == MetadataDiffer.contentHash(b))
}

@Test("contentHash changes when name changes")
func differ_hashChangesOnName() {
    let a = meta(name: "Orbion")
    let b = meta(name: "Orbion - ASO copilot")
    #expect(MetadataDiffer.contentHash(a) != MetadataDiffer.contentHash(b))
}

@Test("contentHash changes when version changes")
func differ_hashChangesOnVersion() {
    let a = meta(version: "1.0")
    let b = meta(version: "1.1")
    #expect(MetadataDiffer.contentHash(a) != MetadataDiffer.contentHash(b))
}

@Test("detectChanges returns empty when previous is nil")
func differ_emptyOnFirstSnapshot() {
    let changes = MetadataDiffer.detectChanges(previous: nil, next: meta())
    #expect(changes.isEmpty)
}

@Test("detectChanges flags name change as .name")
func differ_flagsNameChange() {
    let before = meta(name: "Orbion")
    let after = meta(name: "Orbion 2")
    let changes = MetadataDiffer.detectChanges(previous: before, next: after)
    #expect(changes.count == 1)
    #expect(changes.first?.field == .name)
    #expect(changes.first?.beforeText == "Orbion")
    #expect(changes.first?.afterText == "Orbion 2")
}

@Test("detectChanges flags description, version, and release notes independently")
func differ_flagsMultipleFields() {
    let before = meta(appDescription: "Old desc", releaseNotes: "Notes A", version: "1.0")
    let after = meta(appDescription: "New desc", releaseNotes: "Notes B", version: "1.1")
    let changes = MetadataDiffer.detectChanges(previous: before, next: after)
    let fields = Set(changes.map { $0.field })
    #expect(fields == [.description, .releaseNotes, .version])
}

@Test("detectChanges flags price drops")
func differ_flagsPriceChange() {
    let before = meta(price: 4.99)
    let after = meta(price: 0)
    let changes = MetadataDiffer.detectChanges(previous: before, next: after)
    #expect(changes.contains(where: { $0.field == .price }))
}
