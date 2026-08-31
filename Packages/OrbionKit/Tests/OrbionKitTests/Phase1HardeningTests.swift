//
//  Phase1HardeningTests.swift
//  OrbionKitTests
//
//  Covers the hardening pass: outcome-window staleness bounds, observation
//  retention pruning, the Apple Ads sweep-attempt state, and incompatible-
//  store parking.
//

import Foundation
import Testing
import SwiftData
@testable import OrbionKit

// MARK: - Outcome reading selection

@Suite("Outcome reading staleness")
struct OutcomeReadingSelectionTests {
    private let windowEnd = Date(timeIntervalSince1970: 1_700_000_000)

    private func reading(daysBeforeEnd: Double, position: Int?) -> (checkedAt: Date, position: Int?) {
        (checkedAt: windowEnd.addingTimeInterval(-daysBeforeEnd * 86_400), position: position)
    }

    @Test func picksLatestReadingInsideToleranceBand() {
        let readings = [
            reading(daysBeforeEnd: 3.5, position: 40),
            reading(daysBeforeEnd: 1, position: 25),
            reading(daysBeforeEnd: 2, position: 30),
        ]
        let selected = OutcomeScorer.selectReading(from: readings, windowEnd: windowEnd)
        #expect(selected?.position == 25)
    }

    @Test func staleReadingOutsideToleranceIsNotUsed() {
        // The old behavior scored this window against a 14-day-old snapshot;
        // now a window nobody measured returns nil instead.
        let readings = [reading(daysBeforeEnd: 14, position: 12)]
        #expect(OutcomeScorer.selectReading(from: readings, windowEnd: windowEnd) == nil)
    }

    @Test func readingAfterWindowEndIsExcluded() {
        let readings = [reading(daysBeforeEnd: -1, position: 5)]
        #expect(OutcomeScorer.selectReading(from: readings, windowEnd: windowEnd) == nil)
    }

    @Test func unrankedObservationInsideBandStillCounts() {
        // position == nil from a real search ("not in top 200") is data,
        // distinct from "no search happened".
        let readings = [reading(daysBeforeEnd: 0.5, position: nil)]
        let selected = OutcomeScorer.selectReading(from: readings, windowEnd: windowEnd)
        #expect(selected != nil)
        #expect(selected?.position == nil)
    }

    @Test func emptyReadingsReturnNil() {
        #expect(OutcomeScorer.selectReading(from: [], windowEnd: windowEnd) == nil)
    }
}

// MARK: - Observation retention

