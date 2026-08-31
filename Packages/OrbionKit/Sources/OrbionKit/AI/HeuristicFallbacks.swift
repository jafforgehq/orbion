//
//  HeuristicFallbacks.swift
//  OrbionKit
//
//  Deterministic fallbacks for every generator that previously hard-failed
//  below macOS 26. The architecture copies WeeklyPlanGenerator: the heuristic
//  result is the floor and always works; Foundation Models, when available,
//  replaces it with something better. No feature is allowed to throw
//  "Requires macOS 26." at a paying user.
//
//  Every output is labeled as heuristic where the user can see it - these are
//  honest, data-derived drafts, not AI analysis pretending to be smart.
//

import Foundation

// MARK: - Metadata rewrite heuristics

public enum MetadataRewriteHeuristics {
    /// Deterministic candidate drafts per field. Enough to make the rewrite →
    /// track → verdict loop function everywhere; the on-device model writes
    /// nicer copy when present.
    public static func candidates(
        field: MetadataRewriter.Field,
        targetKeywords: [String],
        currentText: String?,
        appName: String
    ) -> [RewriteCandidate] {
        let targets = targetKeywords
            .map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !targets.isEmpty else { return [] }

        switch field {
        case .title: return titleCandidates(targets: targets, appName: appName)
        case .subtitle: return subtitleCandidates(targets: targets, appName: appName)
        case .keywords: return keywordsCandidates(targets: targets, appName: appName, currentText: currentText)
        case .description: return descriptionCandidates(targets: targets, currentText: currentText)
        }
    }

    private static func covered(_ text: String, targets: [String]) -> [String] {
        let lower = text.lowercased()
        return targets.filter { lower.contains($0) }
    }

    private static func candidate(
        _ text: String, field: MetadataRewriter.Field, targets: [String], rationale: String
    ) -> RewriteCandidate? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= field.charLimit else { return nil }
        return RewriteCandidate(
            text: trimmed,
            keywordsCovered: covered(trimmed, targets: targets),
            rationale: "Heuristic draft: \(rationale)",
            charLimit: field.charLimit
        )
    }

    private static func titleCase(_ phrase: String) -> String {
        phrase.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private static func titleCandidates(targets: [String], appName: String) -> [RewriteCandidate] {
        let field = MetadataRewriter.Field.title
        var out: [RewriteCandidate] = []
        for keyword in targets.prefix(4) {
            let phrase = titleCase(keyword)
            for text in ["\(appName): \(phrase)", "\(appName) – \(phrase)"] {
                if let c = candidate(
                    text, field: field, targets: targets,
                    rationale: "keeps your app name and adds “\(keyword)” to the title, the strongest ranking field."
                ) {
                    out.append(c)
                    break
                }
            }
        }
        return Array(out.prefix(4))
    }

    private static func subtitleCandidates(targets: [String], appName: String) -> [RewriteCandidate] {
        let field = MetadataRewriter.Field.subtitle
        var out: [RewriteCandidate] = []
        // Pairs of targets joined as a value proposition, then singles.
        if targets.count >= 2 {
            for i in 0..<min(3, targets.count - 1) {
                let text = "\(titleCase(targets[i])) & \(titleCase(targets[i + 1]))"
                if let c = candidate(
                    text, field: field, targets: targets,
                    rationale: "covers “\(targets[i])” and “\(targets[i + 1])” in the subtitle field."
                ) { out.append(c) }
            }
        }
        for keyword in targets.prefix(3) {
            if let c = candidate(
                titleCase(keyword), field: field, targets: targets,
                rationale: "the exact target phrase “\(keyword)” as the subtitle."
            ) { out.append(c) }
        }
        return Array(out.prefix(5))
    }

    /// The keywords field is the one place a deterministic packer genuinely
    /// beats casual hand-writing: lowercase, comma-separated, no spaces, no
    /// words already in the app name, within 100 characters.
    private static func keywordsCandidates(
        targets: [String], appName: String, currentText: String?
    ) -> [RewriteCandidate] {
        let field = MetadataRewriter.Field.keywords
        let nameWords = Set(appName.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))

        // Split multi-word targets into single tokens - Apple matches
        // combinations across the keyword field, so "habit tracker" as two
        // tokens covers "habit", "tracker", and "habit tracker".
        var seen = Set<String>()
        var tokens: [String] = []
        let existing = (currentText ?? "")
            .lowercased()
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        for source in [targets.flatMap { $0.split(separator: " ").map(String.init) }, existing].flatMap({ $0 }) {
            let token = source.trimmingCharacters(in: .whitespaces)
            guard !token.isEmpty, !seen.contains(token), !nameWords.contains(token) else { continue }
            seen.insert(token)
            tokens.append(token)
        }

        var packed: [String] = []
        var length = 0
        for token in tokens {
            let cost = token.count + (packed.isEmpty ? 0 : 1)
            guard length + cost <= field.charLimit else { continue }
            packed.append(token)
            length += cost
        }
        guard !packed.isEmpty else { return [] }
        let text = packed.joined(separator: ",")
        return candidate(
            text, field: field, targets: targets,
            rationale: "packs your target keywords as single tokens (Apple matches combinations), drops words already in the app name, and stays within 100 characters."
        ).map { [$0] } ?? []
    }

    private static func descriptionCandidates(
        targets: [String], currentText: String?
    ) -> [RewriteCandidate] {
        let field = MetadataRewriter.Field.description
        let hookTargets = targets.prefix(2).map(titleCase)
        let hook = hookTargets.joined(separator: " and ")
        let body = (currentText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let opening = "\(hook) — built for people who want exactly that."
        let text = body.isEmpty ? opening : "\(opening)\n\n\(body)"
        return candidate(
            String(text.prefix(field.charLimit)), field: field, targets: targets,
            rationale: "puts your target keywords in the first line (the above-the-fold hook); the rest keeps your current copy. On-device AI (macOS 26+) writes full drafts."
        ).map { [$0] } ?? []
    }
}

