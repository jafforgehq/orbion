//
//  ScoutPipeline.swift
//  OrbionKit
//
//  The autonomous opportunity scout: one seed keyword in, ranked build briefs out.
//
//  Shape is a beam search, not a crawl. Each stage narrows the candidate set so
//  the expensive work (multi-market sweeps, review mining) only ever touches
//  survivors:
//
//     expand  ->  triage  ->  deepen  ->  mine  ->  synthesize
//     ~2 reqs     N reqs      S x M       K x I     0 network
//
//  Every request passes through AppleRateLimiter, so a run takes minutes. That is
//  the intended shape: it is started and then collected later, which is also why
//  progress is reported and cancellation is honoured at every stage boundary.
//
//  TRUTHFULNESS CONTRACT
//  The pipeline returns only measured values. Language models are invited to
//  write *prose* about those values (see ScoutNarrator) and are never permitted
//  to produce a number, a keyword, or a market. Anything the run could not
//  measure is recorded in `limitations` so a partial run cannot read as a
//  complete one.
//

import Foundation

// MARK: - Injection points

public protocol ScoutSearchProviding: Sendable {
    func scoutSearch(term: String, country: String) async throws -> [ItunesAppResult]
}

public protocol ScoutHintsProviding: Sendable {
    func scoutHints(term: String, country: String) async -> [AppleHintSuggestion]
}

public protocol ScoutReviewsProviding: Sendable {
    func scoutReviews(appStoreId: String, country: String, pages: Int) async throws -> [FetchedReview]
}

extension iTunesSearchClient: ScoutSearchProviding {
    public func scoutSearch(term: String, country: String) async throws -> [ItunesAppResult] {
        try await search(term: term, country: country).results
    }
}

extension AppleHintsClient: ScoutHintsProviding {
    public func scoutHints(term: String, country: String) async -> [AppleHintSuggestion] {
        await hints(for: term, country: country)
    }
}

extension iTunesReviewsClient: ScoutReviewsProviding {
    public func scoutReviews(appStoreId: String, country: String, pages: Int) async throws -> [FetchedReview] {
        try await fetchRecent(appStoreId: appStoreId, country: country, pageCount: pages)
    }
}

// MARK: - Results

public struct ScoutMarketResult: Codable, Sendable, Hashable {
    public let country: String
    public let verdictRaw: String
    public let verdictReason: String
    public let score: DiscoveryScore
    public let resultCount: Int
    public let top10AvgRatingCount: Double?
    public let hintRank: Int?

    public var verdict: ResearchVerdict { ResearchVerdict(rawValue: verdictRaw) ?? .workable }
}

public struct ScoutArbitrage: Codable, Sendable, Hashable {
    public let country: String
    /// How much more enterable than the home market, 0...1.
    public let delta: Double
}

public struct ScoutOpportunity: Codable, Sendable {
    public let keyword: String
    public let sourceRaw: String
    public let home: ScoutMarketResult
    public let markets: [ScoutMarketResult]
    public let best: ScoutMarketResult
    public let arbitrage: [ScoutArbitrage]
    public let complaints: [ScoutComplaintTheme]
    public var brief: String?
    public var counterCase: String?
    public var narrativeProvider: String?

    public var source: KeywordCandidate.Source {
        KeywordCandidate.Source(rawValue: sourceRaw) ?? .seed
    }
}

public struct ScoutReport: Codable, Sendable {
    public let seed: String
    public let homeCountry: String
    public let markets: [String]
    public let opportunities: [ScoutOpportunity]
    public let candidatesConsidered: Int
    public let requestCount: Int
    /// Everything the run could not do. Never empty by accident — a capped or
    /// degraded run must say so rather than presenting itself as exhaustive.
    public let limitations: [String]
}

// MARK: - Configuration

public struct ScoutConfig: Sendable {
    public var maxCandidates: Int
    public var triageSurvivors: Int
    /// Markets swept in addition to the home market.
    public var comparisonMarkets: [String]
    public var mineTopN: Int
    public var incumbentsPerKeyword: Int
    public var reviewPagesPerApp: Int

