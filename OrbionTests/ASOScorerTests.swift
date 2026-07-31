import Foundation
import Testing
@testable import Orbion
@testable import OrbionKit

private func makeApp(
    name: String = "Orbion",
    averageRating: Decimal? = nil,
    ratingCount: Int? = nil
) -> TrackedApp {
    TrackedApp(
        appStoreId: "1234567890",
        name: name,
        averageRating: averageRating,
        ratingCount: ratingCount,
        country: "us"
    )
}

@Test("score sections always sum to overall and overall is 0-100")
func scorer_sectionsSumToOverall() {
    let app = makeApp()
    let result = ASOScorer.score(for: app)
    let sum = result.sections.reduce(0) { $0 + $1.earned }
    #expect(sum == result.overall)
    #expect(result.overall >= 0)
    #expect(result.overall <= 100)
}

@Test("empty app earns nothing in keyword-driven sections")
func scorer_emptyAppZeroKeywordSections() {
    let app = makeApp()
    let result = ASOScorer.score(for: app)
    let titleSection = result.sections.first { $0.title == "Title keyword presence" }
    let descSection = result.sections.first { $0.title == "Description keyword density" }
    let coverageSection = result.sections.first { $0.title == "Top-10 coverage" }
    #expect(titleSection?.earned == 0)
    #expect(descSection?.earned == 0)
    #expect(coverageSection?.earned == 0)
}

@Test("ratings section rewards volume + quality")
func scorer_ratingsSectionScales() {
    let weak = makeApp(averageRating: 3.0, ratingCount: 5)
    let strong = makeApp(averageRating: 4.7, ratingCount: 50_000)
    let weakResult = ASOScorer.score(for: weak)
    let strongResult = ASOScorer.score(for: strong)
    let weakRatings = weakResult.sections.first { $0.title == "Ratings strength" }!
    let strongRatings = strongResult.sections.first { $0.title == "Ratings strength" }!
    #expect(strongRatings.earned > weakRatings.earned)
    #expect(strongRatings.earned == ASOScorer.weights.ratings)
}

@Test("lowestSection points at the weakest section")
func scorer_lowestSectionIsWeakest() {
    let app = makeApp(averageRating: 5.0, ratingCount: 100_000)
    let result = ASOScorer.score(for: app)
    let lowestRatio = result.lowestSection?.ratio ?? 1
    for section in result.sections {
        #expect(section.ratio >= lowestRatio)
    }
}

// MARK: - Section weights sanity

@Test("weights sum to 100")
func scorer_weightsSumTo100() {
    let w = ASOScorer.weights
    let sum = w.titleKeywords + w.descriptionDensity + w.top10Coverage + w.ratings + w.localization
    #expect(sum == 100)
}