@MainActor
@Suite("Observation retention pruning")
struct ObservationRetentionTests {
    private func makeContext() throws -> ModelContext {
        let schema = Schema(OrbionSchema.allModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func settings(in context: ModelContext, retentionDays: Int) -> UserSettings {
        let settings = UserSettingsRepository.current(in: context)
        settings.observationRetentionDays = retentionDays
        return settings
    }

    @Test func deletesOldObservationsAndKeepsRecentOnes() throws {
        let context = try makeContext()
        let now = Date()
        let old = now.addingTimeInterval(-400 * 86_400)

        let oldSnap = SerpSnapshot(
            keyword: "habit tracker", country: "us", resultLimit: 200,
            resultAppIds: ["1"], resultHash: "h1", rawJSON: nil
        )
        oldSnap.fetchedAt = old
        context.insert(oldSnap)
        context.insert(SerpResult(
            externalAppStoreId: "1", position: 1, name: "App",
            developerName: nil, iconUrl: nil, averageRating: nil,
            ratingCount: nil, snapshot: oldSnap
        ))

        let freshSnap = SerpSnapshot(
            keyword: "habit tracker", country: "us", resultLimit: 200,
            resultAppIds: ["1"], resultHash: "h2", rawJSON: nil
        )
        context.insert(freshSnap)

        let oldPopularity = KeywordPopularity(
            keyword: "habit tracker", country: "us", popularityScore: 40,
            fetchedAt: old, provider: .serpCompetitionSignal
        )
        context.insert(oldPopularity)
        try context.save()

        let summary = DataRetentionManager.prune(
            in: context, settings: settings(in: context, retentionDays: 365), now: now
        )

        #expect(summary.observationsDeleted >= 2)
        let snaps = try context.fetch(FetchDescriptor<SerpSnapshot>())
        #expect(snaps.count == 1)
        #expect(snaps.first?.resultHash == "h2")
        // Child rows cascade with their snapshot.
        #expect(try context.fetch(FetchDescriptor<SerpResult>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<KeywordPopularity>()).isEmpty)
    }

    @Test func keepIndefinitelyStillRemovesOrphanedPopularity() throws {
        let context = try makeContext()
        let orphan = KeywordPopularity(
            keyword: "left behind", country: "us", popularityScore: 10,
            fetchedAt: Date().addingTimeInterval(-10 * 86_400),
            provider: .serpCompetitionSignal, trackedKeyword: nil
        )
        context.insert(orphan)

        let app = TrackedApp(appStoreId: "1", name: "Mine", country: "us")
        context.insert(app)
        let kw = TrackedKeyword(keyword: "kept", country: "us", app: app)
        context.insert(kw)
        let attached = KeywordPopularity(
            keyword: "kept", country: "us", popularityScore: 50,
            fetchedAt: Date().addingTimeInterval(-10 * 86_400),
            provider: .serpCompetitionSignal, trackedKeyword: kw
        )
        context.insert(attached)
        try context.save()

        _ = DataRetentionManager.prune(
            in: context, settings: settings(in: context, retentionDays: 0)
        )

        let remaining = try context.fetch(FetchDescriptor<KeywordPopularity>())
        #expect(remaining.count == 1)
        #expect(remaining.first?.keyword == "kept")
    }

    @Test func deletingKeywordCascadesToPopularitySamples() throws {
        let context = try makeContext()
        let app = TrackedApp(appStoreId: "1", name: "Mine", country: "us")
        context.insert(app)
        let kw = TrackedKeyword(keyword: "cascade me", country: "us", app: app)
        context.insert(kw)
        context.insert(KeywordPopularity(
            keyword: "cascade me", country: "us", popularityScore: 30,
            provider: .appleAdsPopularity, trackedKeyword: kw
        ))
        try context.save()

        context.delete(kw)
        try context.save()

        #expect(try context.fetch(FetchDescriptor<KeywordPopularity>()).isEmpty)
    }
}

// MARK: - Apple Ads sweep state

@MainActor
@Suite("Apple Ads sweep state")
struct AppleAdsSweepStateTests {
    @Test func roundTripsThroughUserSettings() throws {
        let schema = Schema(OrbionSchema.allModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        var state = AppleAdsSweepState.load(in: context)
        #expect(state.lastAttemptByCountry.isEmpty)

        let attempt = Date(timeIntervalSince1970: 1_756_000_000)
        state.lastAttemptByCountry["us"] = attempt
        state.save(in: context)

        let reloaded = AppleAdsSweepState.load(in: context)
        #expect(reloaded.lastAttemptByCountry["us"] == attempt)
    }
}

// MARK: - Incompatible-store parking

@Suite("Incompatible store parking")
struct StoreParkingTests {
    @Test func parksAllThreeStoreFilesAndReturnsMainURL() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "orbion-park-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = dir.appending(path: "Orbion.store")
        for suffix in ["", "-shm", "-wal"] {
            try Data("data".utf8).write(to: URL(fileURLWithPath: store.path + suffix))
        }

        let now = Date(timeIntervalSince1970: 1_756_100_000)
        let parked = OrbionStore.setAsideIncompatibleStore(at: store, now: now)

        #expect(parked != nil)
        #expect(parked?.lastPathComponent == "Orbion.store.incompatible-1756100000")
        for suffix in ["", "-shm", "-wal"] {
            #expect(!FileManager.default.fileExists(atPath: store.path + suffix))
            #expect(FileManager.default.fileExists(atPath: store.path + ".incompatible-1756100000" + suffix))
        }
    }

    @Test func missingStoreReturnsNilWithoutCreatingAnything() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "orbion-park-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = dir.appending(path: "Orbion.store")
        #expect(OrbionStore.setAsideIncompatibleStore(at: store) == nil)
        let contents = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(contents.isEmpty)
    }
}
