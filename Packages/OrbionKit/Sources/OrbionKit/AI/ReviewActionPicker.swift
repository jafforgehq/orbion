//
//  ReviewActionPicker.swift
//  Orbion
//
//  Picks the single highest-leverage action implied by the clustered review
//  themes. One sentence to surface above the chips on ReviewsTab.
//

import Foundation

@MainActor
public enum ReviewActionPicker {
    public enum PickerError: Error, LocalizedError {
        case unavailable(reason: String)
        case generationFailed(String)

        public var errorDescription: String? {
            switch self {
            case .unavailable(let r): return "Apple Intelligence isn't available: \(r)"
            case .generationFailed(let m): return m
            }
        }
    }

    /// Heuristic-first: the top-complaint rule always works; Foundation
    /// Models writes a sharper action when available.
    public static func topAction(for app: TrackedApp) async throws -> String {
        guard app.ownershipStatus.permitsReviewCollection else {
            throw ReviewAccessError.ownershipNotConfirmed
        }
        let themes = app.reviewThemes.sorted { $0.reviewCount > $1.reviewCount }
        guard !themes.isEmpty else {
            throw PickerError.generationFailed("No review themes yet - cluster first.")
        }
        if #available(macOS 26, *) {
            #if canImport(FoundationModels)
            let prompt = buildPrompt(app: app, themes: themes)
            if let fm = try? await FoundationModelsClient.shared.topReviewAction(prompt: prompt) {
                let action = fm.action.trimmingCharacters(in: .whitespacesAndNewlines)
                if !action.isEmpty { return action }
            }
            #endif
        }
        guard let heuristic = ReviewActionHeuristics.topAction(themes: themes) else {
            throw PickerError.generationFailed("No review themes yet - cluster first.")
        }
        return heuristic
    }

    private static func buildPrompt(app: TrackedApp, themes: [ReviewTheme]) -> String {
        var lines: [String] = []
        lines.append("Pick the single highest-leverage 1-week action for the indie developer of \(app.name) based on review themes.")
        lines.append("")
        lines.append("Themes (sorted by review count):")
        for t in themes.prefix(10) {
            lines.append("- \"\(t.label)\" - \(t.sentiment.rawValue), \(t.reviewCount) mentions")
            for q in t.sampleQuotes.prefix(2) {
                lines.append("    quote: \(String(q.prefix(140)))")
            }
        }
        lines.append("")
        lines.append("Pick one action, max 180 characters. Be concrete (\"fix the iOS 18 startup crash\" not \"improve stability\"). Reference the actual theme label and count. Skip platitudes ('listen to your users'). One imperative sentence.")
        return lines.joined(separator: "\n")
    }
}
