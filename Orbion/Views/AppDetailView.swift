//
//  AppDetailView.swift
//  Orbion
//

import SwiftUI
import SwiftData
import OrbionKit

enum AppDetailTab: String, CaseIterable, Identifiable {
    case overview, keywords, competitors, reviews, weeklyPlan
    var id: String { rawValue }

    var label: String {
        switch self {
        case .overview: return "Overview"
        case .keywords: return "Keywords"
        case .competitors: return "Competitors"
        case .reviews: return "Reviews"
        case .weeklyPlan: return "Weekly Plan"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "info.circle"
        case .keywords: return "key"
        case .competitors: return "person.2"
        case .reviews: return "text.bubble"
        case .weeklyPlan: return "doc.text"
        }
    }
}

struct AppDetailView: View {
    let app: TrackedApp
    @State private var tab: AppDetailTab = .overview
    @State private var showRewriter = false

    private var progress: SyncProgress { SyncCoordinator.shared.progress }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 12)

            // Sync indicator visible on every tab when a sweep is running.
            // Pre-PMF users were getting 30+ second silent waits otherwise.
            if progress.isRunning {
                syncBanner
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Picker("Section", selection: $tab) {
                ForEach(AppDetailTab.allCases) { t in
                    Label(t.label, systemImage: t.systemImage).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 24)
            .padding(.bottom, 8)

            Divider()

            tabContent
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(.smooth(duration: 0.2), value: tab)
        }
        .navigationTitle(app.name)
        .toolbar {
            Button {
                showRewriter = true
            } label: {
                Label("Rewrite with AI", systemImage: "sparkles")
                    .symbolEffect(.pulse, options: .repeating, isActive: showRewriter)
            }
            Menu {
                if let url = app.appStoreUrl {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Open in App Store", systemImage: "arrow.up.forward.app")
                    }
                    Divider()
                }
                Button(role: .destructive) {
                    NotificationCenter.default.post(name: .orbionRequestRemoveApp, object: app.id)
                } label: {
                    Label("Remove from Orbion…", systemImage: "trash")
                }
            } label: {
                Label("Actions", systemImage: "ellipsis.circle")
            }
        }
        .sheet(isPresented: $showRewriter) {
            MetadataRewriterSheet(app: app, initialField: .subtitle)
        }
        .animation(.smooth(duration: 0.2), value: progress.isRunning)
    }

    private var syncBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.clockwise")
                .symbolEffect(.rotate, options: .repeating, isActive: progress.isRunning)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(progress.currentStep?.rawValue ?? "Syncing…")
                    .font(.caption.weight(.medium))
                if progress.totalCount > 0 {
                    Text("\(progress.processedCount) of \(progress.totalCount)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if progress.totalCount > 0 {
                ProgressView(value: Double(progress.processedCount), total: Double(progress.totalCount))
                    .progressViewStyle(.linear)
                    .frame(width: 140)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.tint.opacity(0.12))
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            AppIcon(url: app.iconUrl, size: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.title2.weight(.semibold))
                if let dev = app.developerName {
                    Text(dev).foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    if let genre = app.primaryGenre {
                        Label(genre, systemImage: "tag")
                    }
                    if let v = app.version {
                        Label(v, systemImage: "number")
                    }
                    if let r = app.averageRating {
                        Label(String(format: "%.1f", NSDecimalNumber(decimal: r).doubleValue),
                              systemImage: "star.fill")
                    }
                    Text("\(Countries.flag(for: app.country)) \(app.country.uppercased())")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .overview: OverviewTab(app: app)
        case .keywords: KeywordsTab(app: app)
        case .competitors: CompetitorsTab(app: app)
        case .reviews: ReviewsTab(app: app)
        case .weeklyPlan: WeeklyPlanTab(app: app)
        }
    }
}
