# Orbion — Build Status

A snapshot of where the macOS app stands today. Read alongside `orbion_macos_v1_spec.md` for the original design source-of-truth (note: the v1 spec is broader than the current shipped scope).

**Last updated:** 2026-05-03
**Build state:** Compiles clean, app launches, ~7,100 lines of Swift across 45 files.
**Deployment target:** macOS 15.1+ (Apple Silicon assumed). Foundation Models code paths are gated with `@available(macOS 26, *)` and fall back silently to heuristic generators on Sequoia.
**Audience:** pre-PMF indie developers — solo or small teams iterating fast on a new app.

---

## What Orbion is now

A focused, on-device ASO copilot for indie devs. Tracks ranks, mines reviews, suggests metadata copy via Apple Foundation Models — all locally, no API keys, no signups beyond adding the user's first App Store URL.

**Tabs in the app detail view:** Overview · Keywords · Gaps · Competitors · Reviews · Weekly Plan
**Sidebar:** Dashboard + tracked apps
**Settings:** General · AI · Data
**External APIs:** iTunes public only (no auth, no setup)
**AI:** Foundation Models on-device (macOS 26+); heuristic fallback otherwise
**Notifications:** native macOS — rank crashes, competitor changes, 1-star reviews

---

## 1. Foundations

- `Orbion/Models/Models.swift` — SwiftData models: TrackedApp, TrackedKeyword, KeywordRanking, KeywordPopularity (single provider: Demand Index), SerpSnapshot/SerpResult, Competitor + CompetitorKeywordOverlap, AppMetadataSnapshot, Review + ReviewTheme, WeeklyASOReport, AIGenerationLog, UserSettings singleton.
- `Orbion/iTunes/` — Lookup, Search, Reviews-RSS clients, all actor-based, all global (no auth).
- `Orbion/Utilities/` — Hashing, DateMath, Country (50-market table), Keychain, ArrayChunked.
- `Orbion/Diff/MetadataDiffer.swift` — content-hash + change detection for snapshots.
- `Orbion/Scoring/` — CompetitorScorer, OpportunityScorer, KeywordResearchAnalyzer, KeywordGapAnalyzer, DemandIndexScorer.

## 2. Sync orchestration

- `Sync/SyncCoordinator.swift` — three sweeps: rank tracking → metadata snapshot → reviews → demand index.
- Auto-sync on app launch (≥2h cooldown) + after adding a new app.
- Manual `Sync Now` (⌘R) and per-keyword "Check Now" still available.
- `Sync/CompetitorDiscovery.swift` — auto-creates Competitor rows from top-50 SERP results, recomputes scores after every sweep.
- `Sync/NotificationManager.swift` — `UNUserNotificationCenter` wrapper. Posts on rank crash >20 positions, competitor metadata change, 1-star reviews.
- `Sync/UserSettingsRepository.swift` — singleton accessor.

## 3. AI layer (Foundation Models on-device)

- `AI/FoundationModelsClient.swift` — `import FoundationModels` wrapped in `#if canImport`. `@Generable` types for FMWeeklyPlan, FMReviewClustering, FMKeywordSuggestions, FMReviewReply, FMMetadataRewrite, FMReviewKeywords. Availability gated with `@available(macOS 26, *)`.
- `AI/KeywordSuggester.swift` — FM-first; falls back to heuristic. Used during app import.
- `AI/ReviewClusterer.swift` — FM clustering, keyword-bucket fallback (15 common themes).
- `AI/ReviewReplyDrafter.swift` — drafts a single reply per review, tone adapts to star rating.
- `AI/MetadataRewriter.swift` — generates 3–5 candidate strings for title / subtitle / keywords / description with character counts and covered-keyword chips.
- `AI/ReviewKeywordExtractor.swift` — pulls user-vocabulary keywords from up to 60 recent reviews.
- `AI/WeeklyPlanGenerator.swift` — heuristic plan as deterministic source of truth, FM enrichment of prose sections.

