# Orbion — Build Status

A snapshot of where the macOS app stands today. Read alongside `orbion_macos_v1_spec.md` (the design source-of-truth) and `README.md` (planned, not yet written — see below).

**Last updated:** 2026-05-03
**Build state:** Compiles clean, app launches, ~6,500 lines of Swift across 50 files.
**Deployment target:** macOS 15.1+ (project is set to 26.4 — Apple Silicon assumed).

---

## 1. What's built and working end-to-end

### Foundation
- `Orbion/Models/Models.swift` — 17 SwiftData models (TrackedApp, TrackedKeyword, KeywordRanking, KeywordPopularity with a multi-source `provider` field, SerpSnapshot/SerpResult, Competitor + CompetitorKeywordOverlap, AppMetadataSnapshot, Review + ReviewTheme, ASOExperiment + ASOExperimentKeyword, WeeklyASOReport, AIGenerationLog, UserSettings singleton, KeywordResearchSnapshot). All cascade rules wired so deleting a tracked app cleans up everything.
- `Orbion/iTunes/` — Lookup, Search, Reviews-RSS clients, all actor-based, all global (no auth).
- `Orbion/Utilities/` — `Hashing` (SHA-256 via CryptoKit), `DateMath` (UTC week math), `Country` (50-market table with flags), `Keychain` (Security framework wrapper, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), `ArrayChunked`.
- `Orbion/Diff/MetadataDiffer.swift` — content-hash + change detection for snapshots.
- `Orbion/Scoring/` — `CompetitorScorer`, `OpportunityScorer`, `KeywordResearchAnalyzer` (verdicts: wide_open / workable / saturated / brutal), `ExperimentConfidenceScorer`, `DemandIndexScorer`, `KeywordGapAnalyzer`.

### Sync orchestration
- `Sync/SyncCoordinator.swift` runs five sweeps in order on every refresh:
  1. **Rank tracking** — fans out one iTunes search per unique `(keyword, country)`, persists SerpSnapshot + SerpResult, writes KeywordRanking per app, updates competitor overlaps.
  2. **Metadata snapshot** — diff against latest, insert only if content hash changed or >20h elapsed.
  3. **Reviews** — RSS pull, dedupe by Apple's source review GUID.
  4. **Apple Search Ads popularity** — only when credentials are configured; refreshes per keyword every 7 days.
  5. **Orbion Demand Index** — derived from SERP characteristics, runs every 24h.
  6. **Reddit demand signal** — counts recommendation-intent mentions over 90 days, refreshes per keyword every 7 days, throttled to 1 req/sec.
- Manual `Sync Now` (⌘R), `Check Now` per-keyword button, on-open warm read.
- `Sync/CompetitorDiscovery.swift` — auto-creates Competitor rows from top-50 SERP results, recomputes scores after every sweep.
- `Sync/UserSettingsRepository.swift` — singleton accessor, ensures the settings row exists.
- `Sync/NotificationManager.swift` — `UNUserNotificationCenter` wrapper, asks for permission on first launch.
- `Sync/BackgroundSyncScheduler.swift` — `SMAppService` registration scaffold (helper target not yet shipped).

### AI layer
- `AI/WeeklyPlanGenerator.swift` — heuristic plan as the deterministic source of truth (executive summary, wins, losses, competitor observations, opportunity keywords, recommended metadata test, keywords to avoid, next actions, full markdown). Tries Foundation Models to rewrite the prose sections; falls back silently on failure.
- `AI/ReviewClusterer.swift` — Foundation Models clustering (batches of 30), keyword-bucket fallback covering 15 common themes (crashes, slow loading, dark mode requests, iCloud sync, missing widgets, etc.).
- `AI/KeywordSuggester.swift` — heuristic seed keywords from name + category + description bigrams.
- `AI/FoundationModelsClient.swift` — `import FoundationModels` wrapped in `#if canImport`. `@Generable` types for FMWeeklyPlan, FMReviewClustering, FMKeywordSuggestions. Availability check via `SystemLanguageModel.default.availability`.

