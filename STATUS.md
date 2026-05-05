# Orbion - Build Status

A snapshot of where the macOS app stands today.

**Last updated:** 2026-05-04
**Build state:** Compiles clean, app launches.
**Deployment target:** macOS 15.1+ (Apple Silicon assumed). Foundation Models code paths are gated with `@available(macOS 26, *)` and fall back silently to heuristic generators on Sequoia.
**Audience:** pre-PMF indie developers - solo or small teams iterating fast on a new app, plus pre-launch devs scouting markets before they build.

---

## Positioning

> **Find what to build. Grow what you shipped. Prove it's working.**

Three verbs map to three product areas. Every feature points at exactly one.

- **FIND** - pre-launch market scouting (Research view: verdict + cross-market + FM long-tail variants).
- **GROW** - post-launch ASO copilot (tracked apps: keywords, competitors, reviews, weekly plan, metadata rewriter).
- **PROVE** - rewrite-to-rank attribution (the wedge - closed-loop tracking from Copy → adoption → rank delta).

The PROVE loop is what no other indie ASO tool does. Astro (tryastro.app, the closest direct competitor) is a tracker; Orbion is a copilot + scout + outcome ledger.

---

## What Orbion is now

**Tabs in the app detail view:** Overview · Keywords · Competitors · Reviews · Weekly Plan (down from 6 - Gaps folded into Keywords as a chip strip)
**Sidebar:** Dashboard · Research · Apps
**Settings:** General · AI · Data
**External APIs:** iTunes public only (no auth, no setup).
**AI:** Foundation Models on-device (macOS 26+); heuristic fallback otherwise
**Notifications:** native macOS - rank crashes, competitor changes, 1-star reviews
**Outcome attribution:** built-in - every Copy from the Rewriter sheet is tracked through to rank delta verdict

---

## 1. Foundations

- `Orbion/Models/Models.swift` - SwiftData models: TrackedApp, TrackedKeyword, KeywordRanking, KeywordPopularity, SerpSnapshot/SerpResult, Competitor + CompetitorKeywordOverlap, AppMetadataSnapshot, Review + ReviewTheme, WeeklyASOReport, AIGenerationLog, UserSettings singleton, KeywordResearchSnapshot, **PendingMetadataChange (PROVE loop)**.
- `Orbion/iTunes/` - Lookup, Search, Reviews-RSS clients, all actor-based, all global (no auth).
- `Orbion/Utilities/` - Hashing, DateMath, Country (50-market table), Keychain, ArrayChunked, KeywordCSVExport.
- `Orbion/Diff/MetadataDiffer.swift` - content-hash + change detection for snapshots.
- `Orbion/Scoring/` - CompetitorScorer, OpportunityScorer, KeywordResearchAnalyzer, KeywordGapAnalyzer, DemandIndexScorer, ASOScorer, **OutcomeScorer (PROVE loop)**.

## 2. Sync orchestration

- `Sync/SyncCoordinator.swift` - sweeps in order: rank tracking → metadata snapshot → **adoption detection** → reviews → demand index → **outcome scoring**.
- Auto-sync on app launch (≥2h cooldown) + after adding a new app.
- Manual `Sync Now` (⌘R) and per-keyword "Check Now" still available.
- `Sync/CompetitorDiscovery.swift` - auto-creates Competitor rows from top-50 SERP results, recomputes scores after every sweep.
- `Sync/NotificationManager.swift` - `UNUserNotificationCenter` wrapper. Push events: rank crash, competitor change, 1-star reviews, **outcome worked**, **outcome regressed**, **pending-rewrite nudge** (subtitle/keywords waiting >7d for manual mark-as-shipped).
- `Sync/UserSettingsRepository.swift` - singleton accessor.
- `Sync/AdoptionDetector.swift` - **PROVE loop**: matches `PendingMetadataChange` rows against new live metadata; auto-detects title/description adoptions, fires a 7-day nudge for subtitle/keywords (manual mark-as-shipped path).

## 3. AI layer (Foundation Models on-device)

