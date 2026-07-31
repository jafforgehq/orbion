import Foundation
import Testing
@testable import OrbionKit

/// The narrator is the last place a fabricated number could enter the report,
/// so these assert what it must never do as much as what it says.
struct ScoutNarratorTests {

    private func score(
        _ total: Double, fragmentation: Double = 0.6, noInterest: Bool = false
    ) -> DiscoveryScore {
        DiscoveryScore(total: total, roomToEnter: total, interestSignal: total,
                       fragmentation: fragmentation, hasNoInterestEvidence: noInterest)
    }

    private func market(
        _ country: String, total: Double = 0.7, ratings: Double? = 5_000,
        results: Int = 120, hintRank: Int? = 1, fragmentation: Double = 0.6,
        noInterest: Bool = false
    ) -> ScoutMarketResult {
        ScoutMarketResult(
            country: country, verdictRaw: "workable", verdictReason: "reason text.",
            score: score(total, fragmentation: fragmentation, noInterest: noInterest),
            resultCount: results, top10AvgRatingCount: ratings, hintRank: hintRank)
    }

    private func opportunity(
        keyword: String = "habit tracker",
        source: KeywordCandidate.Source = .appleHint,
        home: ScoutMarketResult? = nil,
        best: ScoutMarketResult? = nil,
        arbitrage: [ScoutArbitrage] = [],
        complaints: [ScoutComplaintTheme] = []
    ) -> ScoutOpportunity {
        let h = home ?? market("us")
        let b = best ?? h
        return ScoutOpportunity(
            keyword: keyword, sourceRaw: source.rawValue, home: h,
            markets: [h, b], best: b, arbitrage: arbitrage, complaints: complaints,
            brief: nil, counterCase: nil, narrativeProvider: nil)
    }

    @Test func briefNamesKeywordAndMarket() {
        let text = ScoutNarrator.brief(for: opportunity(best: market("br")))
        #expect(text.contains("habit tracker"))
        #expect(text.contains("BR"))
    }

    @Test func hintRankIsLabelledOrdinalNotVolume() {
        let text = ScoutNarrator.brief(for: opportunity(best: market("us", hintRank: 2)))
        #expect(text.contains("position 3"))
        #expect(text.lowercased().contains("not a search-volume"),
                "the ordinal caveat must travel with the number")
    }

    @Test func arbitrageIsCalledOutWhenPresent() {
        let text = ScoutNarrator.brief(for: opportunity(
            home: market("us", total: 0.4),
            best: market("br", total: 0.8),
            arbitrage: [ScoutArbitrage(country: "br", delta: 0.4)]))
        #expect(text.contains("BR"))
        #expect(text.contains("weaker incumbents"))
    }

    @Test func complaintsAppearWithRealCounts() {
        let text = ScoutNarrator.brief(for: opportunity(complaints: [
            ScoutComplaintTheme(label: "Pricing and paywalls", mentions: 27,
                                sampleQuotes: [], sourceApps: ["A"]),
        ]))
        #expect(text.contains("27 reviews"), "counts must be the measured tally")
    }

    @Test func counterCaseAlwaysCarriesTheProvenanceCaveat() {
        // Every brief, however strong, must state what the signals are not.
        for opp in [opportunity(), opportunity(best: market("us", total: 0.95))] {
            let text = ScoutNarrator.counterCase(for: opp)
            #expect(text.lowercased().contains("demand"))
            #expect(text.lowercased().contains("crowded"))
        }
    }

    @Test func absentInterestEvidenceIsTheFirstObjection() {
        let text = ScoutNarrator.counterCase(for: opportunity(
            best: market("us", hintRank: nil, noInterest: true)))
        #expect(text.contains("no evidence anyone searches"),
                "a keyword with no interest evidence must say so plainly")
    }

    @Test func nearEmptySerpIsFlaggedAsProbablyDead() {
        let text = ScoutNarrator.counterCase(for: opportunity(best: market("us", results: 3)))
        #expect(text.contains("dead keyword"))
    }

    @Test func entrenchedIncumbentsAreFlagged() {
        let text = ScoutNarrator.counterCase(for: opportunity(
            best: market("us", ratings: 250_000)))
        #expect(text.contains("250.0k"))
        #expect(text.contains("rarely displaced"))
    }

    @Test func dominatedMarketIsFlagged() {
        let text = ScoutNarrator.counterCase(for: opportunity(
            best: market("us", fragmentation: 0.1)))
        #expect(text.contains("hardest shape of market"))
    }

    @Test func missingComplaintsIsStatedNotGlossedOver() {
        let text = ScoutNarrator.counterCase(for: opportunity(complaints: []))
        #expect(text.contains("no specific unmet need"))
    }

    @Test func annotateFillsBothFieldsAndMarksProvider() {
        let annotated = ScoutNarrator.annotate([opportunity(), opportunity(keyword: "x")])
        #expect(annotated.count == 2)
        for item in annotated {
            #expect(item.brief?.isEmpty == false)
            #expect(item.counterCase?.isEmpty == false)
            // Not an AI provider: the text is assembled from measured fields.
            #expect(item.narrativeProvider == "orbion-deterministic")
        }
    }

    @Test func numberFormattingIsReadable() {
        #expect(ScoutNarrator.formatted(2_500_000) == "2.5m")
        #expect(ScoutNarrator.formatted(25_308) == "25.3k")
        #expect(ScoutNarrator.formatted(809) == "809")
    }
}
