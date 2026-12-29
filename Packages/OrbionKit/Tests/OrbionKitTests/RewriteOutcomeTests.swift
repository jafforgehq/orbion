import Foundation
import SwiftData
import Testing
@testable import OrbionKit

@MainActor
struct RewriteOutcomeTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private let app = TrackedApp(appStoreId: "1", name: "Tracker", country: "us")
    private let start = Date.now.addingTimeInterval(-30 * 86_400)

    init() throws {
        let schema = Schema(OrbionSchema.allModels)
        container = try ModelContainer(for: schema, configurations:
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        context.insert(app)
        UserSettingsRepository.current(in: context).notificationsEnabled = false
    }

    private func observe(_ position: Int?, day: Double, country: String = "us", keyword: String = "run") throws {
        context.insert(KeywordRanking(keyword: keyword, country: country, position: position,
                                      isFound: position != nil, checkedAt: start.addingTimeInterval(day * 86_400), app: app))
        try context.save()
    }

    private func copy(_ keywords: [String] = ["run"], legacy: String? = nil) throws -> PendingMetadataChange {
        let data = legacy.map { Data($0.utf8) } ?? OutcomeScorer.captureBaseline(targetKeywords: keywords, app: app, at: start)
        let change = PendingMetadataChange(field: .title, candidateText: "Run", targetKeywords: keywords,
                                           baselineRanksJSON: data, copiedAt: start, adoptedAt: start, app: app)
        context.insert(change)
        try context.save()
        return change
    }

    private func score(_ change: PendingMetadataChange) async throws -> OutcomeReport? {
        await OutcomeScorer.score(in: context)
        return try change.outcomeJSON.map { try JSONDecoder().decode(OutcomeReport.self, from: $0) }
    }

    @Test func missingBaselineNeverBecomesAWin() async throws {
        let change = try copy()
        try observe(20, day: 6)
        try observe(5, day: 28)
        let result = try await score(change)
        #expect(result == nil)
        #expect(change.notifiedVerdictRaw == nil)
    }

    @Test func observedAbsenceCountsAndMissingTermsDoNot() async throws {
        try observe(nil, day: -1)
        let change = try copy(["RUN", "missing"])
        try observe(20, day: 6)
        try observe(1, day: 6, keyword: "missing")
        try observe(nil, day: 28)
        let result = try await score(change)
        let report = try #require(result)
        #expect(report.windows.map(\.days) == [7, 28])
        #expect(report.windows.map(\.avgDelta) == [-181, 0])
        #expect(report.windows.allSatisfy { $0.keywordsMeasured == 1 && $0.keywordsTotal == 2 })
        #expect(report.verdict == .inconclusive)
    }

    @Test func storefrontIsIsolatedAtBothEnds() async throws {
        try observe(100, day: -2)
        try observe(40, day: -1, country: "gb")
        let change = try copy()
        try observe(100, day: 5)
        try observe(20, day: 6, country: "gb")
        try observe(1, day: 14, country: "gb")
        let result = try await score(change)
        #expect(result?.windows.map(\.avgDelta) == [0])
        #expect(result?.verdict == .inconclusive)
    }

    @Test func foreignBaselineAloneIsNotUsable() async throws {
        try observe(100, day: -1, country: "gb")
        let change = try copy()
        try observe(20, day: 6)
        let result = try await score(change)
        #expect(result == nil)
    }

    @Test func legacyAmbiguityCannotResurrectCachedWin() async throws {
        let change = try copy(legacy: #"{"ranks":{"run":{}}}"#)
        change.outcomeJSON = try JSONEncoder().encode(OutcomeReport(
            computedAt: .now, windows: [], verdict: .worked, bestKeyword: "run", bestDelta: -181))
        #expect(change.verifiedOutcome == nil)
        try observe(20, day: 6)
        let result = try await score(change)
        #expect(result == nil)
    }

    @Test func legacyBaselineNeedsMatchingPreCopyObservation() async throws {
        try observe(30, day: -1)
        let change = try copy(legacy: #"{"ranks":{"run":{"position":30}}}"#)
        try observe(2, day: 1)
        try observe(35, day: 7)
        try observe(4, day: 14)
        let result = try await score(change)
        #expect(result?.windows.map(\.avgDelta) == [5, -26])
        #expect(result?.verdict == .worked)
    }

    @Test func legacyForeignPositionIsNotAcceptedAsLocal() async throws {
        try observe(20, day: -2)
        try observe(100, day: -1, country: "gb")
        let change = try copy(legacy: #"{"ranks":{"run":{"position":100}}}"#)
        try observe(20, day: 6)
        let result = try await score(change)
        #expect(result == nil)
    }

    @Test func verifiedOutcomesRemainVisibleAfterRetention() async throws {
        try observe(60, day: -1)
        let change = try copy()
        try observe(20, day: 28)
        _ = try await score(change)
        #expect(change.verifiedOutcome?.storefront == "us")
        #expect(change.verifiedOutcome?.bestDelta == -40)
        for row in app.rankings { context.delete(row) }
        try context.save()
        let result = try await score(change)
        #expect(result?.bestDelta == -40)
    }

    @Test func laterSearchDoesNotFillInAMissingCopyTimeReading() async throws {
        try observe(60, day: 1)
        let change = try copy()
        try observe(20, day: 6)
        let result = try await score(change)
        #expect(!OutcomeScorer.hasBaseline(change))
        #expect(result == nil)
    }
}
