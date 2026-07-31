//
//  ScoutNarrator.swift
//  OrbionKit
//
//  Turns measured evidence into a readable build brief.
//
//  THE RULE THIS FILE EXISTS TO ENFORCE
//  Every number, market, keyword and quote in the output is read from the
//  ScoutOpportunity that the pipeline measured. Nothing here invents a figure,
//  and nothing calls a language model to obtain one. A model asked to "write a
//  brief" will cheerfully produce a plausible market size, and a fabricated
//  number is indistinguishable from a real one once it is on the page.
//
//  So the brief is assembled deterministically from evidence. If a model is
//  later used to smooth the prose, it must be handed this text and asked to
//  rewrite *wording only* -- the numbers are already fixed.
//
//  The counter-case is not decoration. A tool that only ever says yes is worse
//  than no tool, because it launders a hunch into apparent evidence. Every brief
//  carries the strongest honest argument against building the thing.
//

import Foundation

public enum ScoutNarrator {

    public static func brief(for opportunity: ScoutOpportunity) -> String {
        let best = opportunity.best
        let home = opportunity.home
        var lines: [String] = []

        let market = best.country.uppercased()
        lines.append("Target \"\(opportunity.keyword)\" in \(market).")

        // Where the keyword came from is itself evidence about interest.
        switch opportunity.source {
        case .appleHint:
            if let rank = best.hintRank {
                lines.append(
                    "Apple's own App Store search suggests this term (position \(rank + 1) in \(market)). "
                    + "That is ordinal interest, not a search-volume figure.")
            } else {
                lines.append("Apple suggested this term in at least one storefront checked.")
            }
        case .serpNGram:
            lines.append(
                "This phrase was mined from the titles of apps already ranking for the seed, "
                + "so it is a term real developers chose to target.")
        case .seed:
            lines.append("This was the seed term.")
        }

        if let avg = best.top10AvgRatingCount {
            lines.append(
                "The \(market) top 10 averages \(formatted(avg)) ratings and the result is "
                + "\"\(best.verdict.displayName.lowercased())\". \(best.verdictReason)")
        }

        // Cross-market arbitrage is the most actionable single output.
        if let lead = opportunity.arbitrage.first, lead.country != home.country {
            lines.append(
                "\(lead.country.uppercased()) scores \(String(format: "%.2f", lead.delta)) higher "
                + "than \(home.country.uppercased()) on room to enter, so launching there first "
                + "faces weaker incumbents than the home market.")
        }

        if !opportunity.complaints.isEmpty {
            let top = opportunity.complaints.prefix(3)
                .map { "\($0.label.lowercased()) (\($0.mentions) reviews)" }
                .joined(separator: ", ")
            lines.append(
                "Users of the incumbents complain most about \(top). "
                + "Those are the gaps a new entrant can build against.")
        }

        return lines.joined(separator: " ")
    }

    public static func counterCase(for opportunity: ScoutOpportunity) -> String {
        var objections: [String] = []
        let best = opportunity.best

        if best.score.hasNoInterestEvidence {
            objections.append(
                "Apple's search never suggested this term in any storefront checked, so there is "
                + "no evidence anyone searches for it. Low competition may simply mean no demand.")
        }
        if best.resultCount < 10 {
            objections.append(
                "Only \(best.resultCount) apps rank for this term. A near-empty result list is "
                + "more often a dead keyword than an untapped one.")
        }
        if let avg = best.top10AvgRatingCount, avg > 50_000 {
            objections.append(
                "The top 10 averages \(formatted(avg)) ratings. Incumbents that established are "
                + "rarely displaced by a better feature alone.")
        }
        if best.score.fragmentation < 0.35 {
            objections.append(
                "Ratings are concentrated in one or two dominant apps rather than spread across "
                + "the SERP, which is the hardest shape of market to enter.")
        }
        if opportunity.complaints.isEmpty {
            objections.append(
                "No recurring complaint themes were found in incumbent reviews, so there is no "
                + "specific unmet need identified here — only room in the rankings.")
        } else if let top = opportunity.complaints.first, top.label == "Pricing and paywalls" {
            objections.append(
                "The loudest complaint is pricing. Users angry about paywalls are often unwilling "
                + "to pay at all, which is a hard segment to monetise.")
        }

        objections.append(
            "None of these signals measure demand, revenue, or profitability. They describe how "
            + "crowded the search results are, and nothing more.")

        return objections.joined(separator: " ")
    }

    /// Attach narrative to every opportunity. Pure and deterministic.
    public static func annotate(_ opportunities: [ScoutOpportunity]) -> [ScoutOpportunity] {
        opportunities.map { opportunity in
            var copy = opportunity
            copy.brief = brief(for: opportunity)
            copy.counterCase = counterCase(for: opportunity)
            copy.narrativeProvider = "orbion-deterministic"
            return copy
        }
    }

    static func formatted(_ value: Double) -> String {
        switch value {
        case 1_000_000...: return String(format: "%.1fm", value / 1_000_000)
        case 1_000...: return String(format: "%.1fk", value / 1_000)
        default: return String(Int(value))
        }
    }
}
