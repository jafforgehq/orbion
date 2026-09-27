//
//  main.swift
//  orbion-mcp
//
//  An MCP server exposing Orbion's research and Scout pipeline to AI clients.
//
//  The point is to put App Store research where a serial app builder already
//  works: in the editor, while deciding what to build next. Research questions
//  answer in one call; the Scout runs for minutes and is therefore start/poll.
//
//  ON TRUTHFULNESS
//  Tool descriptions below are the only context the calling model gets about
//  what these numbers mean. They state explicitly what each signal is *not* --
//  in particular that nothing here measures search volume, demand, revenue, or
//  profitability. Without that, a model reading "difficulty 75%" will happily
//  relay it to the user as market demand. Please keep those caveats intact.
//

import Foundation
import MCP
import OrbionKit

let registry = ScoutRegistry()
let pipeline = ScoutPipeline()

let encoder: JSONEncoder = {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys]
    e.dateEncodingStrategy = .iso8601
    return e
}()

func jsonText<T: Encodable>(_ value: T) -> String {
    (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) }
        ?? "{\"error\":\"Could not encode result\"}"
}

func ok(_ text: String) -> CallTool.Result {
    CallTool.Result(content: [.text(text: text, annotations: nil, _meta: nil)], isError: false)
}

func fail(_ message: String) -> CallTool.Result {
    CallTool.Result(content: [.text(text: message, annotations: nil, _meta: nil)], isError: true)
}

func string(_ args: [String: Value]?, _ key: String) -> String? {
    guard let raw = args?[key]?.stringValue else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

func stringArray(_ args: [String: Value]?, _ key: String) -> [String]? {
    guard let raw = args?[key]?.arrayValue else { return nil }
    let values = raw.compactMap(\.stringValue).filter { !$0.isEmpty }
    return values.isEmpty ? nil : values
}

/// A Scout run id, under either spelling. `orbion_scout_start` returns it as
/// `runId` while the other Scout tools take `run_id`, and an agent that copied
/// the key it had just been shown was told the run did not exist. It concluded
/// the server had restarted and started the run again, while the "lost" run went
/// on spending its rate-limited requests in the background.
func runId(_ args: [String: Value]?) -> String? {
    string(args, "run_id") ?? string(args, "runId")
}

// MARK: - Server

let server = Server(
    name: "orbion",
    version: "0.1.0",
    capabilities: .init(tools: .init(listChanged: false)))

let provenanceNote = """
Signals come from Apple's public App Store endpoints. They describe how CROWDED \
a keyword's results are and whether Apple's own search suggests the term. They are \
NOT search volume, demand, revenue, downloads, or profitability, and must never be \
reported as such.
"""

await server.withMethodHandler(ListTools.self) { _ in
    .init(tools: [
        Tool(
            name: "orbion_research_keyword",
            description: """
            Analyse one App Store keyword in one storefront. Returns a verdict \
            (wide_open / workable / saturated / brutal), competitor-weakness and \
            difficulty scores, top-10 rating statistics, and the ranking apps.
            Use before building something, to see who already owns a term.
            \(provenanceNote)
            """,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "keyword": .object([
                        "type": .string("string"),
                        "description": .string("The search term to analyse."),
                    ]),
                    "country": .object([
                        "type": .string("string"),
                        "description": .string("Two-letter storefront code, e.g. us, de, br. Defaults to us."),
                    ]),
                ]),
                "required": .array([.string("keyword")]),
            ])),

        Tool(
            name: "orbion_compare_markets",
            description: """
            Run the same keyword across several storefronts and compare how \
            crowded each one is. Use to find a market where a term is enterable \
            even though it is saturated at home.
            \(provenanceNote)
            """,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "keyword": .object(["type": .string("string")]),
                    "countries": .object([
                        "type": .string("array"),
                        "items": .object(["type": .string("string")]),
                        "description": .string("Storefront codes. Defaults to us, gb, de, br, jp."),
                    ]),
                ]),
                "required": .array([.string("keyword")]),
            ])),

        Tool(
            name: "orbion_keyword_suggestions",
            description: """
            Real App Store search autocomplete for a term, in one storefront. \
            Results are ORDERED BY APPLE and the position is the only strength \
            cue: treat it as ordinal interest ("Apple suggests this, ranked 3rd"), \
            never as a volume number. Returns empty for unmapped storefronts.
            """,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "term": .object(["type": .string("string")]),
                    "country": .object(["type": .string("string")]),
                ]),
                "required": .array([.string("term")]),
            ])),

        Tool(
            name: "orbion_scout_start",
            description: """
            Start an autonomous opportunity scout from one seed keyword. It \
            expands the seed using Apple's suggestions and the titles of ranking \
            apps, triages candidates, sweeps survivors across storefronts to find \
            markets where a term is easier, and mines the 1-3 star reviews of \
            incumbents for unmet needs.
            Takes SEVERAL MINUTES because every request is rate limited. Returns a \
            run_id immediately; poll orbion_scout_status, then orbion_scout_result.
            \(provenanceNote)
            """,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "seed": .object([
                        "type": .string("string"),
                        "description": .string("Seed keyword, e.g. 'habit tracker'."),
                    ]),
                    "country": .object([
                        "type": .string("string"),
                        "description": .string("Home storefront. Defaults to us."),
                    ]),
                    "markets": .object([
                        "type": .string("array"),
                        "items": .object(["type": .string("string")]),
                        "description": .string("Storefronts to compare. Defaults to us, gb, de, br, jp."),
                    ]),
                ]),
                "required": .array([.string("seed")]),
            ])),

        Tool(
            name: "orbion_scout_status",
            description: "Progress of a Scout run: stage, fraction complete, and elapsed time.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(["run_id": .object([
                    "type": .string("string"),
                    "description": .string("The runId that orbion_scout_start returned."),
                ])]),
                "required": .array([.string("run_id")]),
            ])),

        Tool(
            name: "orbion_scout_result",
            description: """
            Full result of a completed Scout run: ranked opportunities, per-market \
            scores, cross-market arbitrage, and complaint themes mined from \
            incumbent reviews with verbatim quotes.
            Always read and relay the `limitations` array — it records what the run \
            could not do, so a capped run is not presented as exhaustive.
            """,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(["run_id": .object([
                    "type": .string("string"),
                    "description": .string("The runId that orbion_scout_start returned."),
                ])]),
                "required": .array([.string("run_id")]),
            ])),

        Tool(
            name: "orbion_scout_cancel",
            description: "Cancel a running Scout.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(["run_id": .object([
                    "type": .string("string"),
                    "description": .string("The runId that orbion_scout_start returned."),
                ])]),
                "required": .array([.string("run_id")]),
            ])),

        Tool(
            name: "orbion_list_tracked_apps",
            description: """
            Apps the user tracks in the Orbion desktop app, with keyword counts and \
            best current rank. Read-only. Requires Orbion to have been launched at \
            least once so its shared database exists.
            """,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([:]),
            ])),
    ])
}

