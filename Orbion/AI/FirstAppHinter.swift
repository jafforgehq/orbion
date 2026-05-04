//
//  FirstAppHinter.swift
//  Orbion
//
//  Right after a user adds their first app, FM reads the app's metadata + the
//  initial SERP for the app's category and produces 3 concrete next actions
//  to give the user direction instead of an empty Keywords tab.
//

import Foundation
import SwiftData

struct FirstAppHint: Identifiable, Sendable, Hashable {
    let id = UUID()
    let title: String
    let rationale: String
}

@MainActor
enum FirstAppHinter {
    enum HinterError: Error, LocalizedError {
        case unavailable(reason: String)
        case generationFailed(String)

        var errorDescription: String? {
            switch self {
            case .unavailable(let r): return "Apple Intelligence isn't available: \(r)"
            case .generationFailed(let m): return m
            }
        }
    }

    static func generate(for app: TrackedApp) async throws -> [FirstAppHint] {
        guard #available(macOS 26, *) else {
            throw HinterError.unavailable(reason: "Requires macOS 26.")
        }
        #if canImport(FoundationModels)
        let prompt = buildPrompt(forApp: app)
        do {
            let fm = try await FoundationModelsClient.shared.firstAppHints(prompt: prompt)
            return fm.actions.map { FirstAppHint(title: $0.title, rationale: $0.rationale) }
        } catch {
            throw HinterError.generationFailed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
        #else
        throw HinterError.unavailable(reason: "FoundationModels framework not present.")
        #endif
    }

    private static func buildPrompt(forApp app: TrackedApp) -> String {
        let snapshot = app.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }.first
        let description = String((snapshot?.appDescription ?? "").prefix(800))
        let activeKeywords = app.trackedKeywords.filter { $0.status == .active }.map { $0.keyword }
        let pausedKeywords = app.trackedKeywords.filter { $0.status == .paused }.map { $0.keyword }

        var lines: [String] = []
        lines.append("An indie iOS developer just added their app to Orbion. Give them 3 concrete next actions to make the first week count.")
        lines.append("")
        lines.append("App: \(app.name)")
        if let dev = app.developerName { lines.append("Developer: \(dev)") }
        if let genre = app.primaryGenre { lines.append("Category: \(genre)") }
        if let secondary = app.secondaryGenre { lines.append("Secondary category: \(secondary)") }
        lines.append("Country: \(app.country.uppercased())")
        if let r = app.averageRating { lines.append("Rating: \(NSDecimalNumber(decimal: r).doubleValue) stars (\(app.ratingCount ?? 0) ratings)") }

        if !description.isEmpty {
            lines.append("")
            lines.append("Description excerpt:")
            lines.append(description)
        }

        lines.append("")
        if !activeKeywords.isEmpty {
            lines.append("Active tracked keywords: \(activeKeywords.joined(separator: ", "))")
        }
        if !pausedKeywords.isEmpty {
            lines.append("Paused (low-confidence seeds): \(pausedKeywords.joined(separator: ", "))")
        }

        lines.append("")
        lines.append("Tasks: 3 concrete actions, each completable in under 30 minutes. Mix kinds — keyword to add/test, copy change to draft, review-handling, etc. Reference the actual app name and category. Skip generic platitudes ('iterate on screenshots'). Each action: short imperative title + 1–2 sentence rationale.")
        return lines.joined(separator: "\n")
    }
}
