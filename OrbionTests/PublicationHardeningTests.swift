import Foundation
import SwiftData
import Testing
@testable import Orbion
@testable import OrbionKit

@Test("retry policy only retries transient Apple responses")
func retryPolicy_transientResponsesOnly() {
    #expect(AppleRequestRetry.shouldRetry(statusCode: 429))
    #expect(AppleRequestRetry.shouldRetry(statusCode: 500))
    #expect(AppleRequestRetry.shouldRetry(statusCode: 503))
    #expect(!AppleRequestRetry.shouldRetry(statusCode: 404))
    #expect(!AppleRequestRetry.shouldRetry(statusCode: 422))
}

@Test("legacy demand-index rows remain readable as SERP competition signals")
func popularityProvider_legacyRawValueMapsToCorrectedSignal() {
    let sample = KeywordPopularity(
        keyword: "focus timer",
        country: "us",
        popularityScore: 42
    )
    sample.providerRaw = "orbion_demand_index"

    #expect(sample.provider == .serpCompetitionSignal)
}

@Test("SERP signal is a bounded calculation from the observed response")
func serpCompetitionSignal_isBounded() {
    let empty = SERPCompetitionScorer.score(keyword: "focus", results: [])

    #expect(empty.total == 0)
    #expect((0...100).contains(empty.total))
}

@Test("Lookup never retries a missing storefront through the US storefront")
func lookup_missingStorefrontDoesNotFallBackToUS() async throws {
    let recorder = RequestRecorder()
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [LookupURLProtocolStub.self]
    LookupURLProtocolStub.handler = { request in
        await recorder.record(request)
        let response = HTTPURLResponse(
            url: try #require(request.url),
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(#"{"resultCount":0,"results":[]}"#.utf8))
    }
    defer { LookupURLProtocolStub.handler = nil }

    let client = iTunesLookupClient(session: URLSession(configuration: configuration))
    do {
        _ = try await client.lookup(appStoreId: "123456789", country: "de")
        Issue.record("Expected the requested storefront to report the listing as missing")
    } catch let error as ItunesError {
        guard case .notFound(let appStoreId, let country) = error else {
            Issue.record("Expected notFound, received \(error)")
            return
        }
        #expect(appStoreId == "123456789")
        #expect(country == "de")
    }

    let countries = await recorder.countries
    #expect(countries == ["de"])
}

@Test("Official Apple chart responses preserve Apple's exact order and source URL")
@MainActor
func appleCharts_preserveOfficialOrderAndSource() async throws {
    let recorder = ChartRequestRecorder()
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ChartsURLProtocolStub.self]
    ChartsURLProtocolStub.handler = { request in
        await recorder.record(request)
        let response = HTTPURLResponse(
            url: try #require(request.url),
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        let json = #"{"feed":{"updated":"Thu, 16 Jul 2026 12:00:00 +0000","results":[{"artistName":"Second Developer","id":"222","name":"Apple First","releaseDate":"2026-07-01","artworkUrl100":"https://example.com/first.png","url":"https://apps.apple.com/us/app/id222"},{"artistName":"First Developer","id":"111","name":"Apple Second","releaseDate":"2026-06-01","artworkUrl100":"https://example.com/second.png","url":"https://apps.apple.com/us/app/id111"}]}}"#
        return (response, Data(json.utf8))
    }
    defer { ChartsURLProtocolStub.handler = nil }

    let client = AppleChartsClient(session: URLSession(configuration: configuration))
    let feed = try await client.fetch(country: "US", kind: .topFree, limit: 10)

    #expect(feed.country == "us")
    #expect(feed.kind == .topFree)
    #expect(feed.entries.map { $0.appStoreId } == ["222", "111"])
    #expect(feed.entries.map { $0.position } == [1, 2])
    #expect(feed.sourceURL.absoluteString == "https://rss.marketingtools.apple.com/api/v2/us/apps/top-free/10/apps.json")
    #expect(await recorder.paths == ["/api/v2/us/apps/top-free/10/apps.json"])
}

@Test("Cancelling an Apple chart request remains a cancellation, not a network error")
@MainActor
func appleCharts_preserveCancellation() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [CancelledURLProtocolStub.self]
    let client = AppleChartsClient(session: URLSession(configuration: configuration))

    do {
        _ = try await client.fetch(country: "us", kind: .topFree, limit: 10)
        Issue.record("Expected cancellation")
    } catch is CancellationError {
        // Expected: view/window transitions cancel SwiftUI tasks normally.
    } catch {
        Issue.record("Expected CancellationError, received \(error)")
    }
}

@Test("Chart history deduplicates an unchanged Apple feed and honors raw-payload privacy")
@MainActor
func appleCharts_deduplicateAndHonorRetention() throws {
    let schema = Schema(OrbionSchema.allModels)
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: schema, configurations: [configuration])
    let context = container.mainContext
    let settings = UserSettings(retainRawSourcePayloads: false)
    context.insert(settings)

    let source = try #require(URL(string: "https://rss.marketingtools.apple.com/api/v2/us/apps/top-paid/10/apps.json"))
    let updatedAt = Date(timeIntervalSince1970: 1_752_667_200)
    let feed = AppleChartFeed(
        country: "us",
        kind: .topPaid,
        sourceURL: source,
        updatedAt: updatedAt,
        entries: [
            .init(appStoreId: "10", position: 1, name: "First", developerName: nil, artworkURL: nil, appStoreURL: nil, releaseDate: nil),
            .init(appStoreId: "20", position: 2, name: "Second", developerName: nil, artworkURL: nil, appStoreURL: nil, releaseDate: nil),
        ],
        raw: Data("private source payload".utf8)
    )

    let first = try AppleChartRecorder.record(feed, in: context, settings: settings)
    let second = try AppleChartRecorder.record(feed, in: context, settings: settings)
    let snapshots = try context.fetch(FetchDescriptor<AppleChartSnapshot>())

    #expect(first.id == second.id)
    #expect(snapshots.count == 1)
    #expect(snapshots.first?.rawJSON == nil)
    #expect(snapshots.first?.entries.sorted(by: { $0.position < $1.position }).map(\.externalAppStoreId) == ["10", "20"])
}

