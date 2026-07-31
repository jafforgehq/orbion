import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers
import OrbionKit

struct AppleChartsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \AppleChartSnapshot.fetchedAt, order: .reverse) private var snapshots: [AppleChartSnapshot]
    @Query(sort: \TrackedApp.createdAt) private var trackedApps: [TrackedApp]
    @Query private var settingsArr: [UserSettings]

    @State private var country = "us"
    @State private var chartKind: AppleChartKind = .topFree
    @State private var comparisonCountry = ""
    @State private var showTrackedOnly = false
    @State private var loading = false
    @State private var comparisonLoading = false
    @State private var errorMessage: String?
    @State private var historySelection: AppleChartHistorySelection?
    @State private var showingExporter = false
    @State private var exportDocument = AppleChartsCSVDocument(csv: "")
    @State private var exportFilename = "orbion-apple-chart"

    private var matchingSnapshots: [AppleChartSnapshot] {
        snapshots
            .filter { $0.country == country && $0.chartKind == chartKind }
            .sorted { $0.fetchedAt > $1.fetchedAt }
    }

    private var comparisonSnapshots: [AppleChartSnapshot] {
        guard !comparisonCountry.isEmpty else { return [] }
        return snapshots
            .filter { $0.country == comparisonCountry && $0.chartKind == chartKind }
            .sorted { $0.fetchedAt > $1.fetchedAt }
    }

    private var latest: AppleChartSnapshot? { matchingSnapshots.first }
    private var previous: AppleChartSnapshot? { matchingSnapshots.dropFirst().first }
    private var comparison: AppleChartSnapshot? { comparisonSnapshots.first }
    private var trackedIDs: Set<String> { Set(trackedApps.map(\.appStoreId)) }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                toolbar
                provenanceBanner
                Divider()
                content
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
        .navigationTitle("Apple Charts")
        .task(id: country + chartKind.rawValue) {
            if let latest, latest.fetchedAt > Date().addingTimeInterval(-2 * 3600) { return }
            await refresh(country: country, isPrimary: true)
        }
        .task(id: comparisonCountry + chartKind.rawValue) {
            guard !comparisonCountry.isEmpty else { return }
            if let comparison, comparison.fetchedAt > Date().addingTimeInterval(-2 * 3600) { return }
            await refresh(country: comparisonCountry, isPrimary: false)
        }
        .task(id: settingsArr.first?.primaryCountry) {
            if let primary = settingsArr.first?.primaryCountry { country = primary }
        }
        .onChange(of: country) { _, newCountry in
            if comparisonCountry == newCountry { comparisonCountry = "" }
        }
        .sheet(item: $historySelection) { selection in
            AppleChartHistorySheet(
                appName: selection.appName,
                country: country,
                chartKind: chartKind,
                points: AppleChartAnalytics.history(
                    appStoreID: selection.appStoreID,
                    country: country,
                    kind: chartKind,
                    snapshots: snapshots
                ),
                totalObservations: matchingSnapshots.count
            )
        }
        .fileExporter(
            isPresented: $showingExporter,
            document: exportDocument,
            contentType: .commaSeparatedText,
            defaultFilename: exportFilename
        ) { result in
            if case .failure(let error) = result {
                errorMessage = "Could not export the saved chart history: \(error.localizedDescription)"
            }
        }
        .alert("Couldn't complete Apple Charts action", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var toolbar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                selectorGroup("Storefront") {
                    Picker("Storefront", selection: $country) {
                        ForEach(Countries.supported) { item in
                            Text("\(item.flag) \(item.name)").tag(item.code)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                    .accessibilityIdentifier("charts.storefront")
                }

                selectorGroup("Apple chart") {
                    Picker("Apple chart", selection: $chartKind) {
                        ForEach(AppleChartKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 250)
                    .accessibilityIdentifier("charts.kind")
                }

                Spacer(minLength: 12)
                refreshButton
            }

            HStack(spacing: 12) {
                comparisonMenu
                trackedFilterButton
                Spacer(minLength: 12)
                exportButton
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func selectorGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            content()
        }
    }

    private var comparisonMenu: some View {
        Menu {
            Button("No comparison") { comparisonCountry = "" }
            Divider()
            ForEach(Countries.supported.filter { $0.code != country }) { item in
                Button("\(item.flag) \(item.name)") { comparisonCountry = item.code }
            }
        } label: {
            Label(
                comparisonCountry.isEmpty ? "Compare storefront" : "Compare \(Countries.flag(for: comparisonCountry)) \(comparisonCountry.uppercased())",
                systemImage: "arrow.left.arrow.right"
            )
        }
        .accessibilityIdentifier("charts.compare")
    }

    private var trackedFilterButton: some View {
        Button {
            showTrackedOnly.toggle()
        } label: {
            Label(showTrackedOnly ? "Showing tracked" : "Tracked apps", systemImage: showTrackedOnly ? "star.fill" : "star")
        }
        .buttonStyle(.bordered)
        .tint(showTrackedOnly ? .accentColor : nil)
        .disabled(trackedApps.isEmpty)
        .help(trackedApps.isEmpty ? "Add an app to Orbion to highlight it in Apple’s chart." : "Show only apps already tracked in Orbion.")
        .accessibilityIdentifier("charts.trackedFilter")
    }

    private var exportButton: some View {
        Button(action: prepareExport) {
            Label("Export history", systemImage: "square.and.arrow.up")
        }
        .disabled(matchingSnapshots.isEmpty)
        .help("Export every saved observation for this storefront and Apple chart.")
        .accessibilityIdentifier("charts.export")
    }

    private var refreshButton: some View {
        Button {
            Task { await refreshDisplayedCharts() }
        } label: {
            if loading || comparisonLoading {
                ProgressView().controlSize(.small)
            } else {
                Label("Refresh from Apple", systemImage: "arrow.clockwise")
            }
        }
        .disabled(loading || comparisonLoading)
        .accessibilityIdentifier("charts.refresh")
    }

    private var provenanceBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.seal")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text("Official Apple chart positions")
                    .font(.callout.weight(.semibold))
                    .accessibilityIdentifier("charts.provenance.title")
                Text("Exact Apple order · time-stamped · saved locally")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Apple Marketing Tools RSS for this storefront. Orbion preserves Apple’s order and does not create this chart.")
                    .accessibilityIdentifier("charts.provenance.detail")
            }
            Spacer()
            if let source = latest?.sourceURL {
                Link("Apple source", destination: source)
                    .font(.caption)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(.tint.opacity(0.08))
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var content: some View {
        if loading && latest == nil {
            ProgressView("Loading Apple’s chart…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let latest {
            chartContent(latest)
        } else {
            ContentUnavailableView {
                Label("No chart observation yet", systemImage: "chart.bar.xaxis")
            } description: {
                Text("Refresh to record Apple’s current \(chartKind.displayName) response for \(Countries.name(for: country)).")
            } actions: {
                Button("Refresh from Apple") { Task { await refresh(country: country, isPrimary: true) } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func chartContent(_ snapshot: AppleChartSnapshot) -> some View {
        let allEntries = snapshot.entries.sorted { $0.position < $1.position }
        let entries = showTrackedOnly ? allEntries.filter { trackedIDs.contains($0.externalAppStoreId) } : allEntries
        let priorByID = Dictionary(uniqueKeysWithValues: (previous?.entries ?? []).map {
            ($0.externalAppStoreId, $0.position)
        })
        let comparisonByID = Dictionary(uniqueKeysWithValues: (comparison?.entries ?? []).map {
            ($0.externalAppStoreId, $0.position)
        })
        let currentIDs = Set(allEntries.map(\.externalAppStoreId))
        let allExits = (previous?.entries ?? [])
            .filter { !currentIDs.contains($0.externalAppStoreId) }
            .sorted { $0.position < $1.position }
        let exits = showTrackedOnly ? allExits.filter { trackedIDs.contains($0.externalAppStoreId) } : allExits

        return VStack(spacing: 0) {
            observationSummary(snapshot: snapshot, entries: allEntries, priorByID: priorByID, exits: allExits)
            if !comparisonCountry.isEmpty {
                comparisonBanner
            }
            Divider()
            if showTrackedOnly && entries.isEmpty && exits.isEmpty {
                ContentUnavailableView(
                    "No tracked apps in this response",
                    systemImage: "star.slash",
                    description: Text("None of your tracked apps appears in Apple’s returned top \(allEntries.count) for this storefront.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { entry in
                            chartRow(
                                entry,
                                previousPosition: priorByID[entry.externalAppStoreId],
                                comparisonPosition: comparisonByID[entry.externalAppStoreId]
                            )
                            Divider().padding(.leading, 76)
                        }

                        if !exits.isEmpty {
                            exitsSection(exits)
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func observationSummary(
        snapshot: AppleChartSnapshot,
        entries: [AppleChartEntry],
        priorByID: [String: Int],
        exits: [AppleChartEntry]
    ) -> some View {
        let newCount = entries.filter { priorByID[$0.externalAppStoreId] == nil }.count
        let change = previous == nil
            ? "First observation"
            : "\(newCount) entered · \(exits.count) exited"
        return ScrollView(.horizontal) {
            HStack(spacing: 14) {
                summaryValue("\(Countries.flag(for: country)) \(country.uppercased())", icon: "storefront")
                summaryDivider
                Text(chartKind.displayName)
                    .font(.callout.weight(.semibold))
                summaryDivider
                summaryValue(
                    "Apple updated \((snapshot.feedUpdatedAt ?? snapshot.fetchedAt).formatted(date: .abbreviated, time: .shortened))",
                    icon: "apple.logo"
                )
                summaryDivider
                summaryValue(
                    "Saved \(snapshot.fetchedAt.formatted(date: .abbreviated, time: .shortened))",
                    icon: "clock"
                )
                summaryDivider
                Text(change)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(previous == nil ? .secondary : .primary)
                    .help(previous == nil
                          ? "Movement appears after Apple returns a later, changed response for this storefront and chart."
                          : "Compared with the immediately preceding saved Apple response for this storefront and chart.")
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 24)
            .padding(.vertical, 11)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var comparisonBanner: some View {
        if let comparison {
            HStack(spacing: 8) {
                Image(systemName: "arrow.left.arrow.right")
                Text("\(Countries.flag(for: comparisonCountry)) \(comparisonCountry.uppercased()) comparison · saved \(comparison.fetchedAt.formatted(date: .abbreviated, time: .shortened)) · exact Apple positions")
                    .font(.caption)
                Spacer()
                Link("Comparison source", destination: comparison.sourceURL)
                    .font(.caption)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .background(.secondary.opacity(0.06))
        } else if comparisonLoading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading comparison storefront…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
        }
    }

    private func summaryValue(_ value: String, icon: String) -> some View {
        Label(value, systemImage: icon)
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private var summaryDivider: some View {
        Divider()
            .frame(height: 22)
    }

    private func chartRow(
        _ entry: AppleChartEntry,
        previousPosition: Int?,
        comparisonPosition: Int?
    ) -> some View {
        let isTracked = trackedIDs.contains(entry.externalAppStoreId)
        return HStack(spacing: 12) {
            Text("#\(entry.position)")
                .font(.system(.body, design: .monospaced, weight: .semibold))
                .frame(width: 42, alignment: .trailing)
                .accessibilityIdentifier("charts.position.\(entry.position)")

            AppIcon(url: entry.artworkURL, size: 42)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let developer = entry.developerName {
                    Text(developer)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if isTracked {
                Label("Tracked", systemImage: "star.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.tint)
                    .accessibilityIdentifier("charts.tracked.\(entry.externalAppStoreId)")
            }

            Spacer()

            Button {
                historySelection = AppleChartHistorySelection(
                    appStoreID: entry.externalAppStoreId,
                    appName: entry.name
                )
            } label: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .buttonStyle(.borderless)
            .help("Show saved Apple position history")
            .accessibilityLabel("Position history for \(entry.name)")
            .accessibilityIdentifier("charts.history.\(entry.externalAppStoreId)")

            movementLabel(current: entry.position, previous: previousPosition)
                .frame(width: 90, alignment: .trailing)
                .help("Change since the immediately preceding saved Apple response")

            if !comparisonCountry.isEmpty {
                Text(comparisonPosition.map { "\(comparisonCountry.uppercased()) #\($0)" } ?? "\(comparisonCountry.uppercased()) —")
                    .font(.caption.monospaced())
                    .foregroundStyle(comparisonPosition == nil ? .secondary : .primary)
                    .frame(width: 82, alignment: .trailing)
                    .help(comparisonPosition == nil ? "Not present in Apple’s returned comparison chart" : "Apple position in the comparison storefront")
            }

            if let url = entry.appStoreURL {
                Link("View in App Store", destination: url)
                    .font(.caption)
                    .frame(width: 110, alignment: .trailing)
            }
        }
        .padding(.vertical, 8)
        .background(isTracked ? Color.accentColor.opacity(0.045) : .clear)
    }

    @ViewBuilder
    private func movementLabel(current: Int, previous: Int?) -> some View {
        if let previous {
            let delta = previous - current
            if delta == 0 {
                Label("No change", systemImage: "minus")
                    .foregroundStyle(.secondary)
            } else {
                Label("\(abs(delta))", systemImage: delta > 0 ? "arrow.up" : "arrow.down")
                    .foregroundStyle(delta > 0 ? .green : .red)
            }
        } else if self.previous != nil {
            Text("Entered")
                .foregroundStyle(.blue)
        } else {
            Text("—")
                .foregroundStyle(.secondary)
        }
    }

    private func exitsSection(_ exits: [AppleChartEntry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Exited Apple’s returned top \(previous?.entries.count ?? 0)")
                .font(.headline)
            Text("Present in the preceding saved Apple response and absent from this one.")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(exits) { entry in
                HStack {
                    Text("Previously #\(entry.position)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .frame(width: 100, alignment: .leading)
                    Text(entry.name)
                    if trackedIDs.contains(entry.externalAppStoreId) {
                        Label("Tracked", systemImage: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.tint)
                    }
                    Spacer()
                    Button {
                        historySelection = AppleChartHistorySelection(
                            appStoreID: entry.externalAppStoreId,
                            appName: entry.name
                        )
                    } label: {
                        Label("History", systemImage: "clock.arrow.circlepath")
                    }
                    .buttonStyle(.borderless)
                    if let url = entry.appStoreURL {
                        Link("View in App Store", destination: url)
                            .font(.caption)
                    }
                }
            }
        }
        .padding(.vertical, 18)
    }

    private func refreshDisplayedCharts() async {
        await refresh(country: country, isPrimary: true)
        if !comparisonCountry.isEmpty {
            await refresh(country: comparisonCountry, isPrimary: false)
        }
    }

    private func refresh(country countryToFetch: String, isPrimary: Bool) async {
        if isPrimary {
            guard !loading else { return }
            loading = true
        } else {
            guard !comparisonLoading else { return }
            comparisonLoading = true
        }
        defer {
            if isPrimary { loading = false } else { comparisonLoading = false }
        }

        do {
            let feed = try await AppleChartsClient.shared.fetch(country: countryToFetch, kind: chartKind)
            let settings = UserSettingsRepository.current(in: context)
            let result = try AppleChartRecorder.recordWithResult(feed, in: context, settings: settings)
            await AppleChartRecorder.notifyTrackedChangesIfNeeded(
                result,
                trackedApps: trackedApps,
                settings: settings
            )
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func prepareExport() {
        let csv = AppleChartsCSVExport.makeCSV(
            snapshots: snapshots,
            country: country,
            kind: chartKind,
            trackedAppIDs: trackedIDs
        )
        let stamp = String(ISO8601DateFormatter().string(from: .now).prefix(10))
        exportDocument = AppleChartsCSVDocument(csv: csv)
        exportFilename = "orbion-apple-chart-\(country)-\(chartKind.rawValue)-\(stamp)"
        showingExporter = true
    }
}

private struct AppleChartsCSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    var csv: String

    init(csv: String) {
        self.csv = csv
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let csv = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.csv = csv
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(csv.utf8))
    }
}

private struct AppleChartHistorySelection: Identifiable {
    let appStoreID: String
    let appName: String
    var id: String { appStoreID }
}

private struct AppleChartHistorySheet: View {
    @Environment(\.dismiss) private var dismiss

    let appName: String
    let country: String
    let chartKind: AppleChartKind
    let points: [AppleChartHistoryPoint]
    let totalObservations: Int

    private var bestPosition: Int? { points.map(\.position).min() }
    private var currentPosition: Int? { points.last?.position }
    private var chartCeiling: Int { max(50, points.map(\.position).max() ?? 50) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(appName)
                        .font(.title2.weight(.semibold))
                    Text("Saved Apple positions · \(Countries.flag(for: country)) \(country.uppercased()) · \(chartKind.displayName)")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }

            HStack(spacing: 24) {
                historyStat("Latest observed", value: currentPosition.map { "#\($0)" } ?? "—")
                historyStat("Best observed", value: bestPosition.map { "#\($0)" } ?? "—")
                historyStat("Appearances", value: "\(points.count) of \(totalObservations)")
                historyStat("First observed", value: points.first?.observedAt.formatted(date: .abbreviated, time: .omitted) ?? "—")
            }

            if points.count > 1 {
                Chart(points) { point in
                    if points.count == totalObservations {
                        LineMark(
                            x: .value("Observed", point.observedAt),
                            y: .value("Position", chartCeiling + 1 - point.position)
                        )
                        .interpolationMethod(.linear)
                    }
                    PointMark(
                        x: .value("Observed", point.observedAt),
                        y: .value("Position", chartCeiling + 1 - point.position)
                    )
                }
                .chartYScale(domain: 1...chartCeiling)
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisTick()
                        if let transformed = value.as(Int.self) {
                            AxisValueLabel("#\(chartCeiling + 1 - transformed)")
                        }
                    }
                }
                .frame(height: 240)
            } else {
                ContentUnavailableView(
                    "One appearance saved",
                    systemImage: "chart.xyaxis.line",
                    description: Text("A trend appears after this app is present in another changed Apple response.")
                )
                .frame(height: 180)
            }

            Text("The plot includes only saved responses where the app appeared. Missing appearances are reflected in the appearance count and are not estimated or connected.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(points.reversed()) { point in
                        HStack {
                            Text("#\(point.position)")
                                .font(.body.monospaced().weight(.semibold))
                                .frame(width: 48, alignment: .trailing)
                            Text("Observed \(point.observedAt.formatted(date: .abbreviated, time: .shortened))")
                            Spacer()
                            if let feedUpdatedAt = point.feedUpdatedAt {
                                Text("Apple feed \(feedUpdatedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 8)
                        Divider()
                    }
                }
            }
        }
        .padding(24)
        .frame(minWidth: 680, minHeight: 560)
    }

    private func historyStat(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
