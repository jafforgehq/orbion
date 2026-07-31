import SwiftUI
import OrbionKit

/// Four-card glance summary above the keyword table. Computed from the active
/// keywords' latest rankings - pure derivation, no separate cache. Mirrors the
/// information design that Astro lands well: best/median/distribution/movement.
struct KeywordsKPIStrip: View {
    let app: TrackedApp

    var body: some View {
        let m = Self.metrics(for: app)
        VStack(alignment: .leading, spacing: 6) {
            Text("Positions are observed in Apple Search responses for each keyword and storefront; lower appears earlier in a response.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                kpiCard(
                    title: "Best observed position",
                    value: m.bestRank.map { "#\($0)" } ?? "—",
                    subtitle: m.bestRankKeyword ?? "no observations yet"
                )
                kpiCard(
                    title: "Median observed position",
                    value: m.medianRank.map { "#\($0)" } ?? "—",
                    subtitle: "\(m.rankedCount) of \(m.totalCount) found in responses"
                )
                distributionCard(m.distribution)
                movementCard(m.movement)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func kpiCard(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func distributionCard(_ d: Distribution) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Distribution")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                bucketChip("Top 5", count: d.top5, color: .green)
                bucketChip("Top 25", count: d.top25, color: .blue)
                bucketChip("Top 100", count: d.top100, color: .orange)
                bucketChip(">100", count: d.over100, color: .gray)
            }
            if d.total > 0 {
                stackedBar(d)
                    .frame(height: 4)
            } else {
                Text("No observed positions yet")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func bucketChip(_ label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Text("\(count)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func stackedBar(_ d: Distribution) -> some View {
        GeometryReader { proxy in
            HStack(spacing: 1) {
                ForEach(d.segments, id: \.0) { segment in
                    let (_, count, color) = segment
                    if count > 0 {
                        Rectangle()
                            .fill(color)
                            .frame(width: max(0, proxy.size.width * CGFloat(count) / CGFloat(d.total) - 1))
                    }
                }
            }
            .clipShape(Capsule())
        }
    }

    private func movementCard(_ m: Movement) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Movement (7d)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                movementChip(symbol: "arrow.up", count: m.up, color: .green)
                movementChip(symbol: "arrow.down", count: m.down, color: .red)
                movementChip(symbol: "minus", count: m.flat, color: .secondary)
            }
            if m.total > 0 {
                HStack(spacing: 1) {
                    Rectangle().fill(Color.green).frame(width: ratio(m.up, m.total))
                    Rectangle().fill(Color.red).frame(width: ratio(m.down, m.total))
                    Rectangle().fill(Color.gray.opacity(0.4)).frame(width: ratio(m.flat, m.total))
                }
                .frame(height: 4)
                .clipShape(Capsule())
            } else {
                Text("Need 7 days of history")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    private func movementChip(symbol: String, count: Int, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.caption2.weight(.bold))
                .foregroundStyle(color)
            Text("\(count)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
        }
    }

    private func ratio(_ part: Int, _ whole: Int) -> CGFloat {
        guard whole > 0 else { return 0 }
        return 90 * CGFloat(part) / CGFloat(whole)
    }
}

// MARK: - Metrics

extension KeywordsKPIStrip {
    struct Metrics {
        let bestRank: Int?
        let bestRankKeyword: String?
        let medianRank: Int?
        let rankedCount: Int
        let totalCount: Int
        let distribution: Distribution
        let movement: Movement
    }

    struct Distribution {
        var top5: Int = 0
        var top25: Int = 0
        var top100: Int = 0
        var over100: Int = 0

        var total: Int { top5 + top25 + top100 + over100 }
        var segments: [(String, Int, Color)] {
            [
                ("top5", top5, .green),
                ("top25", top25, .blue),
                ("top100", top100, .orange),
                ("over100", over100, .gray),
            ]
        }
    }

    struct Movement {
        var up: Int = 0
        var down: Int = 0
        var flat: Int = 0
        var total: Int { up + down + flat }
    }

    /// Pulled out of the view so the table cell view can reuse the keyword/
    /// ranking inspection without recomputing the whole metric set per render.
    static func metrics(for app: TrackedApp) -> Metrics {
        let active = app.trackedKeywords.filter { $0.status == .active }
        let totalCount = active.count

        // (keyword, latest ranking) for active keywords that have any ranking
        let latest: [(TrackedKeyword, KeywordRanking)] = active.compactMap { kw in
            guard let r = kw.rankings.sorted(by: { $0.checkedAt > $1.checkedAt }).first else { return nil }
            return (kw, r)
        }

        // Best + median look at "ranked" only - keywords that returned a position.
        let positioned: [(TrackedKeyword, Int)] = latest.compactMap { (kw, r) in
            r.position.map { (kw, $0) }
        }
        let positions = positioned.map(\.1)

        let best = positions.min()
        let bestKeyword = best.flatMap { b in positioned.first(where: { $0.1 == b })?.0.keyword }

        let median: Int?
        if positions.isEmpty {
            median = nil
        } else {
            let sorted = positions.sorted()
            median = sorted[sorted.count / 2]
        }

        // Distribution buckets - keywords without a position count as >100.
        var dist = Distribution()
        for (_, r) in latest {
            if let p = r.position {
                switch p {
                case ...5: dist.top5 += 1
                case 6...25: dist.top25 += 1
                case 26...100: dist.top100 += 1
                default: dist.over100 += 1
                }
            } else {
                dist.over100 += 1
            }
        }

        // Movement vs the last ranking ≥7 days old (same pattern the row delta uses).
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        var movement = Movement()
        for (kw, latestR) in latest {
            guard let lp = latestR.position else { continue }
            let sorted = kw.rankings.sorted { $0.checkedAt > $1.checkedAt }
            guard let earlier = sorted.first(where: { $0.checkedAt <= cutoff && $0.position != nil }),
                  let pp = earlier.position else { continue }
            let delta = lp - pp
            if delta < 0 { movement.up += 1 }
            else if delta > 0 { movement.down += 1 }
            else { movement.flat += 1 }
        }

        return Metrics(
            bestRank: best,
            bestRankKeyword: bestKeyword,
            medianRank: median,
            rankedCount: positioned.count,
            totalCount: totalCount,
            distribution: dist,
            movement: movement
        )
    }
}
