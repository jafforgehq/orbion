import Foundation
import Testing
@testable import OrbionKit

// MARK: - Fakes

private struct FakeSearch: ScoutSearchProviding {
    let byTerm: [String: [ItunesAppResult]]
    let failing: Set<String>
    let counter: Counter

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var calls: [(term: String, country: String)] = []
        func record(_ term: String, _ country: String) {
            lock.lock(); defer { lock.unlock() }
            calls.append((term, country))
        }
    }

    init(byTerm: [String: [ItunesAppResult]], failing: Set<String> = [], counter: Counter = Counter()) {
        self.byTerm = byTerm
        self.failing = failing
        self.counter = counter
    }

    func scoutSearch(term: String, country: String) async throws -> [ItunesAppResult] {
        counter.record(term, country)
        if failing.contains(country) { throw URLError(.timedOut) }
        return byTerm[term] ?? byTerm["*"] ?? []
    }
}

private struct FakeHints: ScoutHintsProviding {
    var terms: [String] = []
    func scoutHints(term: String, country: String) async -> [AppleHintSuggestion] {
        terms.enumerated().map { AppleHintSuggestion(term: $0.element, rank: $0.offset) }
    }
}

private struct FakeReviews: ScoutReviewsProviding {
    var reviews: [FetchedReview] = []
    var shouldFail = false
    func scoutReviews(appStoreId: String, country: String, pages: Int) async throws -> [FetchedReview] {
        if shouldFail { throw URLError(.badServerResponse) }
        return reviews
    }
}

private func review(_ body: String, rating: Int, id: String = UUID().uuidString) -> FetchedReview {
    FetchedReview(sourceReviewId: id, title: nil, body: body, rating: rating,
                  authorName: "u", appVersion: "1.0", submittedAt: .now)
}

// MARK: - Pipeline

struct ScoutPipelineTests {

    private func strongSerp() -> [ItunesAppResult] {
        (1...12).map { makeApp(id: $0, name: "Planner App \($0)", ratings: 500) }
    }

