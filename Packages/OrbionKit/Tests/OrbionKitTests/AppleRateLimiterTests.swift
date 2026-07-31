import Foundation
import Testing
@testable import OrbionKit

/// Driven by a virtual clock rather than real sleeps, so these assert the
/// bucket arithmetic exactly instead of racing wall-clock timing.
private final class VirtualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var t: TimeInterval = 0

    var now: TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return t
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        t += seconds
    }
}

struct AppleRateLimiterTests {

    private func makeLimiter(rate: Double) -> (AppleRateLimiter, VirtualClock) {
        let clock = VirtualClock()
        // Sleeping advances virtual time instead of blocking, so a "wait" is
        // observable without the test taking that long.
        let limiter = AppleRateLimiter(
            now: { clock.now },
            sleep: { seconds in clock.advance(seconds) },
            rateOverride: rate)
        return (limiter, clock)
    }

    @Test func burstIsAllowedThenThrottled() async throws {
        let (limiter, clock) = makeLimiter(rate: 1)
        let burst = AppleRateLimiter.Bucket.search.burst

        // The full burst should be spendable without any virtual time passing.
        for _ in 0..<Int(burst) {
            try await limiter.acquire(.search)
        }
        #expect(clock.now == 0, "burst capacity should not require waiting")

        // The next one has to wait for a token to regenerate.
        try await limiter.acquire(.search)
        #expect(clock.now > 0, "request beyond the burst must be throttled")
    }

    @Test func sustainedRateMatchesConfiguredSpacing() async throws {
        let (limiter, clock) = makeLimiter(rate: 2)  // 2 req/sec => 0.5s spacing
        let burst = Int(AppleRateLimiter.Bucket.search.burst)

        for _ in 0..<burst { try await limiter.acquire(.search) }
        let afterBurst = clock.now

        for _ in 0..<4 { try await limiter.acquire(.search) }
        let elapsed = clock.now - afterBurst

        #expect(abs(elapsed - 2.0) < 0.0001,
                "4 requests at 2/sec should span ~2s, got \(elapsed)")
    }

    @Test func tokensRefillOverTime() async throws {
        let (limiter, clock) = makeLimiter(rate: 1)
        for _ in 0..<Int(AppleRateLimiter.Bucket.search.burst) {
            try await limiter.acquire(.search)
        }
        #expect(await limiter.availableTokens(.search) < 1)

        clock.advance(3)
        #expect(await limiter.availableTokens(.search) >= 3)
    }

    @Test func refillIsCappedAtBurst() async throws {
        let (limiter, clock) = makeLimiter(rate: 1)
        try await limiter.acquire(.feed)
        clock.advance(10_000)
        let tokens = await limiter.availableTokens(.feed)
        #expect(tokens <= AppleRateLimiter.Bucket.feed.burst,
                "an idle bucket must not accumulate an unbounded burst")
    }

    @Test func bucketsAreIndependent() async throws {
        let (limiter, clock) = makeLimiter(rate: 1)
        for _ in 0..<Int(AppleRateLimiter.Bucket.search.burst) {
            try await limiter.acquire(.search)
        }
        let before = clock.now
        try await limiter.acquire(.feed)
        #expect(clock.now == before, "draining search must not throttle the feed bucket")
    }

    @Test func inferRoutesEachEndpointFamily() {
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://itunes.apple.com/search?term=x")) == .search)
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://itunes.apple.com/lookup?id=1")) == .search)
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://itunes.apple.com/us/rss/customerreviews/id=1/json")) == .feed)
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://rss.marketingtools.apple.com/api/v2/us/apps/top-free/25/apps.json")) == .feed)
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://api.appstoreconnect.apple.com/v1/apps")) == .appStoreConnect)
    }

    @Test func unknownHostGetsStrictestBucket() {
        #expect(AppleRateLimiter.Bucket.infer(from: nil) == .search)
        #expect(AppleRateLimiter.Bucket.infer(
            from: URL(string: "https://example.com/whatever")) == .search)
    }

    @Test func searchIsTheStrictestBucket() {
        // Guards the intent: if someone loosens search, this should fail loudly.
        #expect(AppleRateLimiter.Bucket.search.requestsPerSecond
                <= AppleRateLimiter.Bucket.feed.requestsPerSecond)
        #expect(abs(AppleRateLimiter.Bucket.search.requestsPerSecond - 20.0 / 60.0) < 0.0001,
                "search bucket should track Apple's ~20 calls/minute guidance")
    }

    @Test func cancellationIsHonouredWhileWaiting() async throws {
        let clock = VirtualClock()
        let limiter = AppleRateLimiter(
            now: { clock.now },
            sleep: { _ in try await Task.sleep(nanoseconds: 50_000_000) },
            rateOverride: 0.0001)  // effectively never refills

        for _ in 0..<Int(AppleRateLimiter.Bucket.search.burst) {
            try await limiter.acquire(.search)
        }

        let task = Task { try await limiter.acquire(.search) }
        task.cancel()

        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
