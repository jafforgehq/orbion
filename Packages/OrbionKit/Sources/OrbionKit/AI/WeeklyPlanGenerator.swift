//
//  WeeklyPlanGenerator.swift
//  Orbion
//
//  Generates the weekly ASO plan from the local data set. v1 uses a deterministic
//  heuristic generator that produces a real, useful plan without any AI call.
//  Phase 8 will swap in Foundation Models on-device generation behind the same
//  API; that's why the result shape (`WeeklyPlanOutput`) mirrors the @Generable
//  schema in spec §5.9.
//

import Foundation
import SwiftData

public struct WeeklyPlanOutput: Codable, Sendable {
    public let executiveSummary: String
    public let wins: [String]
    public let losses: [String]
    public let competitorObservations: [String]
    public let keywordOpportunities: [KeywordOpportunity]
    public let recommendedMetadataTest: MetadataTest?
    public let keywordsToAvoid: [KeywordAvoid]
    public let nextActions: [String]
    public let markdownReport: String

    public struct KeywordOpportunity: Codable, Sendable {
        public enum Confidence: String, Codable, Sendable { case high, medium, low }
        public let keyword: String
        public let country: String
        public let currentRank: Int?
        public let reason: String
        public let recommendedAction: String
        public let confidence: Confidence
    }

    public struct MetadataTest: Codable, Sendable {
        public let changeType: String
        public let before: String?
        public let after: String
        public let reason: String
        public let targetKeywords: [String]
    }

    public struct KeywordAvoid: Codable, Sendable {
        public let keyword: String
        public let reason: String
    }
}

@MainActor
public final class WeeklyPlanGenerator {
    public static let shared = WeeklyPlanGenerator()

    public func generate(forApp app: TrackedApp, in context: ModelContext) async throws {
        // Always compute the heuristic plan - it's the fallback and the source
        // for the structured fields the UI renders.
        let plan = build(for: app)

        // Try to enrich with Foundation Models on-device LLM. If unavailable
        // or it fails, ship the heuristic plan as-is.
        var finalPlan = plan
        var providerLabel = "orbion-heuristic"
        var modelLabel = "v1"
        var provider = AIProvider.orbionHeuristic
        if let enriched = await tryFoundationModelsEnrichment(plan: plan, app: app) {
            finalPlan = enriched
            providerLabel = "foundation-models"
            modelLabel = "system-language-model"
            provider = .foundationModels
        }

        let weekStart = DateMath.startOfWeekUTC()
        let weekEnd = DateMath.endOfWeekUTC()
        let json = (try? JSONEncoder().encode(finalPlan)) ?? Data()
        let report = WeeklyASOReport(
            weekStartDate: weekStart,
            weekEndDate: weekEnd,
            reportJSON: json,
            reportMarkdown: finalPlan.markdownReport,
            aiProvider: provider,
            app: app
        )
        context.insert(report)

        let log = AIGenerationLog(
            generationType: .weeklyPlan,
            provider: providerLabel,
            model: modelLabel,
            input: Data(),
            output: json,
            app: app
        )
        context.insert(log)
        try? context.save()
    }

    /// Asks Foundation Models to rewrite the prose sections of the plan
    /// (executiveSummary, markdownReport, nextActions) using the heuristic
    /// data as the source of truth. Returns nil on any failure.
    private func tryFoundationModelsEnrichment(plan: WeeklyPlanOutput, app: TrackedApp) async -> WeeklyPlanOutput? {
        guard #available(macOS 26, *) else { return nil }
        let prompt = buildFMPrompt(plan: plan, app: app)
        do {
            let fm = try await FoundationModelsClient.shared.generateWeeklyPlan(prompt: prompt)
            return mergeHeuristicWithFM(plan: plan, fm: fm)
        } catch {
            return nil
        }
    }

