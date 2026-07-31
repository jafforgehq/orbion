//
//  ReviewReplyDrafter.swift
//  Orbion
//
//  On-device drafting of review replies using Foundation Models. Apple does
//  not allow third-party APIs to post replies, so the output is always
//  clipboard-only.
//

import Foundation

@MainActor
public enum ReviewReplyDrafter {
    public enum DrafterError: Error, LocalizedError {
        case unavailable(reason: String)
        case generationFailed(String)

        public var errorDescription: String? {
            switch self {
            case .unavailable(let r): return "Apple Intelligence isn't available: \(r)"
            case .generationFailed(let m): return m
            }
        }
    }

    /// Returns a single suggested reply string. Throws if Foundation Models is
    /// not available (the caller should hide the button or show an alert).
    public static func draft(for review: Review, app: TrackedApp) async throws -> String {
        guard app.ownershipStatus.permitsReviewCollection else {
            throw ReviewAccessError.ownershipNotConfirmed
        }
        guard #available(macOS 26, *) else {
            throw DrafterError.unavailable(reason: "Requires macOS 26.")
        }
        #if canImport(FoundationModels)
        let prompt = buildPrompt(review: review, app: app)
        do {
            let result = try await FoundationModelsClient.shared.draftReviewReply(prompt: prompt)
            return result.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            throw DrafterError.generationFailed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
        #else
        throw DrafterError.unavailable(reason: "FoundationModels framework not present.")
        #endif
    }

    private static func buildPrompt(review: Review, app: TrackedApp) -> String {
        var lines: [String] = []
        lines.append("You are an indie developer writing a public reply to an App Store review for \(app.name).")
        if let genre = app.primaryGenre { lines.append("App category: \(genre).") }
        lines.append("")
        lines.append("Review:")
        lines.append("Rating: \(review.rating)/5")
        if let title = review.title, !title.isEmpty { lines.append("Title: \(title)") }
        lines.append("Body: \(review.body)")
        if let author = review.authorName { lines.append("From: \(author)") }
        lines.append("")
        switch review.rating {
        case 1, 2:
            lines.append("Tone: apologetic, specific, professional. Acknowledge the exact issue. Offer one concrete next step (a fix in the next release, a support email, a workaround).")
        case 3:
            lines.append("Tone: appreciative but actionable. Thank them, address the mixed feedback, suggest one improvement coming.")
        default:
            lines.append("Tone: warm, sincere, brief. Reference what they specifically liked. Avoid generic 'thanks for the review' - sound like a human.")
        }
        lines.append("Length: ≤300 characters. No emojis. No exclamation chains. Don't quote the review back at them.")
        return lines.joined(separator: "\n")
    }
}