- `AI/FoundationModelsClient.swift` - `import FoundationModels` wrapped in `#if canImport`. `@Generable` types for FM-generated structures.
- `AI/KeywordSuggester.swift` - FM-first; falls back to heuristic.
- `AI/ReviewClusterer.swift` - FM clustering, keyword-bucket fallback.
- `AI/ReviewReplyDrafter.swift` - drafts a single reply per review.
- `AI/MetadataRewriter.swift` - generates 3–5 candidate strings for title / subtitle / keywords / description.
- `AI/ReviewKeywordExtractor.swift` - pulls user-vocabulary keywords from recent reviews.
- `AI/WeeklyPlanGenerator.swift` - heuristic plan as deterministic source of truth, FM enrichment.
- `AI/ASORationaler.swift` - FM rationale + structured "What to fix next" steps anchored to ASOScorer breakdown. The single "what to do next" prescription (FirstAppHinter and SignalNarrator were removed because they overlapped without adding structure).
- `AI/ResearchInsighter.swift` - Research view's "What I'd try instead" - positioning angle + long-tail variants.
- `AI/CompetitorIntel.swift` - per-competitor FM summary on CompetitorDetailView.
- `AI/ReviewActionPicker.swift` - picks one action per review on ReviewsTab.

## 4. UI

- `Views/RootView.swift` - `NavigationSplitView`, sidebar with apps, dashboard / research / per-app drill-in.
- `Views/OnboardingView.swift` - welcome → country picker → add first app → done.
- `Views/AddAppView.swift` - paste URL/ID, country picker, look-up preview, duplicate detection.
- `Views/DashboardView.swift` - greeting, stats row, **Track record card (PROVE loop)**, today's movements (deterministic), sync card. Empty state has dual CTA: Research (pre-launch) + Add app (post-launch).
- `Views/ResearchView.swift` - pre-launch keyword scouting: verdict (wide_open / workable / saturated / brutal), cross-market comparison, FM positioning angle + long-tail variants with one-click Track.
- `Views/SettingsView.swift` - three tabs: General, AI, Data.
- `Views/AppDetailView.swift` - segmented tab picker for the five tabs.
- `Views/Tabs/OverviewTab.swift` - ASO Score circle + structured "What to fix next" steps, stats, quick actions, recent movements.
- `Views/Tabs/KeywordsTab.swift` - sortable table with Demand column, 7d delta pill, Add row, **gap suggestions chip strip (folded in from removed Gaps tab)**, ASA suggestions chip strip, review-derived suggestions chip strip.
- `Views/KeywordDetailView.swift` - Demand sources, SwiftUI Charts trend, top-10 SERP, Check-Now button.
- `Views/Tabs/CompetitorsTab.swift` - sortable table, push navigation to CompetitorDetailView.
- `Views/CompetitorDetailView.swift` - stats, shared keywords, recent metadata changes, ignore/restore.
- `Views/Tabs/ReviewsTab.swift` - theme chips, reviews list with star ratings + country flags + **Draft reply** + ReviewActionPicker per-review action.
- `Views/Tabs/WeeklyPlanTab.swift` - eligibility check, structured "Recommended test" card with **Copy proposed text** button + markdown rendering.
- `Views/MetadataRewriterSheet.swift` - pick field + 1–5 target keywords → 3–5 FM candidates with char counts. **Tracking badge** on previously-copied candidates: shows adoption status, outcome verdict, best-keyword delta, and a **Mark as shipped** button for subtitle/keywords (which iTunes Lookup doesn't expose).

## 5. Project setup

- `Orbion.entitlements` - sandbox + network.client + user-selected.read-only.
- Synchronized file groups (Xcode 16+) - new Swift files auto-discovered, no project.pbxproj surgery needed.
- Bundle ID: `jafforge.Orbion`. Code signing automatic, team `R9QFVTDHY5`.

---

## The PROVE loop, in detail

The wedge that makes Orbion uncategorizable next to Astro and other ASO trackers:

1. **User generates candidates** in `MetadataRewriterSheet` for a given field (title/subtitle/keywords/description) with 1–5 target keywords.
2. **User clicks Copy** on a candidate → `PendingMetadataChange` row inserted with the candidate text, target keywords, and a JSON snapshot of current ranks (the baseline) for those keywords.
3. **On every sync's metadata sweep**, `AdoptionDetector` compares the latest `AppMetadataSnapshot` against unadopted pending rows ≤14 days old. For title and description fields (which iTunes Lookup returns), substring match → `adoptedAt = now`. For subtitle/keywords (which Apple doesn't expose publicly), the user clicks **Mark as shipped** in the Rewriter sheet's tracking badge.
4. **`OutcomeScorer` runs after every rank sweep**, computes per-target-keyword rank deltas at 7/14/28-day windows post-adoption, picks a verdict (worked / inconclusive / regressed) with a ±3-position threshold, persists as `outcomeJSON`.
5. **Dashboard's Track record card** rolls all adopted rewrites into a wins ledger: count of adopted, count of worked, biggest single keyword win.
6. **Rewriter sheet's tracking badge** on each candidate row surfaces prior-rewrite outcomes inline, so users see what worked before generating new candidates.