## 4. UI

- `Views/RootView.swift` — `NavigationSplitView`, sidebar with apps, dashboard / per-app drill-in. Auto-sync on launch.
- `Views/OnboardingView.swift` — welcome → country picker → add first app → done.
- `Views/AddAppView.swift` — paste URL/ID, country picker, look-up preview, duplicate detection. Triggers full sync after add.
- `Views/DashboardView.swift` — greeting, stats row, today's signal, sync card.
- `Views/SettingsView.swift` — three tabs: General, AI, Data.
- `Views/AppDetailView.swift` — segmented tab picker for the six tabs. Toolbar has "Rewrite with AI" button + Open in App Store / Remove menu.
- `Views/Tabs/OverviewTab.swift` — stats, quick actions, top 5 rank movements.
- `Views/Tabs/KeywordsTab.swift` — sortable table with Demand column (Demand Index badge), 7d delta pill, Add row, "Suggested from reviews" chip strip.
- `Views/KeywordDetailView.swift` — Demand sources card, SwiftUI Charts trend (30/90/180-day toggle), top-10 SERP, Check-Now button.
- `Views/Tabs/CompetitorsTab.swift` — sortable table, push navigation to CompetitorDetailView.
- `Views/CompetitorDetailView.swift` — stats, shared keywords table, recent metadata changes (inline diff list), ignore/restore.
- `Views/Tabs/ReviewsTab.swift` — theme chips (cluster button), reviews list with star ratings + country flags + version + per-review **Draft reply** button.
- `Views/Tabs/WeeklyPlanTab.swift` — eligibility check, structured "Recommended test" card with **Copy proposed text** button + markdown rendering of the latest plan.
- `Views/Tabs/GapAnalysisTab.swift` — gap candidates with one-click Track buttons + confidence pills. Cached via `.task(id:)`.
- `Views/MetadataRewriterSheet.swift` — sheet for the "Rewrite with AI" toolbar action: pick field + 1–5 target keywords → 3–5 FM candidates with char counts and Copy button per candidate.

## 5. Project setup

- `Orbion.entitlements` — sandbox + network.client + user-selected.read-only.
- `project.pbxproj` — `ENABLE_OUTGOING_NETWORK_CONNECTIONS = YES`.
- Bundle ID: `jafforge.Orbion`. Code signing automatic, team `R9QFVTDHY5`.

---

## What was removed (and why)

The app was originally scoped much wider; this is what came off the chopping block to keep it focused on pre-PMF indie devs:

| Removed | Why |
|---|---|
| **Reddit demand signal** | Noisy English-only signal, fragile (Reddit can clamp the public JSON), 1-req/sec throttling slowed sweeps. Demand Index covers the same gap without external API dependency. |
| **Apple Search Ads integration** | Region-locked (Bosnia + ~half the world don't have it). 5-step .p8/JWT/OAuth onboarding was real friction for users who got nothing back. |
| **App Store Connect API integration** | Same JWT setup friction. Only valuable for apps with >250 reviews; pre-PMF apps have <50. RSS handles them. |
| **Experiments tab + ASOExperiment model + scorer** | Real ASO experiments need stable rank baselines and weeks of data. Pre-PMF devs iterate faster than experiment tracking supports. The Rewriter sheet's Copy button is the actual workflow. |
| **Metadata tab + Visual Timeline** | Snapshots are still collected (gap analysis + competitor detail use them), but the dedicated tab + visual timeline added UI without proportional value. CompetitorDetailView shows recent diffs inline. |
| **Subscription / PlanLimits / PaywallSheet / SubscriptionManager** | No SKUs in App Store Connect yet. The whole gating system was scaffold for a paid version that doesn't exist. Re-add when shipping. |
| **Research view + KeywordResearchSnapshot** | Power-user feature. Pre-PMF devs track *their* app's keywords, not exploring random ones. |
| **DeepL settings tab** | Pure placeholder, never implemented. |

Net result: ~1,500 lines removed, conceptual surface area dropped substantially. One demand source (DI), no external API auth setup, three Settings tabs.

---

## Future updates — high-leverage adds

When the app earns more scope, these are still the strongest candidates:

1. **App Store Connect API integration (read-only).** When users have install volume, overlay installs / page views / conversion rate on rank trends. The killer ASO feature nobody else does well for indies. Add back only when there's user demand (pre-PMF apps don't have meaningful volume).