@Test("Apple chart history remains scoped to one storefront and Apple's chart kind")
@MainActor
func appleCharts_historyIsScopedAndTimeOrdered() throws {
    let schema = Schema(OrbionSchema.allModels)
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: schema, configurations: [configuration])
    let context = container.mainContext
    let source = try #require(URL(string: "https://rss.marketingtools.apple.com/api/v2/us/apps/top-free/50/apps.json"))
    let earlier = AppleChartSnapshot(
        country: "us",
        chartKind: .topFree,
        sourceURL: source,
        fetchedAt: Date(timeIntervalSince1970: 100)
    )
    let later = AppleChartSnapshot(
        country: "us",
        chartKind: .topFree,
        sourceURL: source,
        fetchedAt: Date(timeIntervalSince1970: 200)
    )
    let otherStorefront = AppleChartSnapshot(
        country: "gb",
        chartKind: .topFree,
        sourceURL: source,
        fetchedAt: Date(timeIntervalSince1970: 300)
    )
    context.insert(earlier)
    context.insert(later)
    context.insert(otherStorefront)
    context.insert(AppleChartEntry(externalAppStoreId: "42", position: 9, name: "Example", snapshot: earlier))
    context.insert(AppleChartEntry(externalAppStoreId: "42", position: 4, name: "Example", snapshot: later))
    context.insert(AppleChartEntry(externalAppStoreId: "42", position: 1, name: "Example", snapshot: otherStorefront))
    try context.save()

    let history = AppleChartAnalytics.history(
        appStoreID: "42",
        country: "us",
        kind: .topFree,
        snapshots: [otherStorefront, later, earlier]
    )

    #expect(history.map(\.position) == [9, 4])
    #expect(history.map(\.observedAt) == [Date(timeIntervalSince1970: 100), Date(timeIntervalSince1970: 200)])
}