    @Test func narrowsToSurvivorsAndReportsTheCap() async throws {
        let search = FakeSearch(byTerm: ["*": strongSerp()])
        let pipeline = ScoutPipeline(
            search: search,
            hints: FakeHints(terms: (1...12).map { "candidate \($0)" }),
            reviews: FakeReviews())

        let config = ScoutConfig(
            maxCandidates: 10, triageSurvivors: 3,
            comparisonMarkets: ["us", "de"], mineTopN: 1,
            incumbentsPerKeyword: 1, reviewPagesPerApp: 1)
        let report = try await pipeline.run(
            seed: "planner", homeCountry: "us", config: config)

        #expect(report.opportunities.count == 3, "the beam must narrow to the configured survivors")
        #expect(report.candidatesConsidered == 10)
        #expect(report.limitations.contains { $0.contains("top 3") },
                "a capped run must disclose the cap, not present itself as exhaustive")
    }

    @Test func opportunitiesAreRankedByBestMarket() async throws {
        let pipeline = ScoutPipeline(
            search: FakeSearch(byTerm: ["*": strongSerp()]),
            hints: FakeHints(terms: ["alpha", "beta", "gamma"]),
            reviews: FakeReviews())

        let report = try await pipeline.run(
            seed: "seed", homeCountry: "us",
            config: ScoutConfig(maxCandidates: 5, triageSurvivors: 5,
                                comparisonMarkets: ["de"], mineTopN: 0))

        let scores = report.opportunities.map(\.best.score.total)
        #expect(scores == scores.sorted(by: >), "results must be ordered best-first")
    }

    @Test func requestCountIsReportedHonestly() async throws {
        let counter = FakeSearch.Counter()
        let pipeline = ScoutPipeline(
            search: FakeSearch(byTerm: ["*": strongSerp()], counter: counter),
            hints: FakeHints(terms: ["one"]),
            reviews: FakeReviews())

        let report = try await pipeline.run(
            seed: "seed", homeCountry: "us",
            config: ScoutConfig(maxCandidates: 2, triageSurvivors: 1,
                                comparisonMarkets: ["de"], mineTopN: 0))

        #expect(report.requestCount >= counter.calls.count,
                "reported cost must not understate the searches actually issued")
    }

    @Test func unreachableMarketIsRecordedNotSilentlyDropped() async throws {
        let pipeline = ScoutPipeline(
            search: FakeSearch(byTerm: ["*": strongSerp()], failing: ["jp"]),
            hints: FakeHints(terms: ["one"]),
            reviews: FakeReviews())

        let report = try await pipeline.run(
            seed: "seed", homeCountry: "us",
            config: ScoutConfig(maxCandidates: 2, triageSurvivors: 1,
                                comparisonMarkets: ["jp"], mineTopN: 0))

        #expect(report.limitations.contains { $0.contains("JP") },
                "a market that could not be checked must be disclosed")
        #expect(!report.opportunities.isEmpty, "one bad market must not fail the run")
    }

    @Test func missingHintsFallsBackToNGramExpansion() async throws {
        let serp = [
            makeApp(id: 1, name: "Budget Planner Pro"),
            makeApp(id: 2, name: "Budget Planner Lite"),
        ]
        let pipeline = ScoutPipeline(
            search: FakeSearch(byTerm: ["*": serp]),
            hints: FakeHints(terms: []),  // endpoint gave us nothing
            reviews: FakeReviews())

        let report = try await pipeline.run(
            seed: "budget", homeCountry: "us",
            config: ScoutConfig(maxCandidates: 10, triageSurvivors: 5,
                                comparisonMarkets: [], mineTopN: 0))

        #expect(report.opportunities.count > 1,
                "expansion must still work when the undocumented hints endpoint is silent")
        #expect(report.limitations.contains { $0.lowercased().contains("suggestion") })
        #expect(report.opportunities.contains { $0.source == .serpNGram })
    }

    @Test func complaintsAreAttachedToMinedOpportunities() async throws {
        let reviews = FakeReviews(reviews: [
            review("The paywall is absurd, everything costs money", rating: 1),
            review("Way too expensive for what it does", rating: 2),
            review("Love it", rating: 5),
        ])
        let pipeline = ScoutPipeline(
            search: FakeSearch(byTerm: ["*": strongSerp()]),
            hints: FakeHints(terms: ["one"]),
            reviews: reviews)

        let report = try await pipeline.run(
            seed: "seed", homeCountry: "us",
            config: ScoutConfig(maxCandidates: 2, triageSurvivors: 1,
                                comparisonMarkets: [], mineTopN: 1,
                                incumbentsPerKeyword: 1, reviewPagesPerApp: 1))

        let mined = try #require(report.opportunities.first)
        #expect(mined.complaints.contains { $0.label == "Pricing and paywalls" })
    }

    @Test func cancellationStopsTheRun() async throws {
        let pipeline = ScoutPipeline(
            search: FakeSearch(byTerm: ["*": strongSerp()]),
            hints: FakeHints(terms: (1...40).map { "c\($0)" }),
            reviews: FakeReviews())

        let task = Task {
            try await pipeline.run(
                seed: "seed", homeCountry: "us",
                config: ScoutConfig(maxCandidates: 40, triageSurvivors: 20))
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func progressAdvancesMonotonically() async throws {
        final class Box: @unchecked Sendable {
            private let lock = NSLock()
            private(set) var values: [Double] = []
            func add(_ v: Double) { lock.lock(); values.append(v); lock.unlock() }
        }
        let box = Box()
        let pipeline = ScoutPipeline(
            search: FakeSearch(byTerm: ["*": strongSerp()]),
            hints: FakeHints(terms: ["a", "b"]),
            reviews: FakeReviews())

        _ = try await pipeline.run(
            seed: "seed", homeCountry: "us",
            config: ScoutConfig(maxCandidates: 3, triageSurvivors: 2,
                                comparisonMarkets: ["de"], mineTopN: 1,
                                incumbentsPerKeyword: 1, reviewPagesPerApp: 1),
            progress: { _, value in box.add(value) })

        #expect(box.values == box.values.sorted(), "progress must never go backwards")
        #expect(box.values.last == 1.0)
    }

    @Test func estimateCoversTheStagesItClaims() {
        let config = ScoutConfig(
            maxCandidates: 40, triageSurvivors: 8,
            comparisonMarkets: ["us", "gb", "de", "br", "jp"],
            mineTopN: 4, incumbentsPerKeyword: 3, reviewPagesPerApp: 2)
        let estimate = config.estimatedRequests(otherMarkets: 4)

        #expect(estimate > config.maxCandidates,
                "the estimate must account for more than the triage stage")
        #expect(estimate == 2 + 40 + 8 * 4 * 2 + 4 * 3 * 2)
    }
}
