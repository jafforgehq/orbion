import Foundation
import Testing
@testable import Orbion
@testable import OrbionKit

@Test("liveText returns nil when the snapshot is missing")
func liveText_nilSnapshot() {
    for field in MetadataChangeField.allCases {
        #expect(AdoptionDetector.liveText(for: field, in: nil) == nil)
    }
}

@Test("liveText routes each field to the snapshot column we expect")
func liveText_routesFields() {
    let snap = AppMetadataSnapshot(
        externalAppStoreId: "1234567890",
        country: "us",
        name: "Orbion - ASO Copilot",
        subtitle: "Scout, ship, prove",
        appDescription: "Long description body.",
        keywordsField: "aso,keywords,scan,barcode",
        contentHash: "abc"
    )
    #expect(AdoptionDetector.liveText(for: .title, in: snap) == "Orbion - ASO Copilot")
    #expect(AdoptionDetector.liveText(for: .subtitle, in: snap) == "Scout, ship, prove")
    #expect(AdoptionDetector.liveText(for: .description, in: snap) == "Long description body.")
    #expect(AdoptionDetector.liveText(for: .keywords, in: snap) == "aso,keywords,scan,barcode")
}

@Test("liveText returns nil for subtitle/keywords when ASC has not populated them")
func liveText_subtitleKeywordsAbsent() {
    let snap = AppMetadataSnapshot(
        externalAppStoreId: "1234567890",
        country: "us",
        name: "Orbion",
        subtitle: nil,
        appDescription: "Desc",
        keywordsField: nil,
        contentHash: "abc"
    )
    #expect(AdoptionDetector.liveText(for: .subtitle, in: snap) == nil)
    #expect(AdoptionDetector.liveText(for: .keywords, in: snap) == nil)
    #expect(AdoptionDetector.liveText(for: .title, in: snap) == "Orbion")
}