// MARK: - Research insight heuristics

public enum ResearchInsightHeuristics {
    /// A deterministic reading of the observed Search response: what the
    /// numbers say, plus long-tail phrases mined from result titles. Makes no
    /// demand claims and invents nothing.
    public static func insight(for analysis: KeywordResearchResult) -> ResearchInsight {
        var sentences: [String] = []
        let matchPercent = Int((analysis.stats.top10TitleMatchRatio * 100).rounded())
        if analysis.stats.top10TitleMatchRatio < 0.5 {
            sentences.append("Only \(matchPercent)% of the top-10 titles match “\(analysis.keyword)” exactly — an exact title or subtitle match could stand out in this response.")
        } else {
            sentences.append("\(matchPercent)% of the top-10 titles already match “\(analysis.keyword)” — differentiation would need to come from a narrower angle, not the head term.")
        }
        if let avg = analysis.stats.top10AvgRatingCount {
            let rounded = Int(avg.rounded())
            if rounded > 10_000 {
                sentences.append("The top 10 average \(rounded.formatted()) ratings, so head-on competition is expensive; the variants below are narrower entries.")
            } else {
                sentences.append("The top 10 average \(rounded.formatted()) ratings — not an entrenched field in this observed response.")
            }
        }
        sentences.append("This is a deterministic summary of one observed Search response, not demand data.")

        let variants = mineVariants(from: analysis)
        return ResearchInsight(
            positioningAngle: sentences.joined(separator: " "),
            variants: variants
        )
    }

    /// 2-3 word phrases appearing in ≥2 distinct result titles, excluding the
    /// searched keyword itself. Same refuse-to-invent rule as the Scout's
    /// expander: every variant is verbatim from observed titles.
    static func mineVariants(from analysis: KeywordResearchResult) -> [ResearchInsight.Variant] {
        let original = analysis.keyword.lowercased()
        var counts: [String: Int] = [:]
        for row in analysis.top {
            let words = row.name.lowercased()
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .map(String.init)
                .filter { $0.count > 2 && !stopwords.contains($0) }
            var phrases = Set<String>()
            for size in 2...3 where words.count >= size {
                for start in 0...(words.count - size) {
                    phrases.insert(words[start..<(start + size)].joined(separator: " "))
                }
            }
            for phrase in phrases { counts[phrase, default: 0] += 1 }
        }
        return counts
            .filter { $0.value >= 2 && $0.key != original && !original.contains($0.key) }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(6)
            .map { phrase, count in
                ResearchInsight.Variant(
                    keyword: phrase,
                    rationale: "Appears in \(count) result titles in this observed response."
                )
            }
    }

    private static let stopwords: Set<String> = [
        "the", "and", "for", "with", "your", "you", "app", "apps", "free",
        "pro", "plus", "best", "new", "get", "all", "one", "top",
    ]
}

// MARK: - Review reply heuristics

public enum ReviewReplyHeuristics {
    /// Template replies by rating band. Plain, safe, ≤300 characters - a
    /// starting point the user edits, never a claim of AI understanding.
    public static func draft(for review: Review, appName: String) -> String {
        let issue = review.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch review.rating {
        case 1, 2:
            let reference = issue.map { " about “\(String($0.prefix(60)))”" } ?? ""
            return "Sorry \(appName) let you down\(reference). This feedback goes straight into what we fix next — if you're open to it, reach out through the app's support link so we can make it right."
        case 3:
            return "Thanks for the honest feedback on \(appName) — the mixed points are noted and on the improvement list. If there's one change that would matter most to you, the support link in the app reaches us directly."
        default:
            let reference = issue.map { " — glad “\(String($0.prefix(60)))” resonated" } ?? ""
            return "Thank you for taking the time to review \(appName)\(reference). Reviews like this genuinely keep an indie app going."
        }
    }
}

// MARK: - Review keyword heuristics

