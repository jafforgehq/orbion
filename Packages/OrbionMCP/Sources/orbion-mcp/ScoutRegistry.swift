//
//  ScoutRegistry.swift
//  orbion-mcp
//
//  Tracks Scout runs started over MCP.
//
//  A Scout run takes minutes because every request is rate limited, which is far
//  longer than a tool call should block. So `scout_start` returns immediately
//  with an id and the work continues in a detached task; the agent polls
//  `scout_status` and collects `scout_result` when it's ready.
//
//  Runs are held in memory for the lifetime of the server process. They are not
//  written into the app's shared store: the Orbion app may be running and
//  writing to that database at the same time, and a second writer is a risk not
//  worth taking for v1. Reads from the shared store are safe and are what
//  `list_tracked_apps` uses.
//

import Foundation
import OrbionKit

actor ScoutRegistry {

    struct Entry {
        var stage: ScoutStage
        var progress: Double
        var status: ScoutStatus
        var startedAt: Date
        var finishedAt: Date?
        var report: ScoutReport?
        var error: String?
        var seed: String
        var country: String
    }

    private var entries: [String: Entry] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]

    func start(
        seed: String,
        country: String,
        config: ScoutConfig,
        pipeline: ScoutPipeline
    ) -> String {
        let id = UUID().uuidString
        entries[id] = Entry(
            stage: .expanding, progress: 0, status: .running,
            startedAt: Date(), finishedAt: nil, report: nil, error: nil,
            seed: seed, country: country)

        // Captured strongly and explicitly: actors are Sendable, the registry
        // lives for the whole process, and the task clears itself on completion.
        // A `[weak self]` capture here reads as a captured `var`, which is an
        // error under the Swift 6 language mode.
        let registry = self
        tasks[id] = Task {
            do {
                let report = try await pipeline.run(
                    seed: seed, homeCountry: country, config: config,
                    progress: { stage, value in
                        Task { await registry.update(id: id, stage: stage, progress: value) }
                    })
                await registry.finish(id: id, report: report)
            } catch is CancellationError {
                await registry.fail(id: id, status: .cancelled, message: "Run cancelled.")
            } catch {
                await registry.fail(id: id, status: .failed, message: String(describing: error))
            }
        }
        return id
    }

    private func update(id: String, stage: ScoutStage, progress: Double) {
        guard var entry = entries[id], entry.status == .running else { return }
        entry.stage = stage
        // Progress is reported from a detached task per callback, so ordering
        // isn't guaranteed; clamping upward keeps it monotonic for the caller.
        entry.progress = max(entry.progress, progress)
        entries[id] = entry
    }

    private func finish(id: String, report: ScoutReport) {
        guard var entry = entries[id] else { return }
        entry.status = .completed
        entry.stage = .done
        entry.progress = 1
        entry.finishedAt = Date()
        entry.report = report
        entries[id] = entry
        tasks[id] = nil
    }

    private func fail(id: String, status: ScoutStatus, message: String) {
        guard var entry = entries[id] else { return }
        entry.status = status
        entry.finishedAt = Date()
        entry.error = message
        entries[id] = entry
        tasks[id] = nil
    }

    func entry(id: String) -> Entry? { entries[id] }

    func cancel(id: String) -> Bool {
        guard let task = tasks[id] else { return false }
        task.cancel()
        return true
    }

    func allIds() -> [String] {
        entries.sorted { $0.value.startedAt > $1.value.startedAt }.map(\.key)
    }
}