await server.withMethodHandler(CallTool.self) { params in
    switch params.name {

    case "orbion_research_keyword":
        guard let keyword = string(params.arguments, "keyword") else {
            return fail("`keyword` is required.")
        }
        let country = (string(params.arguments, "country") ?? "us").lowercased()
        do {
            let results = try await iTunesSearchClient.shared.search(
                term: keyword, country: country).results
            let analysis = KeywordResearchAnalyzer.analyze(
                keyword: keyword, country: country, results: results)
            return ok(jsonText(analysis))
        } catch {
            return fail("Search failed for \"\(keyword)\" in \(country.uppercased()): \(error)")
        }

    case "orbion_compare_markets":
        guard let keyword = string(params.arguments, "keyword") else {
            return fail("`keyword` is required.")
        }
        let countries = (stringArray(params.arguments, "countries")
            ?? ["us", "gb", "de", "br", "jp"]).map { $0.lowercased() }

        var rows: [KeywordResearchResult] = []
        var unreachable: [String] = []
        for country in countries {
            do {
                let results = try await iTunesSearchClient.shared.search(
                    term: keyword, country: country).results
                rows.append(KeywordResearchAnalyzer.analyze(
                    keyword: keyword, country: country, results: results))
            } catch {
                // Surfaced rather than silently dropped, so a partial comparison
                // is never mistaken for a complete one.
                unreachable.append(country.uppercased())
            }
        }
        struct Comparison: Encodable {
            let keyword: String
            let markets: [KeywordResearchResult]
            let unreachableMarkets: [String]
        }
        return ok(jsonText(Comparison(
            keyword: keyword, markets: rows, unreachableMarkets: unreachable)))

    case "orbion_keyword_suggestions":
        guard let term = string(params.arguments, "term") else {
            return fail("`term` is required.")
        }
        let country = (string(params.arguments, "country") ?? "us").lowercased()
        struct Suggestions: Encodable {
            let term: String
            let country: String
            let suggestions: [AppleHintSuggestion]
            let note: String
        }
        guard AppleHintsClient.supports(country: country) else {
            return ok(jsonText(Suggestions(
                term: term, country: country, suggestions: [],
                note: "No verified suggestion storefront is mapped for \(country.uppercased()).")))
        }
        let hints = await AppleHintsClient.shared.hints(for: term, country: country)
        return ok(jsonText(Suggestions(
            term: term, country: country, suggestions: hints,
            note: "Rank is Apple's ordering, not a volume figure.")))

    case "orbion_scout_start":
        guard let seed = string(params.arguments, "seed") else {
            return fail("`seed` is required.")
        }
        let country = (string(params.arguments, "country") ?? "us").lowercased()
        let markets = (stringArray(params.arguments, "markets")
            ?? ["us", "gb", "de", "br", "jp"]).map { $0.lowercased() }
        let config = ScoutConfig(comparisonMarkets: markets)
        let others = markets.filter { $0 != country }.count
        let id = await registry.start(
            seed: seed, country: country, config: config, pipeline: pipeline)

        struct Started: Encodable {
            let runId: String
            let seed: String
            let homeCountry: String
            let markets: [String]
            let estimatedRequests: Int
            let note: String
        }
        return ok(jsonText(Started(
            runId: id, seed: seed, homeCountry: country, markets: markets,
            estimatedRequests: config.estimatedRequests(otherMarkets: others),
            note: "Requests are rate limited, so expect several minutes. "
                + "Poll orbion_scout_status before requesting the result.")))

    case "orbion_scout_status":
        // A missing id and an unknown one are different problems, and reporting
        // the first as the second is what sent callers off to restart live runs.
        guard let id = runId(params.arguments) else {
            return fail("`run_id` is required.")
        }
        guard let entry = await registry.entry(id: id) else {
            return fail("Unknown run_id \(id). Runs live only for the lifetime of this server process.")
        }
        struct Status: Encodable {
            let runId: String
            let status: String
            let stage: String
            let stageDescription: String
            let progress: Double
            let elapsedSeconds: Int
            let error: String?
        }
        return ok(jsonText(Status(
            runId: id,
            status: entry.status.rawValue,
            stage: entry.stage.rawValue,
            stageDescription: entry.stage.displayName,
            progress: entry.progress,
            elapsedSeconds: Int((entry.finishedAt ?? Date()).timeIntervalSince(entry.startedAt)),
            error: entry.error)))

    case "orbion_scout_result":
        guard let id = runId(params.arguments) else {
            return fail("`run_id` is required.")
        }
        guard let entry = await registry.entry(id: id) else {
            return fail("Unknown run_id \(id). Runs live only for the lifetime of this server process.")
        }
        guard let report = entry.report else {
            if let error = entry.error { return fail("Run \(entry.status.rawValue): \(error)") }
            return fail("Run is still \(entry.status.rawValue) "
                + "(\(entry.stage.displayName), \(Int(entry.progress * 100))%). Poll status first.")
        }
        return ok(jsonText(report))

    case "orbion_scout_cancel":
        guard let id = runId(params.arguments) else {
            return fail("`run_id` is required.")
        }
        let cancelled = await registry.cancel(id: id)
        return ok(cancelled ? "Cancelled \(id)." : "Run \(id) was not running.")

    case "orbion_list_tracked_apps":
        do {
            let apps = try await MainActor.run { try StoreReader.trackedApps() }
            return ok(jsonText(apps))
        } catch {
            return fail(error.localizedDescription)
        }

    default:
        return fail("Unknown tool: \(params.name)")
    }
}

// `--selftest` runs the pipeline against the live endpoints without an MCP
// client attached, so the network path can be verified directly.
if CommandLine.arguments.contains("--selftest") {
    let seed = CommandLine.arguments.last.flatMap { $0.hasPrefix("--") ? nil : $0 } ?? "habit tracker"
    FileHandle.standardError.write(Data("Scouting \"\(seed)\"…\n".utf8))
    let config = ScoutConfig(
        maxCandidates: 6, triageSurvivors: 2, comparisonMarkets: ["us", "de"],
        mineTopN: 1, incumbentsPerKeyword: 2, reviewPagesPerApp: 1)
    do {
        let report = try await pipeline.run(
            seed: seed, homeCountry: "us", config: config,
            progress: { stage, value in
                FileHandle.standardError.write(
                    Data("  \(stage.displayName): \(Int(value * 100))%\n".utf8))
            })
        print(jsonText(report))
    } catch {
        FileHandle.standardError.write(Data("selftest failed: \(error)\n".utf8))
        exit(1)
    }
} else {
    try await server.start(transport: StdioTransport())
    await server.waitUntilCompleted()
}