    public init(
        maxCandidates: Int = 40,
        triageSurvivors: Int = 16,
        comparisonMarkets: [String] = ["us", "gb", "de", "br", "jp"],
        mineTopN: Int = 8,
        incumbentsPerKeyword: Int = 3,
        reviewPagesPerApp: Int = 2
    ) {
        self.maxCandidates = maxCandidates
        self.triageSurvivors = triageSurvivors
        self.comparisonMarkets = comparisonMarkets
        self.mineTopN = mineTopN
        self.incumbentsPerKeyword = incumbentsPerKeyword
        self.reviewPagesPerApp = reviewPagesPerApp
    }

    /// Worst-case request count, so callers can show an honest cost estimate
    /// before starting rather than discovering it mid-run.
    public func estimatedRequests(otherMarkets: Int) -> Int {
        let expand = 2
        let triage = maxCandidates
        let deepen = triageSurvivors * otherMarkets * 2  // search + hints per market
        let mine = mineTopN * incumbentsPerKeyword * reviewPagesPerApp
        return expand + triage + deepen + mine
    }
}

// MARK: - Pipeline

public actor ScoutPipeline {

    public typealias ProgressHandler = @Sendable (ScoutStage, Double) -> Void

    private let search: any ScoutSearchProviding
    private let hints: any ScoutHintsProviding
    private let reviews: any ScoutReviewsProviding
    private var requestCount = 0
    private var limitations: [String] = []

    public init(
        search: any ScoutSearchProviding = iTunesSearchClient.shared,
        hints: any ScoutHintsProviding = AppleHintsClient.shared,
        reviews: any ScoutReviewsProviding = iTunesReviewsClient.shared
    ) {
        self.search = search
        self.hints = hints
        self.reviews = reviews
    }

    private func note(_ limitation: String) {
        guard !limitations.contains(limitation) else { return }
        limitations.append(limitation)
    }

    public func run(
        seed: String,
        homeCountry: String,
        config: ScoutConfig = ScoutConfig(),
        progress: ProgressHandler? = nil
    ) async throws -> ScoutReport {
        requestCount = 0
        limitations = []

        let home = homeCountry.lowercased()
        let others = config.comparisonMarkets
            .map { $0.lowercased() }
            .filter { $0 != home }

        // ---- 1. Expand -------------------------------------------------------
        progress?(.expanding, 0)
        let candidates = try await expand(seed: seed, country: home, config: config)
        progress?(.expanding, ScoutStage.expanding.completionFraction)

        // ---- 2. Triage -------------------------------------------------------
        var triaged: [(candidate: KeywordCandidate, result: KeywordResearchResult, score: DiscoveryScore)] = []
        for (index, candidate) in candidates.enumerated() {
            try Task.checkCancellation()
            guard let analysis = try await analyze(candidate.term, country: home) else { continue }
            let score = DiscoveryScorer.score(DiscoveryInput(
                competitorWeakness: analysis.scores.competitorWeakness,
                titleMatchRatio: analysis.stats.top10TitleMatchRatio,
                incumbentConcentration: analysis.stats.incumbentConcentration,
                resultCount: analysis.resultCount,
                hintRank: candidate.hintRank,
                hintMarketCount: candidate.hintRank == nil ? 0 : 1,
                marketsChecked: 1))
            triaged.append((candidate, analysis, score))
            progress?(.triaging, fraction(
                from: .expanding, to: .triaging,
                done: Double(index + 1), total: Double(candidates.count)))
        }

        let survivors = triaged
            .sorted { $0.score.total > $1.score.total }
            .prefix(config.triageSurvivors)
        if triaged.count > survivors.count {
            note("Only the top \(survivors.count) of \(triaged.count) triaged keywords were swept across markets.")
        }

        // ---- 3. Deepen -------------------------------------------------------
        var opportunities: [ScoutOpportunity] = []
        for (index, survivor) in survivors.enumerated() {
            try Task.checkCancellation()
            let opportunity = try await deepen(
                survivor: survivor, home: home, others: others)
            opportunities.append(opportunity)
            progress?(.deepening, fraction(
                from: .triaging, to: .deepening,
                done: Double(index + 1), total: Double(survivors.count)))
        }
        opportunities.sort { $0.best.score.total > $1.best.score.total }

        // ---- 4. Mine ---------------------------------------------------------
        let toMine = min(config.mineTopN, opportunities.count)
        if opportunities.count > toMine {
            note("Competitor reviews were mined for the top \(toMine) opportunities only.")
        }
        for index in 0..<toMine {
            try Task.checkCancellation()
            let mined = try await mine(
                opportunity: opportunities[index], config: config)
            opportunities[index] = mined
            progress?(.mining, fraction(
                from: .deepening, to: .mining,
                done: Double(index + 1), total: Double(max(1, toMine))))
        }

        // ---- 5. Synthesize ---------------------------------------------------
        // Deterministic: the brief is assembled from measured fields only, so no
        // figure in the output can have been invented. See ScoutNarrator.
        progress?(.synthesizing, ScoutStage.mining.completionFraction)
        opportunities = ScoutNarrator.annotate(opportunities)
        progress?(.done, 1.0)

        return ScoutReport(
            seed: seed,
            homeCountry: home,
            markets: [home] + others,
            opportunities: opportunities,
            candidatesConsidered: candidates.count,
            requestCount: requestCount,
            limitations: limitations)
    }

    // MARK: Stages

    private func expand(
        seed: String, country: String, config: ScoutConfig
    ) async throws -> [KeywordCandidate] {
        let suggestions: [AppleHintSuggestion]
        if AppleHintsClient.supports(country: country) {
            suggestions = await hints.scoutHints(term: seed, country: country)
            requestCount += 1
            if suggestions.isEmpty {
                note("Apple returned no search suggestions for \"\(seed)\"; expansion used ranking-app titles only.")
            }
        } else {
            suggestions = []
            note("No App Store suggestion storefront is mapped for \(country.uppercased()); expansion used ranking-app titles only.")
        }

        let seedResults = (try? await searchCounted(term: seed, country: country)) ?? []
        let grams = KeywordExpander.nGrams(from: seedResults, seed: seed)

        return KeywordExpander.merge(
            seed: seed, hints: suggestions, nGrams: grams, limit: config.maxCandidates)
    }

    private func deepen(
        survivor: (candidate: KeywordCandidate, result: KeywordResearchResult, score: DiscoveryScore),
        home: String,
        others: [String]
    ) async throws -> ScoutOpportunity {
        let homeMarket = ScoutMarketResult(
            country: home,
            verdictRaw: survivor.result.verdict.rawValue,
            verdictReason: survivor.result.verdictReason,
            score: survivor.score,
            resultCount: survivor.result.resultCount,
            top10AvgRatingCount: survivor.result.stats.top10AvgRatingCount,
            hintRank: survivor.candidate.hintRank)

        var markets: [ScoutMarketResult] = [homeMarket]
        var hintMarkets = survivor.candidate.hintRank == nil ? 0 : 1
        var checked = 1

        for country in others {
            try Task.checkCancellation()
            var hintRank: Int?
            if AppleHintsClient.supports(country: country) {
                hintRank = (await hints.scoutHints(term: survivor.candidate.term, country: country))
                    .first?.rank
                requestCount += 1
                if hintRank != nil { hintMarkets += 1 }
            }
            checked += 1

            guard let analysis = try await analyze(survivor.candidate.term, country: country) else {
                note("\(country.uppercased()) could not be checked for \"\(survivor.candidate.term)\".")
                continue
            }
            let score = DiscoveryScorer.score(DiscoveryInput(
                competitorWeakness: analysis.scores.competitorWeakness,
                titleMatchRatio: analysis.stats.top10TitleMatchRatio,
                incumbentConcentration: analysis.stats.incumbentConcentration,
                resultCount: analysis.resultCount,
                hintRank: hintRank,
                hintMarketCount: hintMarkets,
                marketsChecked: checked))
            markets.append(ScoutMarketResult(
                country: country,
                verdictRaw: analysis.verdict.rawValue,
                verdictReason: analysis.verdictReason,
                score: score,
                resultCount: analysis.resultCount,
                top10AvgRatingCount: analysis.stats.top10AvgRatingCount,
                hintRank: hintRank))
        }

        let best = markets.max { $0.score.total < $1.score.total } ?? homeMarket
        let arbitrage = DiscoveryScorer.arbitrage(
            reference: (home, homeMarket.score),
            others: markets.filter { $0.country != home }.map { ($0.country, $0.score) })

        return ScoutOpportunity(
            keyword: survivor.candidate.term,
            sourceRaw: survivor.candidate.source.rawValue,
            home: homeMarket,
            markets: markets,
            best: best,
            arbitrage: arbitrage.map { ScoutArbitrage(country: $0.country, delta: $0.delta) },
            complaints: [],
            brief: nil,
            counterCase: nil,
            narrativeProvider: nil)
    }

    private func mine(
        opportunity: ScoutOpportunity, config: ScoutConfig
    ) async throws -> ScoutOpportunity {
        let country = opportunity.best.country
        guard let incumbents = try? await searchCounted(
            term: opportunity.keyword, country: country), !incumbents.isEmpty else {
            return opportunity
        }

        var gathered: [(review: FetchedReview, appName: String)] = []
        for app in incumbents.prefix(config.incumbentsPerKeyword) {
            try Task.checkCancellation()
            do {
                let fetched = try await reviews.scoutReviews(
                    appStoreId: String(app.trackId),
                    country: country,
                    pages: config.reviewPagesPerApp)
                requestCount += config.reviewPagesPerApp
                gathered.append(contentsOf: fetched.map { ($0, app.trackName) })
            } catch {
                note("Reviews for \(app.trackName) in \(country.uppercased()) could not be fetched.")
            }
        }

        var updated = opportunity
        let themes = ComplaintMiner.mine(reviews: gathered)
        if gathered.isEmpty {
            // An absent complaint list must never read as "incumbents have no
            // problems" when the truth is that no reviews came back at all.
            note("No reviews were available for the incumbents of \"\(opportunity.keyword)\" in \(country.uppercased()); no complaint themes could be mined.")
        } else if themes.isEmpty {
            note("No recurring complaint themes met the threshold for \"\(opportunity.keyword)\".")
        }
        updated = ScoutOpportunity(
            keyword: opportunity.keyword,
            sourceRaw: opportunity.sourceRaw,
            home: opportunity.home,
            markets: opportunity.markets,
            best: opportunity.best,
            arbitrage: opportunity.arbitrage,
            complaints: themes,
            brief: opportunity.brief,
            counterCase: opportunity.counterCase,
            narrativeProvider: opportunity.narrativeProvider)
        return updated
    }

    // MARK: Helpers

    private func searchCounted(term: String, country: String) async throws -> [ItunesAppResult] {
        requestCount += 1
        return try await search.scoutSearch(term: term, country: country)
    }

    private func analyze(_ term: String, country: String) async throws -> KeywordResearchResult? {
        do {
            let results = try await searchCounted(term: term, country: country)
            return KeywordResearchAnalyzer.analyze(
                keyword: term, country: country, results: results)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return nil
        }
    }

    private func fraction(
        from previous: ScoutStage, to current: ScoutStage, done: Double, total: Double
    ) -> Double {
        guard total > 0 else { return current.completionFraction }
        let span = current.completionFraction - previous.completionFraction
        return previous.completionFraction + span * min(1, done / total)
    }
}