public enum ReviewKeywordHeuristics {
    /// Bigram/trigram mining over review text: phrases used in ≥2 distinct
    /// reviews, stopword- and brand-filtered. Noisier than the model, but
    /// every candidate is verbatim from real reviews with a real count.
    public static func extract(
        reviews: [(title: String?, body: String)],
        appName: String,
        excluding tracked: Set<String>
    ) -> [ReviewKeywordCandidate] {
        let brandWords = Set(appName.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
        var counts: [String: Int] = [:]
        for review in reviews {
            let text = "\(review.title ?? "") \(review.body)".lowercased()
            let words = text
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .map(String.init)
                .filter { $0.count > 2 && !stopwords.contains($0) && !brandWords.contains($0) }
            var phrases = Set<String>()
            for size in 2...3 where words.count >= size {
                for start in 0...(words.count - size) {
                    phrases.insert(words[start..<(start + size)].joined(separator: " "))
                }
            }
            // One count per distinct review, not per occurrence.
            for phrase in phrases { counts[phrase, default: 0] += 1 }
        }
        return counts
            .filter { $0.value >= 2 && !tracked.contains($0.key) }
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(12)
            .map { phrase, count in
                ReviewKeywordCandidate(
                    keyword: phrase,
                    reason: "Phrase used in \(count) reviews (heuristic extraction).",
                    mentionCount: count
                )
            }
    }

    private static let stopwords: Set<String> = [
        "the", "and", "for", "with", "your", "you", "this", "that", "have",
        "has", "was", "are", "but", "not", "app", "apps", "its", "it's",
        "just", "really", "very", "would", "could", "use", "using", "used",
        "great", "good", "best", "love", "like", "amazing", "awesome",
        "nice", "well", "much", "more", "than", "when", "what", "all",
        "can", "get", "been", "from", "they", "there", "will", "one",
    ]
}

// MARK: - Competitor intel heuristics

public enum CompetitorIntelHeuristics {
    /// Data-derived strengths/weaknesses: everything referenced comes from the
    /// competitor's actual metadata snapshot and observed keyword overlaps.
    public static func intel(for competitor: Competitor) -> CompetitorIntelResult {
        let snapshot = competitor.metadataSnapshots.sorted { $0.fetchedAt > $1.fetchedAt }.first
        var strengths: [String] = []
        var weaknesses: [String] = []

        if let ratings = competitor.ratingCount {
            if ratings >= 10_000 {
                strengths.append("Established social proof: \(ratings.formatted()) ratings.")
            } else if ratings < 1_000 {
                weaknesses.append("Thin social proof: only \(ratings.formatted()) ratings — outrankable on trust signals.")
            }
        }

        let strongOverlaps = competitor.overlaps
            .filter { $0.latestPosition <= 10 }
            .sorted { $0.latestPosition < $1.latestPosition }
        if let best = strongOverlaps.first, let kw = best.trackedKeyword?.keyword {
            strengths.append("Ranks #\(best.latestPosition) for your shared keyword “\(kw)”.")
        }
        let weakOverlaps = competitor.overlaps
            .filter { $0.latestPosition > 50 }
            .sorted { $0.latestPosition < $1.latestPosition }
        if let weak = weakOverlaps.first, let kw = weak.trackedKeyword?.keyword {
            weaknesses.append("Only #\(weak.latestPosition) for “\(kw)” — a shared keyword where they're beatable.")
        }

        if let s = snapshot {
            if let sub = s.subtitle, !sub.isEmpty {
                strengths.append("Uses the subtitle field: “\(String(sub.prefix(40)))”.")
            } else {
                weaknesses.append("No subtitle observed — they're leaving a 30-character ranking field on the table.")
            }
            if let desc = s.appDescription {
                if desc.count < 500 {
                    weaknesses.append("Short description (\(desc.count) chars) — little keyword coverage or conversion copy.")
                }
            }
        }

        if strengths.isEmpty {
            strengths.append("No standout strengths in the observed metadata — competition here is winnable on execution.")
        }
        if weaknesses.isEmpty {
            weaknesses.append("No obvious gaps in the observed metadata — differentiate on features or a narrower audience instead.")
        }
        return CompetitorIntelResult(
            strengths: Array(strengths.prefix(3)),
            weaknesses: Array(weaknesses.prefix(3))
        )
    }
}

// MARK: - Review action heuristics

public enum ReviewActionHeuristics {
    /// The most-mentioned complaint is the action; with no complaint, a
    /// feature request; with neither, the top praise becomes marketing
    /// material.
    public static func topAction(themes: [ReviewTheme]) -> String? {
        let sorted = themes.sorted { $0.reviewCount > $1.reviewCount }
        if let complaint = sorted.first(where: { $0.sentiment == .complaint }) {
            return "Address “\(complaint.label)” — \(complaint.reviewCount) reviews mention it, the most of any complaint."
        }
        if let request = sorted.first(where: { $0.sentiment == .featureRequest }) {
            return "“\(request.label)” is your most-requested feature (\(request.reviewCount) mentions) — worth a spot on the roadmap or a reply explaining your plan."
        }
        if let top = sorted.first {
            return "“\(top.label)” leads your reviews (\(top.reviewCount) mentions) — feature it in your subtitle or first screenshot."
        }
        return nil
    }
}