### Apple Search Ads (Phase 6, complete but verifiable only in supported regions)
- `SearchAds/SearchAdsJWT.swift` — ES256 signing in CryptoKit.
- `SearchAds/SearchAdsOAuthClient.swift` — actor with token cache + 401 refresh.
- `SearchAds/SearchAdsClient.swift` — v5 API: `acls`, `popularity`, `recommendation`. Adds `X-AP-Context: orgId=…` header.
- `SearchAds/SearchAdsCredentials.swift` — bridges UserSettings + Keychain.
- `Views/SearchAdsOnboardingSheet.swift` — 5-step guided flow with .p8 file picker, auto-extracts Key ID from filename, live verifies against Apple before saving.
- Settings → Search Ads tab: status, connect / reconnect / disconnect.

### Reddit demand signal
- `Reddit/RedditClient.swift` — public JSON, polite User-Agent, 429 handling.
- `Reddit/RedditDemandSignalAggregator.swift` — query pattern `("best X app" OR "recommend X app" OR "looking for X app")`, 90-day window, count → 0..100 score.

### Subscription gating
- `Subscription/PlanLimits.swift` — Free vs Pro quotas (apps, keywords, competitors, history days, weekly plan, metadata diffs, etc.).
- `Subscription/SubscriptionManager.swift` — reads `Transaction.currentEntitlements` (no-op until App Store Connect SKUs exist) + dev-mode override toggle in Settings.
- `Subscription/PaywallSheet.swift` — soft paywall sheet (purchase button disabled until SKUs are live).

### UI
- `Views/RootView.swift` — `NavigationSplitView`, sidebar with apps, dashboard / research / per-app drill-in, right-click context menu on apps with "Open in App Store" + "Remove from Orbion…", confirmation dialog summarizes cascade.
- `Views/OnboardingView.swift` — welcome → country picker → add first app → done.
- `Views/AddAppView.swift` — paste URL/ID, country picker, look-up preview, plan-limit gate, duplicate detection.
- `Views/DashboardView.swift` — greeting, stats row (apps / keywords / competitors / reviews), today's signal (top movements), sync card.
- `Views/SettingsView.swift` — six tabs: General, AI, Search Ads, DeepL, Subscription, Data.
- `Views/AppDetailView.swift` — segmented tab picker for Overview / Keywords / Gaps / Competitors / Reviews / Experiments / Weekly Plan / Metadata. Toolbar ⋯ menu with Open in App Store + Remove.
- `Views/Tabs/OverviewTab.swift` — stats, quick actions, top 5 rank movements.
- `Views/Tabs/KeywordsTab.swift` — sortable table with Demand column (multi-source: ASA / DI / RD badges), 7d delta pill, push navigation to keyword detail, Add row, Search Ads connection banner, Apple-suggested keywords chip strip.
- `Views/KeywordDetailView.swift` — SwiftUI Charts trend (30/90/180-day toggle), top-10 SERP from latest snapshot, Check-Now button.
- `Views/Tabs/CompetitorsTab.swift` — sortable table, push navigation to detail.
- `Views/CompetitorDetailView.swift` — stats, shared keywords table, metadata diff timeline, toolbar shortcut to Visual Timeline + ignore/restore action.
- `Views/Tabs/ReviewsTab.swift` — theme chips (cluster button), reviews list with star ratings + country flags + version.
- `Views/Tabs/ExperimentsTab.swift` — list, "New experiment" sheet (target keyword multi-select), Mark Implemented / Analyze Now actions, confidence label.
- `Views/Tabs/MetadataTab.swift` — Text-diff list and Visual-timeline view (segmented picker).
- `Views/VisualTimelineView.swift` — horizontal icon timeline, screenshot strips per snapshot, side-by-side Before/After comparison sheet.
- `Views/Tabs/WeeklyPlanTab.swift` — eligibility check, markdown rendering of latest plan, generate button.
- `Views/Tabs/GapAnalysisTab.swift` — gap candidates with one-click Track buttons + confidence pills.
- `Views/ResearchView.swift` — single-market mode + compare-markets mode (10-country fan-out via `withTaskGroup`), recent searches history.

### Project setup
- `Orbion.entitlements` — sandbox + network.client + user-selected.read-only.
- `project.pbxproj` — `ENABLE_OUTGOING_NETWORK_CONNECTIONS = YES` (the build setting that overrides the entitlements file in modern Xcode).
- Bundle ID: `jafforge.Orbion`. Code signing automatic, team `R9QFVTDHY5`.