This is the single most defensible feature against Astro and similar tools. Every Copy is a future story.

---

## What was removed (and why)

| Removed | Why |
|---|---|
| **Reddit demand signal** | Noisy English-only signal, fragile, throttled. Demand Index covers the gap. |
| **App Store Connect API integration** | JWT setup friction, only valuable for >250-review apps. RSS handles indie apps. |
| **Experiments tab + ASOExperiment + scorer** | Real ASO experiments need stable rank baselines + weeks of data. The PROVE loop is the indie-flavored replacement. |
| **Metadata tab + Visual Timeline** | Snapshots are still collected; CompetitorDetailView shows recent diffs inline. |
| **Subscription / PlanLimits / PaywallSheet / SubscriptionManager** | No SKUs in App Store Connect yet. Re-add when shipping. |
| **DeepL settings tab** | Pure placeholder, never implemented. |
| **FirstAppHinter (Three things I'd try first)** | Overlapped with `ASORationaler`'s "What to fix next" steps; the latter survives because it's anchored in the deterministic ASO Score. |
| **SignalNarrator (Today's signal FM narrative on Dashboard)** | Replaced by Track record card (PROVE-loop-flavored) + deterministic Today's movements. The FM narrative was duplicating data the deterministic list already showed. |
| **GapAnalysisTab (standalone tab)** | Folded into KeywordsTab as a horizontal chip strip - same competitor-derived gap candidates, half the UI surface. |
| **Apple Search Ads integration (entire `SearchAds/` folder + onboarding sheet + Settings tab + Keychain key + UserSettings fields + popularitySweep + KeywordsTab prompt/suggestions panel + KeywordDetailView dual-provider rendering + `PopularityProvider.appleSearchAds` enum case)** | Region-locked (half the world doesn't have Search Ads). 5-step .p8/JWT/OAuth onboarding was real friction for users who got nothing back. `DemandIndexScorer` covers the same gap free + country-agnostic. Removal touches 7 active call sites - done in one go. |

Net: 6 tabs → 5 tabs, 13 AI generators → 11 (tighter prescription stack), one new attribution loop that no competitor has.

---

## Known caveats

- **iTunes Lookup doesn't return subtitle or keywords field.** Adoption auto-detection only works for title and description. Subtitle/keywords rewrites require manual "Mark as shipped" tap from the Rewriter sheet's tracking badge - and a push notification fires once, 7 days after Copy, if the change is still pending.
- **Outcome scoring has a 7-day floor** post-adoption before any verdict appears. The Rewriter badge surfaces "outcome scoring kicks in at day 7" until then.
- **Outcome notifications fire exactly once per change** (keyed by change UUID), tracked via `PendingMetadataChange.notifiedVerdictRaw` and `nudgedAt`. No spam.

---

## Future updates - high-leverage adds

When the app earns more scope, these are the strongest candidates:

1. **App Store Connect API integration (read-only).** When users have install volume, overlay installs / page views / conversion rate on rank trends. Add only when there's user demand.
2. **Slack / Discord webhook alerts.** Native macOS alerts already exist; webhooks are a tiny addition.
3. **iOS companion app (read-only).** SwiftUI app reading the same CloudKit container.
4. **Public share + PDF export.** PNG card with rank chart for sharing wins on dev Twitter - closes the distribution loop on PROVE outcomes.
5. **Localization gap detector.** Cross-reference rank-data countries vs localized listing countries.
6. **Sherlocking radar.** Watch WWDC / Apple updates for first-party features competing with the user's app.
7. **Menu bar mini-status.** Net rank delta `+3 / -1` glanceable in menu bar - turns Orbion into ambient infrastructure.
8. **App Intents / Spotlight.** "What's my rank for X today?" → answered from local SwiftData. Indie devs are power users; this hits the audience precisely.
9. **Pricing / business model.** Foundation Models is free for the user, so $29 lifetime license (vs Astro's $9/mo subscription) is the cleanest indie-on-indie pitch. Add SubscriptionManager + paywall when ready.
