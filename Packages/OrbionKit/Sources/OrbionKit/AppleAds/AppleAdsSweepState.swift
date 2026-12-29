//
//  AppleAdsSweepState.swift
//  OrbionKit
//
//  Persistent record of when the Apple Ads popularity sweep last *attempted*
//  each storefront. Stored as a JSON blob on the UserSettings singleton so it
//  survives relaunches - an in-memory marker would re-download the full
//  storefront table on every launch for users whose keywords are all below
//  Apple's coverage.
//

import Foundation
import SwiftData

public struct AppleAdsSweepState: Codable, Sendable {
    public var lastAttemptByCountry: [String: Date]

    public init(lastAttemptByCountry: [String: Date] = [:]) {
        self.lastAttemptByCountry = lastAttemptByCountry
    }

    @MainActor
    public static func load(in context: ModelContext) -> AppleAdsSweepState {
        let settings = UserSettingsRepository.current(in: context)
        guard
            let data = settings.appleAdsSweepStateJSON,
            let decoded = try? JSONDecoder().decode(AppleAdsSweepState.self, from: data)
        else { return AppleAdsSweepState() }
        return decoded
    }

    @MainActor
    public func save(in context: ModelContext) {
        _ = try? UserSettingsRepository.update(in: context) {
            $0.appleAdsSweepStateJSON = try? JSONEncoder().encode(self)
        }
    }
}