---

## 2. What works in the running app

Verified by launching the built `.app`:

- App launches clean. No crashes.
- Onboarding flow completes (welcome → country → add app → done).
- Add App: paste an App Store URL → preview card with icon + dev + rating → Add to Orbion → app appears in sidebar → seeds 6-12 paused keyword suggestions.
- Sidebar right-click on an app → Open in App Store / Remove from Orbion (with cascade summary).
- Sync Now from anywhere.
- Keyword research single-market and compare-markets both run.
- Reviews tab populates after sync.
- Theme clustering produces themes (heuristic path; FM path requires Apple Intelligence enabled).
- Weekly plan generates (heuristic; FM enrichment if available).
- Demand Index column populates after the first daily sweep.

---

## 3. What's partial or untested

| Area | State | Notes |
|---|---|---|
| **Apple Search Ads** | Code complete, region-locked | Bosnia (and ~half the world) doesn't have ASA. The Demand Index + Reddit signal cover this gap. |
| **Foundation Models** | Code complete, requires Apple Intelligence | Falls back silently to heuristic on any failure or unavailability. Not yet runtime-verified on a system with AI enabled. |
| **CloudKit sync** | Schema is CloudKit-compatible; container is local-only | Flip `ModelConfiguration` to `.private(.init(...))` once iCloud capability is provisioned in App Store Connect. |
| **StoreKit 2 purchase flow** | `SubscriptionManager.refresh` reads entitlements; UI dev-override works | Real purchases need the SKUs registered: `app.orbion.pro.monthly`, `app.orbion.pro.annual`. |
| **SMAppService background sync** | Scheduler scaffold present | Helper target (`SyncRunner` CLI bundled inside the app) not yet built. App must be open for sync to fire today. |
| **DeepL localization** | Settings tab placeholder exists | Phase 10 — client + UI not started. |
| **Reddit signal in UI** | Stored, displayed in Demand column with `RD` badge | The 1-req/sec throttle means a 50-keyword sweep takes ~50s; consider parallelizing if it bites. |
| **Push from Foundation Models macOS 15** | Conditional compile with `#if canImport(FoundationModels)` | Compiles even if the framework is missing; runtime behavior verified only on macOS where the SDK is present. |
| **App Store Connect API** | Not started | Future enhancement (spec §14). |

---

## 4. Known issues / things to watch

- **SourceKit lag**: the live diagnostics in Xcode often show "Cannot find type X in scope" right after adding files because the live index hasn't refreshed. A real build clears them. If you see them, check `xcodebuild` output before debugging.
- **`ENABLE_OUTGOING_NETWORK_CONNECTIONS` build setting** is the source of truth, not the .entitlements file. If you ever see "hostname could not be found" errors in the running app, that build setting was reset to NO somehow.
- **Apple Search Ads JWT** uses Key ID for `kid` (not Team ID as some older docs show). Onboarding sheet auto-extracts it from `AuthKey_XXXXXXXXXX.p8` filenames.
- **Reddit JSON** can return Cloudflare challenges if Reddit decides to clamp down. Currently uses an explicit polite User-Agent — if it stops working, swap to authenticated OAuth.
- **`UserSettings.singletonID`** can't be referenced inside a SwiftData `#Predicate` macro (compiler bug); we query all and take `.first` instead, which is fine because there's only ever one row.

---

## 5. Future updates — 10 ideas

Ordered roughly by leverage. None of them are required for v1 ship; all of them would be unique vs Astro / AppTweak.

1. **App Store Connect API integration (read-only).** Once the user authenticates with their developer account, pull installs, proceeds, conversion-rate-from-views. Overlay on rank trends so you can finally answer "did the rank change move the needle?". The killer ASO feature nobody else does well.

2. **iOS companion app.** SwiftUI app that reads the same CloudKit container. No write actions — just check ranks and read the latest weekly plan from the toilet. The data model is already CloudKit-shaped; this is mostly UI.