2. **Slack / Discord webhook alerts.** When a tracked keyword crashes >20 positions, when a competitor changes their subtitle, when a 1-star review lands. Native macOS alerts already exist; webhooks are a tiny addition.

3. **iOS companion app (read-only).** SwiftUI app that reads the same CloudKit container. Check ranks and read the latest weekly plan from anywhere.

4. **Public share + PDF export of weekly plans.** Useful for indie devs sharing with co-founders / advisors / clients.

5. **Localization gap detector.** Cross-reference: which countries do you have rank data in vs which do you have a localized listing for? Pairs with DeepL when that's wanted.

6. **Sherlocking radar.** Watch WWDC / Apple updates for first-party features that compete with the user's app.

---

## File layout

```
Orbion/
├── Orbion.xcodeproj/
├── Orbion/                           # Swift target source
│   ├── OrbionApp.swift
│   ├── Orbion.entitlements
│   ├── Assets.xcassets/
│   ├── Models/
│   │   └── Models.swift              # all SwiftData @Model classes
│   ├── iTunes/
│   │   ├── AppStoreInputParser.swift
│   │   ├── iTunesLookupClient.swift
│   │   ├── iTunesReviewsClient.swift
│   │   ├── iTunesSearchClient.swift
│   │   └── iTunesTypes.swift
│   ├── Scoring/
│   │   ├── CompetitorScorer.swift
│   │   ├── DemandIndexScorer.swift
│   │   ├── KeywordGapAnalyzer.swift
│   │   ├── KeywordResearchAnalyzer.swift
│   │   └── OpportunityScorer.swift
│   ├── Diff/
│   │   └── MetadataDiffer.swift
│   ├── AI/
│   │   ├── FoundationModelsClient.swift
│   │   ├── KeywordSuggester.swift
│   │   ├── MetadataRewriter.swift
│   │   ├── ReviewClusterer.swift
│   │   ├── ReviewKeywordExtractor.swift
│   │   ├── ReviewReplyDrafter.swift
│   │   └── WeeklyPlanGenerator.swift
│   ├── Sync/
│   │   ├── BackgroundSyncScheduler.swift
│   │   ├── CompetitorDiscovery.swift
│   │   ├── NotificationManager.swift
│   │   ├── SyncCoordinator.swift
│   │   └── UserSettingsRepository.swift
│   ├── Utilities/
│   │   ├── ArrayChunked.swift
│   │   ├── Country.swift
│   │   ├── DateMath.swift
│   │   ├── Hashing.swift
│   │   └── Keychain.swift
│   └── Views/
│       ├── AddAppView.swift
│       ├── AppDetailView.swift
│       ├── CompetitorDetailView.swift
│       ├── DashboardView.swift
│       ├── KeywordDetailView.swift
│       ├── MetadataRewriterSheet.swift
│       ├── OnboardingView.swift
│       ├── RootView.swift
│       ├── SettingsView.swift
│       └── Tabs/
│           ├── CompetitorsTab.swift
│           ├── GapAnalysisTab.swift
│           ├── KeywordsTab.swift
│           ├── OverviewTab.swift
│           ├── ReviewsTab.swift
│           └── WeeklyPlanTab.swift
├── OrbionTests/
├── OrbionUITests/
├── orbion_macos_v1_spec.md           # original design source-of-truth
└── STATUS.md                         # this file
```
