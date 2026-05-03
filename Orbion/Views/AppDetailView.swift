//
//  AppDetailView.swift
//  Orbion
//

import SwiftUI
import SwiftData

enum AppDetailTab: String, CaseIterable, Identifiable {
    case overview, keywords, gaps, competitors, reviews, experiments, weeklyPlan, metadata
    var id: String { rawValue }

    var label: String {
        switch self {
        case .overview: return "Overview"
        case .keywords: return "Keywords"
        case .gaps: return "Gaps"
        case .competitors: return "Competitors"
        case .reviews: return "Reviews"
        case .experiments: return "Experiments"
        case .weeklyPlan: return "Weekly Plan"
        case .metadata: return "Metadata"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "info.circle"
        case .keywords: return "key"
        case .gaps: return "rectangle.dashed"
        case .competitors: return "person.2"
        case .reviews: return "text.bubble"
        case .experiments: return "flask"
        case .weeklyPlan: return "doc.text"
        case .metadata: return "list.bullet.rectangle"
        }
    }
}

struct AppDetailView: View {
    let app: TrackedApp
    @State private var tab: AppDetailTab = .overview

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 12)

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
        }
        .navigationTitle(app.name)
        .toolbar {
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
        case .gaps: GapAnalysisTab(app: app)
        case .competitors: CompetitorsTab(app: app)
        case .reviews: ReviewsTab(app: app)
        case .experiments: ExperimentsTab(app: app)
        case .weeklyPlan: WeeklyPlanTab(app: app)
        case .metadata: MetadataTab(app: app)
        }
    }
}
