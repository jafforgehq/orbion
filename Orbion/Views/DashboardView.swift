//
//  DashboardView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @Query private var settingsArr: [UserSettings]
    let apps: [TrackedApp]

    /// Reading the @Observable SyncProgress directly here makes SwiftUI
    /// re-render the sync card whenever isRunning / processedCount /
    /// currentStep changes. (Previously this was wrapped in `@State` which
    /// broke observation - the card never updated mid-sync.)
    private var progress: SyncProgress { SyncCoordinator.shared.progress }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                if apps.isEmpty {
                    emptyState
                } else {
                    statsRow
                    trendCard
                    winsLedgerCard
                    movementsCard
                    coachCard
                    syncCard
                }
            }
            .padding(24)
        }
        .navigationTitle("Dashboard")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(greeting)
                .font(.title.weight(.semibold))
            Text("\(apps.count) app\(apps.count == 1 ? "" : "s") tracked, \(allKeywordsCount) keyword\(allKeywordsCount == 1 ? "" : "s")")
                .foregroundStyle(.secondary)
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Hello"
        }
    }

    private var allKeywordsCount: Int {
        apps.reduce(0) { $0 + $1.trackedKeywords.filter { $0.status == .active }.count }
    }

    private var emptyState: some View {
        VStack(spacing: 24) {
            Image(systemName: "scope")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
            VStack(spacing: 8) {
                Text("Find what to build. Grow what you shipped. Track what changes.")
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("On-device ASO for indie devs. Three things, one Mac app.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 12) {
                featureRow(
                    icon: "magnifyingglass",
                    title: "Find - research a market in 30 seconds",
                    body: "Type any keyword to compare observed Apple Search responses across storefronts and investigate long-tail variants."
                )
                featureRow(
                    icon: "sparkles",
                    title: "Grow - rewrite metadata in your tone",
                    body: "Foundation Models drafts title / subtitle / keywords / description candidates that hit your target keywords."
                )
                featureRow(
                    icon: "checkmark.seal.fill",
                    title: "Measure - track positions after a rewrite",
                    body: "Orbion compares time-stamped Apple Search positions after you ship and shows which rewrites coincided with movement."
                )
            }
            .padding(20)
            .frame(maxWidth: 520)
            .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 12))

            VStack(spacing: 10) {
                Text("Where are you in your indie journey?")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Button {
                        NotificationCenter.default.post(name: .orbionShowResearch, object: nil)
                    } label: {
                        Label("Not sure what to build - Research", systemImage: "magnifyingglass")
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Button {
                        NotificationCenter.default.post(name: .orbionShowAddApp, object: nil)
                    } label: {
                        Label("Already shipped - Add my app", systemImage: "plus")
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity)
    }

    private func featureRow(icon: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(body).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var statsRow: some View {
        HStack(spacing: 16) {
            StatCard(title: "Apps", value: "\(apps.count)", systemImage: "app.badge")
            StatCard(title: "Keywords", value: "\(allKeywordsCount)", systemImage: "key")
            StatCard(title: "Competitors", value: "\(allCompetitorsCount)", systemImage: "person.2")
            StatCard(title: "Reviews collected", value: "\(allReviewsCount.formatted())", systemImage: "text.bubble")
        }
    }

    private var allCompetitorsCount: Int {
        apps.reduce(0) { $0 + $1.competitors.filter { $0.status == .active }.count }
    }
    private var allReviewsCount: Int {
        apps.reduce(0) { $0 + $1.reviews.count }
    }

    private var movementsCard: some View {
        let movements = topMovements()
        return VStack(alignment: .leading, spacing: 10) {
            Text("Today's movements").font(.headline)
            if movements.isEmpty {
                Text("No observed-position movement to report yet - sync once to populate trend data.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(movements, id: \.id) { row in
                    HStack {
                        Text(row.keyword)
                        Spacer()
                        Text(row.summary)
                            .foregroundStyle(row.delta < 0 ? AnyShapeStyle(.green) : AnyShapeStyle(.red))
                            .font(.system(.body, design: .monospaced))
                            .contentTransition(.numericText())
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var syncCard: some View {
        let settings = settingsArr.first
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Sync").font(.headline)
                        if progress.isRunning {
                            ProgressView().controlSize(.small)
                        }
                    }
                    if progress.isRunning, let step = progress.currentStep {
                        Text("\(step.rawValue)…")
                            .foregroundStyle(.secondary)
                    } else if let last = settings?.lastSyncedAt {
                        Text("Last complete collection \(last.formatted(.relative(presentation: .named)))")
                            .foregroundStyle(.secondary)
                    } else if let attempt = settings?.lastSyncAttemptAt {
                        Text("Last attempt \(attempt.formatted(.relative(presentation: .named))); no complete collection yet")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No complete collection yet").foregroundStyle(.secondary)
                    }
                    if let issue = progress.lastError ?? settings?.lastSyncIssueSummary {
                        Text(issue).font(.caption).foregroundStyle(.orange).lineLimit(2)
                    }
                }
                Spacer()
                Button {
                    Task { await SyncCoordinator.shared.runDailyRefresh(context: context) }
                } label: {
                    Label("Sync Now", systemImage: "arrow.clockwise")
                        .symbolEffect(.rotate, options: .repeating, isActive: progress.isRunning)
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(progress.isRunning)
            }

            if progress.isRunning {
                progressBar
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .animation(.smooth(duration: 0.2), value: progress.isRunning)
    }

    @ViewBuilder
    private var progressBar: some View {
        let total = progress.totalCount
        let done = progress.processedCount
        VStack(alignment: .leading, spacing: 4) {
            if total > 0 {
                ProgressView(value: Double(done), total: Double(total))
                    .progressViewStyle(.linear)
                HStack {
                    Text("\(done) of \(total)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(Double(done) / Double(total) * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                Text("Preparing…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Overall trend

    private var overallTrend: OverallTrend {
        let keywordReadings: [OverallTrendAnalyzer.Readings] = apps.flatMap { app in
            app.trackedKeywords
                .filter { $0.status == .active }
                .map { kw in kw.rankings.map { (checkedAt: $0.checkedAt, position: $0.position) } }
        }
        return OverallTrendAnalyzer.analyze(keywords: keywordReadings)
    }

    private var trendCard: some View {
        let trend = overallTrend
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Overall trend").font(.headline)
                trendBadge(trend.verdict)
                Spacer()
                if trend.measured > 0 {
                    Text("\(trend.measured) of \(trend.totalActive) keywords measured")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if trend.verdict == .insufficient {
                Text("Needs a few days of observations on at least 3 keywords. Keep automatic sync on or press ⌘R daily.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 16) {
                    trendStat(count: trend.improved, label: "improved", color: .green)
                    trendStat(count: trend.steady, label: "steady", color: .secondary)
                    trendStat(count: trend.declined, label: "declined", color: .red)
                    Spacer()
                    Text(String(format: "avg %+.1f positions", trend.avgDelta))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(trend.avgDelta < 0 ? .green : (trend.avgDelta > 0 ? .red : .secondary))
                }
                Text("Latest observed positions vs. observations from 5–10 days ago. Keywords without both readings aren't guessed at.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func trendBadge(_ verdict: OverallTrend.Verdict) -> some View {
        let (color, icon): (Color, String) = switch verdict {
        case .improving: (.green, "arrow.up.right")
        case .steady: (.blue, "arrow.right")
        case .declining: (.red, "arrow.down.right")
        case .insufficient: (.gray, "hourglass")
        }
        return Label(verdict.displayName, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color, in: Capsule())
    }

    private func trendStat(count: Int, label: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Text("\(count)")
                .font(.callout.monospacedDigit().weight(.semibold))
                .foregroundStyle(color)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Wins ledger

    private var ledgerChanges: [PendingMetadataChange] {
        apps.flatMap(\.pendingChanges)
            .filter { !$0.dismissed }
            .sorted { $0.copiedAt > $1.copiedAt }
    }

    @ViewBuilder
    private var winsLedgerCard: some View {
        let changes = ledgerChanges
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Wins ledger").font(.headline)
                Spacer()
                Text("Copy a rewrite → Orbion tracks what it did")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if changes.isEmpty {
                Text("No tracked rewrites yet. Copy a candidate from the Metadata Rewriter and Orbion will follow it from ship to a 7/14/28-day observed-position verdict.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(changes.prefix(6), id: \.id) { change in
                    ledgerRow(change)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func ledgerRow(_ change: PendingMetadataChange) -> some View {
        let outcome = change.verifiedOutcome
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(change.field.displayName)
                        .font(.callout.weight(.medium))
                    if let listing = change.app {
                        Text("\(listing.name) · \(listing.country.uppercased())")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(change.candidateText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(ledgerStatusLine(change, outcome: outcome))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            if let outcome {
                ledgerVerdictBadge(outcome)
            }
            Button {
                change.dismissed = true
                try? context.save()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove from the ledger")
        }
        .padding(10)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func ledgerStatusLine(_ change: PendingMetadataChange, outcome: OutcomeReport?) -> String {
        if let outcome {
            var line = "Verdict from the \(outcome.windows.last?.days ?? 7)-day window"
            if let window = outcome.windows.last, let measured = window.keywordsMeasured {
                line += " (\(measured) of \(window.keywordsTotal) target keywords measured)"
            }
            if outcome.verdict == .worked, let kw = outcome.bestKeyword, let delta = outcome.bestDelta {
                line += ". Best: “\(kw)” up \(abs(delta)) positions"
            }
            return line + "."
        }
        if let adoptedAt = change.adoptedAt {
            guard OutcomeScorer.hasBaseline(change) else {
                return "No verified starting observation for this storefront. No verdict available."
            }
            let firstVerdict = adoptedAt.addingTimeInterval(7 * 86_400)
            if firstVerdict <= .now {
                return "No matching observations in the completed comparison windows."
            }
            return "Live since \(adoptedAt.formatted(date: .abbreviated, time: .omitted)). First verdict after \(firstVerdict.formatted(date: .abbreviated, time: .omitted)) — keep syncing daily."
        }
        if change.fieldIsAutoDetectable {
            return "Copied \(change.copiedAt.formatted(.relative(presentation: .named))). Orbion will detect it automatically once the change is live on the App Store."
        }
        return "Copied \(change.copiedAt.formatted(.relative(presentation: .named))). When it ships, tap “Mark as shipped” in the Rewriter (Apple doesn't expose \(change.field.displayName.lowercased()) publicly)."
    }

    private func ledgerVerdictBadge(_ outcome: OutcomeReport) -> some View {
        let (label, color, icon): (String, Color, String) = switch outcome.verdict {
        case .worked: ("Worked", .green, "checkmark.seal.fill")
        case .inconclusive: ("Inconclusive", .gray, "equal.circle")
        case .regressed: ("Regressed", .red, "exclamationmark.triangle.fill")
        }
        return Label(label, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color, in: Capsule())
            .help("Observed-position movement that coincided with this rewrite. Positions move for many reasons - treat this as evidence, not proof.")
    }

    // MARK: - Coach

    @ViewBuilder
    private var coachCard: some View {
        let latest = apps.flatMap(\.weeklyReports).max { $0.generatedAt < $1.generatedAt }
        let plan = latest.flatMap { try? JSONDecoder().decode(WeeklyPlanOutput.self, from: $0.reportJSON) }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("This week's plan").font(.headline)
                if let latest, let appName = latest.app?.name {
                    Text("\(appName) · \(latest.generatedAt.formatted(.relative(presentation: .named)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    NotificationCenter.default.post(name: .orbionGeneratePlan, object: nil)
                } label: {
                    Label(plan == nil ? "Generate" : "Refresh", systemImage: "wand.and.stars")
                }
                .help("Generate a weekly plan for the selected app (⌘⇧W). Open an app's Weekly Plan tab first.")
            }
            if let plan {
                Text(plan.executiveSummary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                ForEach(Array(plan.nextActions.prefix(3).enumerated()), id: \.offset) { index, action in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(index + 1).")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.tertiary)
                        Text(action)
                            .font(.callout)
                    }
                }
            } else {
                Text("Each week Orbion turns your observations into a short, concrete plan: what moved, what to test, and which complaint to fix. Open an app's Weekly Plan tab to generate the first one.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private struct MovementRow: Identifiable {
        let id = UUID()
        let keyword: String
        let delta: Int
        let summary: String
    }

    private func topMovements() -> [MovementRow] {
        var rows: [MovementRow] = []
        for app in apps {
            for keyword in app.trackedKeywords where keyword.status == .active {
                let sorted = keyword.rankings.sorted { $0.checkedAt > $1.checkedAt }
                guard let latest = sorted.first, let prev = sorted.dropFirst().first else { continue }
                guard let lp = latest.position, let pp = prev.position else { continue }
                let delta = lp - pp
                if delta == 0 { continue }
                let summary = "\(prev.position ?? 0) → \(latest.position ?? 0) (\(delta > 0 ? "+" : "")\(delta))"
                rows.append(MovementRow(keyword: keyword.keyword, delta: delta, summary: summary))
            }
        }
        rows.sort { abs($0.delta) > abs($1.delta) }
        return Array(rows.prefix(6))
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.hierarchical)
            Text(value)
                .font(.system(.title, design: .rounded).weight(.semibold))
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
