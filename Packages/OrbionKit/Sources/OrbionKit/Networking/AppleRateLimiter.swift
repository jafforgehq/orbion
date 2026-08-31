//
//  AppleRateLimiter.swift
//  OrbionKit
//
//  A token bucket in front of every Apple endpoint call.
//
//  Until now the sync layer only avoided *unnecessary* work (deduping keywords,
//  caching windows); nothing bounded the request rate itself. That was survivable
//  while a human drove the app, but the Scout pipeline issues a couple of hundred
//  requests per run and the MCP server lets an agent start those unattended. An
//  unthrottled fan-out is how an IP ends up blocked.
//
//  Buckets are per endpoint family because Apple's limits are not uniform: the
//  Search API is documented as roughly 20 calls/minute, while the public RSS
//  feeds tolerate more. One global bucket would either throttle the feeds
//  needlessly or let search calls through too fast.
//

import Foundation

public actor AppleRateLimiter {

    public enum Bucket: String, Sendable, CaseIterable {
        /// itunes.apple.com /search and /lookup.
        case search
        /// RSS customer reviews and the marketingtools chart feeds.
        case feed
        /// api.appstoreconnect.apple.com.
        case appStoreConnect
        /// api.ads.apple.com and its appleid.apple.com token endpoint. The
        /// popularity sweep needs only a handful of calls per storefront per
        /// month, so a strict rate costs nothing.
        case adsApi

        /// Sustained rate. Search is deliberately the strictest — Apple documents
        /// roughly 20 calls/minute for it.
        var requestsPerSecond: Double {
            switch self {
            case .search: return 20.0 / 60.0
            case .feed: return 1.0
            case .appStoreConnect: return 1.0
            case .adsApi: return 1.0
            }
        }

        /// Burst allowance, so a handful of interactive calls stay snappy.
        var burst: Double {
            switch self {
            case .search: return 5
            case .feed: return 10
            case .appStoreConnect: return 10
            case .adsApi: return 5
            }
        }

        /// Classify a request. Unknown hosts get the strictest bucket.
        public static func infer(from url: URL?) -> Bucket {
            guard let url, let host = url.host()?.lowercased() else { return .search }
            if host.contains("appstoreconnect") { return .appStoreConnect }
            if host == "api.ads.apple.com" || host == "appleid.apple.com" { return .adsApi }
            if host.contains("marketingtools") { return .feed }
            if url.path().contains("/rss/") { return .feed }
            return .search
        }
    }

    public static let shared = AppleRateLimiter()

    public typealias Clock = @Sendable () -> TimeInterval
    public typealias Sleeper = @Sendable (TimeInterval) async throws -> Void

    private var tokens: [Bucket: Double] = [:]
    private var lastRefill: [Bucket: TimeInterval] = [:]
    private let now: Clock
    private let sleep: Sleeper
    /// Overrides the per-bucket sustained rate; used by tests.
    private let rateOverride: Double?

    public init(
        now: @escaping Clock = { Date().timeIntervalSince1970 },
        sleep: @escaping Sleeper = { seconds in
            try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
        },
        rateOverride: Double? = nil
    ) {
        self.now = now
        self.sleep = sleep
        self.rateOverride = rateOverride
    }

    private func rate(_ bucket: Bucket) -> Double { rateOverride ?? bucket.requestsPerSecond }

    /// Wait until a request may be issued against `bucket`.
    ///
    /// Cooperative: honours task cancellation so a user cancelling a sync isn't
    /// left waiting out the backlog.
    public func acquire(_ bucket: Bucket) async throws {
        while true {
            try Task.checkCancellation()
            refill(bucket)
            let available = tokens[bucket] ?? bucket.burst
            if available >= 1 {
                tokens[bucket] = available - 1
                return
            }
            let deficit = 1 - available
            try await sleep(deficit / rate(bucket))
        }
    }

    private func refill(_ bucket: Bucket) {
        let current = now()
        guard let last = lastRefill[bucket] else {
            // First use starts with a full bucket so light interactive use is instant.
            tokens[bucket] = bucket.burst
            lastRefill[bucket] = current
            return
        }
        let elapsed = max(0, current - last)
        let refilled = (tokens[bucket] ?? bucket.burst) + elapsed * rate(bucket)
        tokens[bucket] = min(bucket.burst, refilled)
        lastRefill[bucket] = current
    }

    /// Remaining tokens, for tests and diagnostics.
    public func availableTokens(_ bucket: Bucket) -> Double {
        refill(bucket)
        return tokens[bucket] ?? bucket.burst
    }
}
