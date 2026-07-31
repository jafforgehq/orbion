//
//  ComplaintMiner.swift
//  OrbionKit
//
//  Extracts unmet needs from the low-star reviews of apps already ranking.
//
//  This is the stage that actually answers "what should I build". Difficulty
//  scores say whether a keyword is enterable; they never say what to make. The
//  1–3 star reviews of incumbents are a list of things users want and aren't
//  getting, in their own words.
//
//  Heuristic-first, matching the rest of the codebase: a deterministic pass
//  always produces the themes and counts, and a language model may later rewrite
//  the phrasing. The model never invents a theme or a number — every count here
//  is an actual tally over fetched reviews, and every quote is verbatim.
//
//  ReviewClusterer is not reused because it operates on persisted `Review` models
//  inside a ModelContext; the Scout works on fetched values for apps the user
//  does not track.
//

import Foundation

public struct ScoutComplaintTheme: Codable, Sendable, Hashable {
    public let label: String
    /// Number of reviews matching this theme. A real tally, not an estimate.
    public let mentions: Int
    /// Verbatim excerpts. Never paraphrased, so the user can judge for themselves.
    public let sampleQuotes: [String]
    /// Which incumbent apps the complaints came from.
    public let sourceApps: [String]

    public init(label: String, mentions: Int, sampleQuotes: [String], sourceApps: [String]) {
        self.label = label
        self.mentions = mentions
        self.sampleQuotes = sampleQuotes
        self.sourceApps = sourceApps
    }
}

public enum ComplaintMiner {

    /// Recurring complaint shapes in App Store reviews, as (label, trigger terms).
    ///
    /// A fixed taxonomy is used rather than free clustering so the same complaint
    /// gets the same label across runs and markets, which is what makes the
    /// counts comparable.
    static let taxonomy: [(label: String, triggers: [String])] = [
        ("Pricing and paywalls", ["paywall", "expensive", "subscription", "price", "pay for",
                                  "free trial", "rip off", "overpriced", "money grab", "charge"]),
        ("Sync and multi-device", ["sync", "icloud", "across devices", "another device",
                                   "backup", "restore", "transfer"]),
        ("Stability and crashes", ["crash", "freeze", "bug", "broken", "stopped working",
                                   "unusable", "glitch", "force close"]),
        ("Missing platform support", ["apple watch", "ipad", "widget", "mac ", "shortcuts",
                                      "siri", "android", "web version"]),
        ("Usability and complexity", ["confusing", "complicated", "hard to use", "clunky",
                                      "unintuitive", "learning curve", "too many steps"]),
        ("Data export and lock-in", ["export", "import", "csv", "lock", "my data",
                                     "get my data", "migrate"]),
        ("Ads and interruptions", ["ads", "advert", "pop up", "popup", "interrupt"]),
        ("Notifications and reminders", ["notification", "reminder", "alert", "never notifies",
                                         "didn't remind"]),
        ("Offline use", ["offline", "no internet", "without wifi", "requires connection"]),
        ("Customisation", ["customize", "customise", "theme", "dark mode", "personalize"]),
    ]

    /// Reviews at or below this rating are treated as complaints.
    public static let complaintRatingThreshold = 3

    public static func mine(
        reviews: [(review: FetchedReview, appName: String)],
        maxThemes: Int = 6,
        quotesPerTheme: Int = 2
    ) -> [ScoutComplaintTheme] {
        let complaints = reviews.filter { $0.review.rating <= complaintRatingThreshold }
        guard !complaints.isEmpty else { return [] }

        var hits: [String: (count: Int, quotes: [String], apps: Set<String>)] = [:]

        for item in complaints {
            let haystack = ((item.review.title ?? "") + " " + item.review.body).lowercased()
            for entry in taxonomy where entry.triggers.contains(where: haystack.contains) {
                var bucket = hits[entry.label] ?? (0, [], [])
                bucket.count += 1
                bucket.apps.insert(item.appName)
                if bucket.quotes.count < quotesPerTheme,
                   let excerpt = excerpt(from: item.review.body) {
                    bucket.quotes.append(excerpt)
                }
                hits[entry.label] = bucket
            }
        }

        return hits
            .filter { $0.value.count >= 2 }  // one mention is an anecdote
            .sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
            .prefix(maxThemes)
            .map { label, bucket in
                ScoutComplaintTheme(
                    label: label,
                    mentions: bucket.count,
                    sampleQuotes: bucket.quotes,
                    sourceApps: bucket.apps.sorted())
            }
    }

    /// A short verbatim excerpt, trimmed at a sentence boundary where possible.
    ///
    /// Quotes stay short and attributed to keep this a pointer to user feedback
    /// rather than a redistribution of someone's review text.
    static func excerpt(from body: String, limit: Int = 160) -> String? {
        let cleaned = body
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count > 12 else { return nil }
        guard cleaned.count > limit else { return cleaned }

        let clipped = String(cleaned.prefix(limit))
        if let stop = clipped.lastIndex(where: { ".!?".contains($0) }) {
            return String(clipped[...stop])
        }
        if let space = clipped.lastIndex(of: " ") {
            return String(clipped[..<space]) + "…"
        }
        return clipped + "…"
    }
}