@Test("Tracked chart alerts report entries, exits, and only meaningful movement")
@MainActor
func appleCharts_trackedEventsAreMeaningful() throws {
    let schema = Schema(OrbionSchema.allModels)
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: schema, configurations: [configuration])
    let context = container.mainContext
    let source = try #require(URL(string: "https://rss.marketingtools.apple.com/api/v2/us/apps/top-free/50/apps.json"))
    let previous = AppleChartSnapshot(country: "us", chartKind: .topFree, sourceURL: source)
    let current = AppleChartSnapshot(country: "us", chartKind: .topFree, sourceURL: source)
    context.insert(previous)
    context.insert(current)
    context.insert(AppleChartEntry(externalAppStoreId: "moved", position: 18, name: "Moved", snapshot: previous))
    context.insert(AppleChartEntry(externalAppStoreId: "moved", position: 10, name: "Moved", snapshot: current))
    context.insert(AppleChartEntry(externalAppStoreId: "small", position: 8, name: "Small", snapshot: previous))
    context.insert(AppleChartEntry(externalAppStoreId: "small", position: 6, name: "Small", snapshot: current))
    context.insert(AppleChartEntry(externalAppStoreId: "entered", position: 30, name: "Entered", snapshot: current))
    context.insert(AppleChartEntry(externalAppStoreId: "exited", position: 40, name: "Exited", snapshot: previous))
    let apps = [
        TrackedApp(appStoreId: "moved", name: "Moved", country: "us"),
        TrackedApp(appStoreId: "small", name: "Small", country: "us"),
        TrackedApp(appStoreId: "entered", name: "Entered", country: "us"),
        TrackedApp(appStoreId: "exited", name: "Exited", country: "us"),
    ]
    apps.forEach(context.insert)
    try context.save()

    let events = AppleChartAnalytics.trackedEvents(previous: previous, current: current, trackedApps: apps)

    #expect(events.contains(.moved(appStoreID: "moved", appName: "Moved", previousPosition: 18, currentPosition: 10)))
    #expect(events.contains(.entered(appStoreID: "entered", appName: "Entered", position: 30)))
    #expect(events.contains(.exited(appStoreID: "exited", appName: "Exited", previousPosition: 40)))
    #expect(!events.contains { event in
        if case .moved(let id, _, _, _) = event { return id == "small" }
        return false
    })
}

@Test("Apple chart CSV exports exact saved positions and marks tracked apps")
@MainActor
func appleCharts_csvUsesSavedObservations() throws {
    let schema = Schema(OrbionSchema.allModels)
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: schema, configurations: [configuration])
    let context = container.mainContext
    let source = try #require(URL(string: "https://rss.marketingtools.apple.com/api/v2/us/apps/top-free/50/apps.json"))
    let snapshot = AppleChartSnapshot(
        country: "us",
        chartKind: .topFree,
        sourceURL: source,
        feedUpdatedAt: Date(timeIntervalSince1970: 100),
        fetchedAt: Date(timeIntervalSince1970: 200)
    )
    context.insert(snapshot)
    context.insert(AppleChartEntry(
        externalAppStoreId: "42",
        position: 7,
        name: "Example, App",
        developerName: "Example Developer",
        appStoreURL: URL(string: "https://apps.apple.com/us/app/id42"),
        snapshot: snapshot
    ))
    try context.save()

    let csv = AppleChartsCSVExport.makeCSV(
        snapshots: [snapshot],
        country: "us",
        kind: .topFree,
        trackedAppIDs: ["42"]
    )

    #expect(csv.contains("US,Top Free Apps"))
    #expect(csv.contains(",7,42,\"Example, App\",Example Developer,"))
    #expect(csv.hasSuffix(",true"))
}

@Test("Written-review AI stays unavailable until app ownership is confirmed")
@MainActor
func reviewAI_requiresOwnedApp() async throws {
    let app = TrackedApp(appStoreId: "123", name: "Unowned App", country: "us")
    #expect(!app.ownershipStatus.permitsReviewCollection)

    do {
        _ = try await ReviewKeywordExtractor.extract(forApp: app)
        Issue.record("Expected review analysis to be blocked")
    } catch let error as ReviewAccessError {
        guard case .ownershipNotConfirmed = error else {
            Issue.record("Expected ownershipNotConfirmed, received \(error)")
            return
        }
    }
}

private actor RequestRecorder {
    private(set) var countries: [String] = []

    func record(_ request: URLRequest) {
        let components = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        countries.append(components?.queryItems?.first(where: { $0.name == "country" })?.value ?? "")
    }
}

private actor ChartRequestRecorder {
    private(set) var paths: [String] = []

    func record(_ request: URLRequest) {
        paths.append(request.url?.path ?? "")
    }
}

private final class LookupURLProtocolStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) async throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        Task {
            do {
                let (response, data) = try await handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {}
}

private final class ChartsURLProtocolStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) async throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        Task {
            do {
                let (response, data) = try await handler(request)
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {}
}

private final class CancelledURLProtocolStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
    }

    override func stopLoading() {}
}