    private func buildFMPrompt(plan: WeeklyPlanOutput, app: TrackedApp) -> String {
        var lines: [String] = []
        lines.append("You write a weekly App Store Optimization plan for an indie iOS developer.")
        lines.append("App: \(app.name)\(app.primaryGenre.map { " · \($0)" } ?? "") · country \(app.country.uppercased())")
        lines.append("")
        lines.append("DATA SUMMARY (already computed; use to ground every claim):")
        if !plan.wins.isEmpty {
            lines.append("Wins this week:")
            for w in plan.wins { lines.append("- \(w)") }
        }
        if !plan.losses.isEmpty {
            lines.append("Losses this week:")
            for l in plan.losses { lines.append("- \(l)") }
        }
        if !plan.competitorObservations.isEmpty {
            lines.append("Competitor moves:")
            for c in plan.competitorObservations { lines.append("- \(c)") }
        }
        if !plan.keywordOpportunities.isEmpty {
            lines.append("Opportunity keywords:")
            for opp in plan.keywordOpportunities {
                lines.append("- \(opp.keyword) (\(opp.country)) observed_position=\(opp.currentRank.map(String.init) ?? "-") confidence=\(opp.confidence.rawValue)")
            }
        }
        lines.append("")
        lines.append("Return a structured plan. Be concrete and specific. No marketing fluff. Avoid empty platitudes.")
        return lines.joined(separator: "\n")
    }

