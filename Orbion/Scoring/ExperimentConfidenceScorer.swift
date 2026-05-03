//
//  ExperimentConfidenceScorer.swift
//  Orbion
//
//  Ported from src/lib/scoring/experiment-confidence.ts
//
//  Spec rules (§5.10):
//    tooEarly      if days since implementedAt < 7
//    likelyHelped  if ≥3 of target keywords improved by ≥5 positions
//    likelyHurt    if ≥3 dropped by ≥5 positions
//    noSignal      otherwise
//

import Foundation

struct ExperimentSignal: Sendable {
    let trackedKeywordId: UUID
    let rankBefore: Int?
    let rankAfter: Int?
}

struct ConfidenceComputation: Sendable {
    let label: ConfidenceLabel
    let improved: Int
    let declined: Int
    let flat: Int
    let notFound: Int
    let reason: String
}

enum ExperimentConfidenceScorer {
    static let minDays = 7
    static let movementThreshold = 5
    static let signalThreshold = 3

    static func compute(signals: [ExperimentSignal], daysSinceChange: Int) -> ConfidenceComputation {
        if daysSinceChange < minDays {
            return ConfidenceComputation(
                label: .tooEarly,
                improved: 0,
                declined: 0,
                flat: 0,
                notFound: 0,
                reason: "Only \(daysSinceChange) days since implementation — wait at least \(minDays) days before reading the signal."
            )
        }

        var improved = 0
        var declined = 0
        var flat = 0
        var notFound = 0

        for s in signals {
            switch (s.rankBefore, s.rankAfter) {
            case (nil, nil):
                notFound += 1
            case (_, nil):
                declined += 1
            case (nil, _):
                improved += 1
            case let (before?, after?):
                let delta = after - before
                if delta <= -movementThreshold {
                    improved += 1
                } else if delta >= movementThreshold {
                    declined += 1
                } else {
                    flat += 1
                }
            }
        }

        if improved >= signalThreshold && declined == 0 {
            return ConfidenceComputation(
                label: .likelyHelped,
                improved: improved,
                declined: declined,
                flat: flat,
                notFound: notFound,
                reason: "\(improved) target keyword\(improved == 1 ? "" : "s") improved by ≥\(movementThreshold) positions, no offsetting drops."
            )
        }
        if declined >= signalThreshold {
            return ConfidenceComputation(
                label: .likelyHurt,
                improved: improved,
                declined: declined,
                flat: flat,
                notFound: notFound,
                reason: "\(declined) target keyword\(declined == 1 ? "" : "s") dropped by ≥\(movementThreshold) positions."
            )
        }
        return ConfidenceComputation(
            label: .noSignal,
            improved: improved,
            declined: declined,
            flat: flat,
            notFound: notFound,
            reason: "No clear movement on the target keywords."
        )
    }
}
