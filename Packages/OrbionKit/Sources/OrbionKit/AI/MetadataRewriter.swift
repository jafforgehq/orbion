//
//  MetadataRewriter.swift
//  Orbion
//
//  On-device generator for App Store metadata copy: subtitle, title, keywords
//  field, description. Wraps the FoundationModelsClient.rewriteMetadata path.
//

import Foundation

public struct RewriteCandidate: Identifiable, Hashable, Sendable {
    public let id = UUID()
    public let text: String
    public let keywordsCovered: [String]
    public let rationale: String
    public let charLimit: Int

    public var charCount: Int { text.count }
    public var fitsLimit: Bool { text.count <= charLimit }
}

@MainActor
public enum MetadataRewriter {
    public enum Field: String, CaseIterable, Identifiable {
        case title, subtitle, keywords, description
        public var id: String { rawValue }
        public var displayName: String {
            switch self {
            case .title: return "Title"
            case .subtitle: return "Subtitle"
            case .keywords: return "Keywords field"
            case .description: return "Description"
            }
        }
        /// App Store hard limits.
        public var charLimit: Int {
            switch self {
            case .title: return 30
            case .subtitle: return 30
            case .keywords: return 100
            case .description: return 4000
            }
        }
    }

    public enum RewriteError: Error, LocalizedError {
        case unavailable(reason: String)
        case generationFailed(String)

        public var errorDescription: String? {
            switch self {
            case .unavailable(let r): return "Apple Intelligence isn't available: \(r)"
            case .generationFailed(let m): return m
            }
        }
    }

    /// Heuristic-first: the deterministic drafts always work (they're what
    /// keeps the rewrite → track → verdict loop usable on every Mac);
    /// Foundation Models replaces them with better copy when available.
    public static func rewrite(
        field: Field,
        targetKeywords: [String],
        currentText: String?,
        app: TrackedApp
    ) async throws -> [RewriteCandidate] {
        if #available(macOS 26, *) {
            #if canImport(FoundationModels)
            let prompt = buildPrompt(field: field, targets: targetKeywords, currentText: currentText, app: app)
            if let result = try? await FoundationModelsClient.shared.rewriteMetadata(prompt: prompt) {
                let candidates = result.candidates.map {
                    RewriteCandidate(
                        text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines),
                        keywordsCovered: $0.keywordsCovered,
                        rationale: $0.rationale,
                        charLimit: field.charLimit
                    )
                }
                if !candidates.isEmpty { return candidates }
            }
            #endif
        }
        let heuristic = MetadataRewriteHeuristics.candidates(
            field: field,
            targetKeywords: targetKeywords,
            currentText: currentText,
            appName: app.name
        )
        guard !heuristic.isEmpty else {
            throw RewriteError.generationFailed("Couldn't build candidates - add at least one target keyword.")
        }
        return heuristic
    }

    private static func buildPrompt(field: Field, targets: [String], currentText: String?, app: TrackedApp) -> String {
        var lines: [String] = []
        lines.append("You are an ASO copywriter for an indie iOS developer.")
        lines.append("App: \(app.name)\(app.primaryGenre.map { " · \($0)" } ?? "")")
        lines.append("Country/locale: \(app.country.uppercased())")
        lines.append("")
        lines.append("Task: produce 3-5 candidate strings for the App Store '\(field.displayName)' field.")
        lines.append("Hard character limit: \(field.charLimit) characters. Candidates that exceed will be discarded.")
        lines.append("")
        lines.append("Target keywords (include at least 2 per candidate, naturally - no stuffing):")
        for kw in targets { lines.append("- \(kw)") }
        if let current = currentText, !current.isEmpty {
            lines.append("")
            lines.append("Current text on this field (improve on it; don't repeat verbatim):")
            lines.append(current)
        }
        lines.append("")
        switch field {
        case .title:
            lines.append("Title rules: usually `Brand: One-line value prop`. App name is required. ≤30 chars.")
        case .subtitle:
            lines.append("Subtitle rules: short value prop or differentiator. Don't repeat the title. ≤30 chars.")
        case .keywords:
            lines.append("Keywords field rules: comma-separated, lowercase, NO spaces between commas, no duplication of words from title/subtitle. ≤100 chars total.")
        case .description:
            lines.append("Description rules: rewrite the user's current copy to naturally include the target keywords. Keep their voice. Lead with the strongest hook in the first 170 chars (what shows above the fold). ≤4000 chars.")
        }
        lines.append("Each candidate must include a `keywordsCovered` list of which target keywords it actually uses, and a one-sentence `rationale`.")
        return lines.joined(separator: "\n")
    }
}
