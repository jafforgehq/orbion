//
//  OrbionTests.swift
//  OrbionTests
//

import Foundation
import Testing
@testable import Orbion
@testable import OrbionKit

// MARK: - AdoptionDetector.normalize

@Test("normalize lowercases and collapses whitespace")
func adoption_normalize_collapsesWhitespace() {
    #expect(AdoptionDetector.normalize("  Foo   Bar\n  Baz ") == "foo bar baz")
    #expect(AdoptionDetector.normalize("Already Clean Text") == "already clean text")
    #expect(AdoptionDetector.normalize("") == "")
}

// MARK: - AdoptionDetector.matches

@Test("matches returns true for verbatim substring")
func adoption_matches_verbatim() {
    #expect(AdoptionDetector.matches(
        candidate: "Track ranks like a pro",
        in: "MyApp - Track ranks like a pro across markets"
    ))
}

@Test("matches is case-insensitive and whitespace-tolerant")
func adoption_matches_caseAndWhitespace() {
    #expect(AdoptionDetector.matches(
        candidate: "Barcode Scanner Pro",
        in: "BARCODE  scanner   pro!"
    ))
}

@Test("matches falls back to half-prefix when full text drifted")
func adoption_matches_halfPrefix() {
    let candidate = "Barcode scanner with batch and history"
    let live = "MyApp: Barcode scanner with batch - totally different second half"
    #expect(AdoptionDetector.matches(candidate: candidate, in: live))
}

@Test("matches returns false when neither full nor half-prefix is present")
func adoption_matches_noMatch() {
    #expect(!AdoptionDetector.matches(
        candidate: "Find what to build",
        in: "Completely unrelated subtitle here"
    ))
}

@Test("matches returns false on empty candidate")
func adoption_matches_emptyCandidate() {
    #expect(!AdoptionDetector.matches(candidate: "", in: "Anything"))
    #expect(!AdoptionDetector.matches(candidate: "   ", in: "Anything"))
}

@Test("matches handles candidate that is a prefix substring of live")
func adoption_matches_prefixOnly() {
    #expect(AdoptionDetector.matches(
        candidate: "Productivity timer",
        in: "Productivity timer for makers - focus and flow"
    ))
}

@Test("matches handles short candidate that is not in live text")
func adoption_matches_shortCandidateNoMatch() {
    #expect(!AdoptionDetector.matches(
        candidate: "todo list maker",
        in: "Habit tracker daily streaks"
    ))
}

@Test("matches uses middle-slice fallback for long edited descriptions")
func adoption_matches_longDescriptionMiddleSlice() {
    // Mimics a description rewrite where the user kept the body but rewrote
    // the opening paragraph. Half-prefix would miss this, middle slice wins.
    let candidate = String(repeating: "alpha ", count: 5) +
        "this distinctive middle-of-description phrase appears here " +
        String(repeating: "beta ", count: 30)
    let live = "Totally different opening paragraph. " +
        "this distinctive middle-of-description phrase appears here " +
        "and the rest of the body continues onward."
    #expect(AdoptionDetector.matches(candidate: candidate, in: live))
}

@Test("long candidate with no overlap still returns false")
func adoption_matches_longCandidateNoOverlap() {
    let candidate = String(repeating: "completely unique phrasing here ", count: 8)
    let live = String(repeating: "wholly different content body ", count: 8)
    #expect(!AdoptionDetector.matches(candidate: candidate, in: live))
}

// MARK: - OutcomeScorer.verdict thresholds

@Test("verdict declares worked when avg delta is at or below -3")
func outcome_verdict_worked() {
    #expect(OutcomeScorer.verdict(forAvgDelta: -3.0) == .worked)
    #expect(OutcomeScorer.verdict(forAvgDelta: -10.0) == .worked)
    #expect(OutcomeScorer.verdict(forAvgDelta: -3.01) == .worked)
}

@Test("verdict declares regressed when avg delta is at or above +3")
func outcome_verdict_regressed() {
    #expect(OutcomeScorer.verdict(forAvgDelta: 3.0) == .regressed)
    #expect(OutcomeScorer.verdict(forAvgDelta: 12.5) == .regressed)
}

@Test("verdict is inconclusive between thresholds")
func outcome_verdict_inconclusive() {
    #expect(OutcomeScorer.verdict(forAvgDelta: 0) == .inconclusive)
    #expect(OutcomeScorer.verdict(forAvgDelta: 2.99) == .inconclusive)
    #expect(OutcomeScorer.verdict(forAvgDelta: -2.99) == .inconclusive)
    #expect(OutcomeScorer.verdict(forAvgDelta: 1) == .inconclusive)
    #expect(OutcomeScorer.verdict(forAvgDelta: -1) == .inconclusive)
}

// MARK: - MetadataChangeField metadata

@Test("auto-detectable fields are exactly title and description")
func field_isAutoDetectable_correctlyClassified() {
    #expect(MetadataChangeField.title.isAutoDetectable)
    #expect(MetadataChangeField.description.isAutoDetectable)
    #expect(!MetadataChangeField.subtitle.isAutoDetectable)
    #expect(!MetadataChangeField.keywords.isAutoDetectable)
}

@Test("MetadataChangeField rawValues align with MetadataRewriter.Field")
func field_rawValuesAlignAcrossLayers() {
    // The Rewriter sheet bridges by rawValue; this test guards against drift.
    for f in MetadataChangeField.allCases {
        #expect(MetadataRewriter.Field(rawValue: f.rawValue) != nil)
    }
    for f in MetadataRewriter.Field.allCases {
        #expect(MetadataChangeField(rawValue: f.rawValue) != nil)
    }
}

// MARK: - OutcomeReport encoding round-trip

@Test("OutcomeReport survives JSON round-trip")
func outcome_codable_roundTrip() throws {
    let report = OutcomeReport(
        computedAt: Date(timeIntervalSince1970: 1_700_000_000),
        windows: [
            .init(days: 7, avgDelta: -2.5, keywordsImproved: 2, keywordsTotal: 3),
            .init(days: 14, avgDelta: -5.0, keywordsImproved: 3, keywordsTotal: 3),
        ],
        verdict: .worked,
        bestKeyword: "barcode scanner",
        bestDelta: -7
    )
    let data = try JSONEncoder().encode(report)
    let decoded = try JSONDecoder().decode(OutcomeReport.self, from: data)
    #expect(decoded.verdict == .worked)
    #expect(decoded.windows.count == 2)
    #expect(decoded.bestKeyword == "barcode scanner")
    #expect(decoded.bestDelta == -7)
    #expect(decoded.windows[1].avgDelta == -5.0)
}