3. **Slack / Discord webhook alerts.** When a tracked keyword crashes >20 positions in 24h, when a competitor changes their subtitle, when a 1-star review lands. User pastes a webhook URL in Settings; Orbion POSTs JSON. Zero infrastructure on our side.

4. **Apple Product Page Optimization (PPO) test tracker.** Apple's own A/B test feature reports results in App Store Connect; bring those into Orbion alongside our experiment tracker so they coexist.

5. **Localization gap detector.** Cross-reference: which countries do you have rank data in vs which do you have a localized listing for? Surface "you're getting traffic in DE / FR / JP but only have an English listing — translate first." Pairs with DeepL when that ships.

6. **Reviews → keyword extraction.** Foundation Models pulls keywords out of *what users actually call your app's features* in reviews. Often diverges from what you call them in marketing. Can surface as suggested tracked keywords.

7. **Public share + PDF export of weekly plans.** Weekly plan → polished PDF or a `share.orbion.app/<token>` URL backed by CloudKit public DB. Useful for indie devs sharing with co-founders / advisors / clients.

8. **Screenshot AI suggestions.** Foundation Models inspects competitor screenshots vs yours, suggests changes ("3 of your top 5 competitors lead with their dark mode screen — yours is buried at position 5"). Vision framework + on-device LLM.

9. **Sherlocking radar.** Watch WWDC release notes, App Store featured stories, and Apple's own first-party app updates for features that compete with the user's app. Notify when a sherlocking-risk lands.

10. **Multi-app comparison dashboard.** Pick 2-4 of your apps, see them side-by-side: rank totals, weekly plans next to each other, cross-keyword overlap (are you cannibalizing yourself?). Especially useful for indies running app families.

---

## 6. File layout reference

```
Orbion/
├── Orbion.xcodeproj/
├── Orbion/                         # Swift target source (synchronized group)
│   ├── OrbionApp.swift
│   ├── Orbion.entitlements
│   ├── Assets.xcassets/
│   ├── Models/
│   │   └── Models.swift            # all 17 SwiftData @Model classes
│   ├── iTunes/
│   │   ├── AppStoreInputParser.swift
│   │   ├── iTunesLookupClient.swift
│   │   ├── iTunesReviewsClient.swift
│   │   ├── iTunesSearchClient.swift
│   │   └── iTunesTypes.swift
│   ├── Scoring/
│   │   ├── CompetitorScorer.swift
│   │   ├── DemandIndexScorer.swift
│   │   ├── ExperimentConfidenceScorer.swift
│   │   ├── KeywordGapAnalyzer.swift
│   │   ├── KeywordResearchAnalyzer.swift
│   │   └── OpportunityScorer.swift
│   ├── Diff/
│   │   └── MetadataDiffer.swift
│   ├── AI/
│   │   ├── FoundationModelsClient.swift
│   │   ├── KeywordSuggester.swift
│   │   ├── ReviewClusterer.swift
│   │   └── WeeklyPlanGenerator.swift
│   ├── SearchAds/
│   │   ├── SearchAdsClient.swift
│   │   ├── SearchAdsCredentials.swift
│   │   ├── SearchAdsJWT.swift
│   │   ├── SearchAdsOAuthClient.swift
│   │   └── SearchAdsTypes.swift
│   ├── Reddit/
│   │   ├── RedditClient.swift
│   │   └── RedditDemandSignalAggregator.swift
│   ├── Subscription/
│   │   ├── PaywallSheet.swift
│   │   ├── PlanLimits.swift
│   │   └── SubscriptionManager.swift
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
│       ├── OnboardingView.swift
│       ├── ResearchView.swift
│       ├── RootView.swift
│       ├── SearchAdsOnboardingSheet.swift
│       ├── SettingsView.swift
│       ├── VisualTimelineView.swift
│       └── Tabs/
│           ├── CompetitorsTab.swift
│           ├── ExperimentsTab.swift
│           ├── GapAnalysisTab.swift
│           ├── KeywordsTab.swift
│           ├── MetadataTab.swift
│           ├── OverviewTab.swift
│           ├── ReviewsTab.swift
│           └── WeeklyPlanTab.swift
├── OrbionTests/
├── OrbionUITests/
├── orbion_macos_v1_spec.md         # design source-of-truth
└── STATUS.md                       # this file
```