    /// Combines the heuristic data (which uses authoritative SwiftData) with
    /// the LLM's prose. The structured fields stay heuristic; the prose gets
    /// the LLM treatment.
    private func mergeHeuristicWithFM(plan: WeeklyPlanOutput, fm: Any) -> WeeklyPlanOutput {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *), let fm = fm as? FMWeeklyPlan else { return plan }
        let nextActions = fm.nextActions.isEmpty ? plan.nextActions : fm.nextActions
        let markdown = buildMarkdown(
            summary: fm.executiveSummary,
            wins: plan.wins,
            losses: plan.losses,
            competitorObservations: plan.competitorObservations,
            opportunities: plan.keywordOpportunities,
            metadataTest: plan.recommendedMetadataTest,
            avoid: plan.keywordsToAvoid,
            nextActions: nextActions
        )
        return WeeklyPlanOutput(
            executiveSummary: fm.executiveSummary,
            wins: plan.wins,
            losses: plan.losses,
            competitorObservations: plan.competitorObservations,
            keywordOpportunities: plan.keywordOpportunities,
            recommendedMetadataTest: plan.recommendedMetadataTest,
            keywordsToAvoid: plan.keywordsToAvoid,
            nextActions: nextActions,
            markdownReport: markdown
        )
        #else
        return plan
        #endif
    }

    // MARK: - Heuristic implementation

    private func build(for app: TrackedApp) -> WeeklyPlanOutput {
        let keywords = app.trackedKeywords.filter { $0.status == .active }
        let competitors = app.competitors.filter { $0.status == .active }
            .sorted { (NSDecimalNumber(decimal: $0.competitorScore).doubleValue) > (NSDecimalNumber(decimal: $1.competitorScore).doubleValue) }
        let themes = app.reviewThemes.sorted { $0.reviewCount > $1.reviewCount }

        let movements = computeMovements(keywords: keywords)
        let wins = movements.filter { $0.delta < 0 }.prefix(4).map { mv in
            "\(mv.keyword) moved from #\(mv.before) to #\(mv.after) (\(mv.delta))."
        }
        let losses = movements.filter { $0.delta > 0 }.prefix(4).map { mv in
            "\(mv.keyword) slipped from #\(mv.before) to #\(mv.after) (+\(mv.delta))."
        }

        let competitorObservations = competitors.prefix(3).map { comp -> String in
            let overlapCount = comp.overlaps.count
            let top10Count = comp.overlaps.filter { $0.latestPosition <= 10 }.count
            return "\(comp.name ?? comp.externalAppStoreId) overlaps on \(overlapCount) of your keywords (\(top10Count) in top 10)."
        }

        let opportunities = buildOpportunities(keywords: keywords)
        let metadataTest = buildMetadataTest(app: app, keywords: keywords)
        let avoid = buildAvoidList(keywords: keywords)
        let nextActions = buildNextActions(opportunities: opportunities, metadataTest: metadataTest, themes: themes)

        let summary = buildExecutiveSummary(
            app: app,
            wins: wins.count,
            losses: losses.count,
            opportunities: opportunities.count,
            themesCount: themes.count
        )
        let markdown = buildMarkdown(
            summary: summary,
            wins: Array(wins),
            losses: Array(losses),
            competitorObservations: Array(competitorObservations),
            opportunities: opportunities,
            metadataTest: metadataTest,
            avoid: avoid,
            nextActions: nextActions
        )

        return WeeklyPlanOutput(
            executiveSummary: summary,
            wins: Array(wins),
            losses: Array(losses),
            competitorObservations: Array(competitorObservations),
            keywordOpportunities: opportunities,
            recommendedMetadataTest: metadataTest,
            keywordsToAvoid: avoid,
            nextActions: nextActions,
            markdownReport: markdown
        )
    }

    private struct Movement {
        let keyword: String
        let before: Int
        let after: Int
        let delta: Int
    }

    private func computeMovements(keywords: [TrackedKeyword]) -> [Movement] {
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        var out: [Movement] = []
        for kw in keywords {
            let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
            guard let latest = sorted.first, let lp = latest.position,
                  let earlier = sorted.first(where: { $0.checkedAt <= cutoff }), let ep = earlier.position
            else { continue }
            let delta = lp - ep
            if delta == 0 { continue }
            out.append(Movement(keyword: kw.keyword, before: ep, after: lp, delta: delta))
        }
        out.sort { abs($0.delta) > abs($1.delta) }
        return out
    }

    private func buildOpportunities(keywords: [TrackedKeyword]) -> [WeeklyPlanOutput.KeywordOpportunity] {
        keywords.compactMap { kw -> WeeklyPlanOutput.KeywordOpportunity? in
            let latest = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }.first
            let pos = latest?.position
            // Only keywords ranking 11-60 - these are the realistic improvement targets.
            guard let p = pos, (11...60).contains(p) else { return nil }
            let confidence: WeeklyPlanOutput.KeywordOpportunity.Confidence
            switch p {
            case 11...30: confidence = .high
            case 31...50: confidence = .medium
            default: confidence = .low
            }
            return WeeklyPlanOutput.KeywordOpportunity(
                keyword: kw.keyword,
                country: kw.country,
                currentRank: pos,
                reason: "Observed at #\(p) in the latest Apple Search response - investigate targeted metadata changes.",
                recommendedAction: "Add `\(kw.keyword)` to the subtitle if not already present, and ensure it appears in the first 100 chars of description.",
                confidence: confidence
            )
        }
        .prefix(5)
        .map { $0 }
    }

    private func buildMetadataTest(app: TrackedApp, keywords: [TrackedKeyword]) -> WeeklyPlanOutput.MetadataTest? {
        // Pick the top opportunity keyword and suggest a subtitle test.
        let opp = keywords.compactMap { kw -> (TrackedKeyword, Int)? in
            guard let pos = kw.rankings.sorted(by: { $0.checkedAt > $1.checkedAt }).first?.position,
                  (11...30).contains(pos) else { return nil }
            return (kw, pos)
        }
        .sorted(by: { $0.1 < $1.1 })
        .first
        guard let (kw, pos) = opp else { return nil }
        let latestSubtitle = app.metadataSnapshots
            .sorted(by: { $0.fetchedAt > $1.fetchedAt }).first?.subtitle
        return WeeklyPlanOutput.MetadataTest(
            changeType: "subtitle",
            before: latestSubtitle,
            after: "Top \(kw.keyword.capitalized) for \(app.primaryGenre ?? "your category")",
            reason: "Currently #\(pos) for `\(kw.keyword)`. Adding the keyword to subtitle is the highest-leverage change.",
            targetKeywords: [kw.keyword]
        )
    }

    private func buildAvoidList(keywords: [TrackedKeyword]) -> [WeeklyPlanOutput.KeywordAvoid] {
        keywords.compactMap { kw -> WeeklyPlanOutput.KeywordAvoid? in
            let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
            // Suggest dropping if not found in last 3 checks.
            let recent = sorted.prefix(3)
            if recent.count >= 3 && recent.allSatisfy({ $0.position == nil }) {
                return WeeklyPlanOutput.KeywordAvoid(
                    keyword: kw.keyword,
                    reason: "Hasn't appeared in the top 200 across recent checks. Either too saturated or too off-topic for your app - consider pausing."
                )
            }
            return nil
        }
        .prefix(3)
        .map { $0 }
    }

    private func buildNextActions(opportunities: [WeeklyPlanOutput.KeywordOpportunity],
                                  metadataTest: WeeklyPlanOutput.MetadataTest?,
                                  themes: [ReviewTheme]) -> [String] {
        var actions: [String] = []
        if let test = metadataTest {
            actions.append("Run the recommended \(test.changeType) test targeting \(test.targetKeywords.joined(separator: ", ")).")
        }
        if let opp = opportunities.first(where: { $0.confidence == .high }) {
            actions.append("Investigate `\(opp.keyword)` with the recommended action above, then compare later observations.")
        }
        if let painPoint = themes.first(where: { $0.sentiment == .complaint }), painPoint.reviewCount >= 5 {
            actions.append("Address the recurring complaint \"\(painPoint.label)\" - \(painPoint.reviewCount) reviews mention it.")
        }
        if actions.isEmpty {
            actions.append("Sync while Orbion is open and revisit next week - you don't have enough signal for a confident next action yet.")
        }
        return actions
    }

    private func buildExecutiveSummary(app: TrackedApp, wins: Int, losses: Int, opportunities: Int, themesCount: Int) -> String {
        var bits: [String] = []
        if wins + losses == 0 {
            bits.append("Quiet week for \(app.name).")
        } else {
            bits.append("\(app.name) had \(wins) win\(wins == 1 ? "" : "s") and \(losses) loss\(losses == 1 ? "" : "es") this week.")
        }
        if opportunities > 0 {
            bits.append("\(opportunities) keyword\(opportunities == 1 ? "" : "s") sit in the 11-60 sweet spot - the most realistic targets to push into the top 10.")
        }
        if themesCount > 0 {
            bits.append("Review themes are clustered (\(themesCount)) and show up in the actions below.")
        }
        return bits.joined(separator: " ")
    }

    private func buildMarkdown(summary: String,
                               wins: [String],
                               losses: [String],
                               competitorObservations: [String],
                               opportunities: [WeeklyPlanOutput.KeywordOpportunity],
                               metadataTest: WeeklyPlanOutput.MetadataTest?,
                               avoid: [WeeklyPlanOutput.KeywordAvoid],
                               nextActions: [String]) -> String {
        var out = "## Weekly ASO Plan\n\n"
        out += summary + "\n\n"

        if !wins.isEmpty {
            out += "### Wins\n"
            for w in wins { out += "- \(w)\n" }
            out += "\n"
        }
        if !losses.isEmpty {
            out += "### Losses\n"
            for l in losses { out += "- \(l)\n" }
            out += "\n"
        }
        if !competitorObservations.isEmpty {
            out += "### Competitor moves\n"
            for c in competitorObservations { out += "- \(c)\n" }
            out += "\n"
        }
        if !opportunities.isEmpty {
            out += "### Keyword opportunities\n"
            for opp in opportunities {
                out += "- **\(opp.keyword)** (\(opp.country.uppercased())) - latest observed position #\(opp.currentRank.map(String.init) ?? "-"). \(opp.reason) _Confidence: \(opp.confidence.rawValue)._\n"
                out += "  - Action: \(opp.recommendedAction)\n"
            }
            out += "\n"
        }
        if let test = metadataTest {
            out += "### Recommended metadata test\n"
            out += "- Change type: **\(test.changeType)**\n"
            if let before = test.before { out += "- Before: \(before)\n" }
            out += "- After: \(test.after)\n"
            out += "- Reason: \(test.reason)\n"
            out += "- Targets: \(test.targetKeywords.joined(separator: ", "))\n\n"
        }
        if !avoid.isEmpty {
            out += "### Keywords to avoid / drop\n"
            for a in avoid { out += "- **\(a.keyword)** - \(a.reason)\n" }
            out += "\n"
        }
        out += "### Next actions\n"
        for action in nextActions { out += "- \(action)\n" }
        return out
    }
}
