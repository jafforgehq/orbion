# Orbion - macOS App v1 Specification

**Status:** Specification for build. Source-of-truth for the macOS-native rebuild of the existing Next.js ASO web app.

**Audience:** Implementer (you). Opinionated and decision-complete - every "should we…?" is already answered. Where I made a judgment call, the reasoning is inline.

**Reference:** The existing Next.js implementation in `/Users/jaff/storepilot/src/` is a working prototype. Treat it as a behavioral spec - the data model, scoring math, prompts, and UI flows are validated and translate directly. Do not maintain the web app in parallel.

**Scope difference vs the StorePilot universal spec:** Orbion is **macOS-only** in v1. iPad/iPhone targets are explicitly out of scope; CloudKit sync is retained for multi-Mac users on the same Apple ID and to keep the door open for a future iOS companion.

---

## 1. Product Summary

### Working Name
**Orbion** (App Store name; can be revised before submission).

### One-line Positioning
> A native macOS app that tells indie iOS developers what to change in their App Store listing this week - backed by daily rank tracking, AI-grounded plans, review mining, and Apple Search Ads keyword data.

### Product Category
ASO (App Store Optimization) intelligence + recommendation tool, native macOS, on-device-AI-first.

### Target User
- Indie iOS developer with 1-10 apps
- Bootstrapped, doesn't want to pay $79+/mo for AppTweak
- Already pays $99/year to Apple, used to subscriptions
- Comfortable in App Store Connect, wants something that *acts on* the data
- Spends most ASO time at a Mac, not on a phone

### Primary Competitor
**Astro** (`tryastro.app`). Their feature set is the floor we must clear. Our differentiation lives above that floor (AI plans, experiment tracker, review mining, on-device AI cost advantage).

### Differentiation Pillars

| Pillar | Why it matters |
|---|---|
| **AI-grounded weekly plan** | Astro shows data; we tell users what to change. Foundation Models on-device makes this free at scale. |
| **ASO experiment tracker with confidence scoring** | Astro has nothing here. The product feature indie devs are most desperate for. |
| **Review theme clustering** | Foundation Models on-device clusters competitor reviews into pain points and feature requests. Astro shows the reviews; we tell you what they mean. |
| **Open-source, no data harvesting** | Trust narrative for the indie community; legitimate marketing channel. |
| **Pricing under Astro** | $7.99/mo or $79/year - visibly cheaper without screaming "lite version." |

---

## 2. Strategic Goals

### What v1 Must Do
1. Import a public App Store app via URL or ID.
2. Track daily keyword rankings via launchd-scheduled background sync.
3. Discover competitors automatically from your SERPs.
4. Snapshot competitor metadata daily; surface diffs.
5. Pull keyword popularity data from Apple Search Ads.
6. Mine 500 most-recent reviews per country per app via the iTunes RSS feed.
7. Cluster reviews into themes using on-device Foundation Models.
8. Generate a weekly AI-authored ASO action plan grounded in real data.
9. Track manually-logged ASO experiments and score their effect with rank confidence.
10. Sync state across multiple Macs of the same Apple ID via CloudKit.

### What v1 Must Not Do
- App Store Connect publishing integration (read-only is enough; we tell you what to change, you submit it).
- Apple Search Ads campaign management (we read popularity only).
- Multi-user team workspaces (single Apple ID = single workspace).
- Google Play / Android.
- Stripe / non-Apple payment processing (App Store IAP only).
- Cloud-side AI by default (Foundation Models on-device first; optional Anthropic key for Pro users on Apple-Intelligence-incapable hardware).
- iPad / iPhone apps (Mac-only in v1; revisit after launch traction).
- Web app (we are explicitly killing the Next.js version after migration).

---

## 3. Architecture & Stack

### Runtime
- **macOS SwiftUI app** - single Xcode project, single deployment target (`macos`).
- **macOS 15.1+ minimum** (Apple Intelligence floor).
- **Swift 6** with strict concurrency.
- **Apple Silicon required** for Foundation Models; Intel Macs fall back to the optional Anthropic path.

### Persistence
- **SwiftData** for the local store. Models translate 1:1 from `src/db/schema.ts`.
- **CloudKit** sync (`Model(.cloud)` configuration). Optional but on by default; lets a user with multiple Macs see the same data.
- **No backend.** Zero server infrastructure.

### Background Sync (Cron Replacement)
- **LaunchAgent** plist installed on first run, runs daily at 09:00 local user time. Calls a CLI helper inside the app bundle which writes directly to the SwiftData store.
- **Manual sync now**: a button on every relevant view, force-refreshes via the same code path.
- **On open**: a "warm read" of recent ranks (single iTunes call per app) so the user always sees fresh data when they launch the app.

### External Data
- **iTunes Lookup API** (`itunes.apple.com/lookup`) - app metadata. No auth.
- **iTunes Search API** (`itunes.apple.com/search`) - SERP data, daily rank checks. No auth.
- **iTunes Customer Reviews RSS** (`itunes.apple.com/{cc}/rss/customerreviews/...`) - review fetching. No auth.
- **Apple Search Ads API** (`api.searchads.apple.com/api/v5/...`) - keyword popularity. OAuth + JWT (ES256). Per-user setup.
- **DeepL Pro API** (`api.deepl.com`) - listing localization. Per-user API key. Optional, only for users who enable it.

### AI
- **Foundation Models** (`FoundationModels` framework, on-device). Default for all AI tasks: keyword suggestions, weekly plan, review clustering.
- **Anthropic API** (Claude Sonnet 4.6 or successor). Optional, opt-in. Used only when:
  - User is on hardware without Apple Intelligence
  - User explicitly enables "Cloud AI for richer plans" toggle
  - Provided their own API key (we don't pay for it)

### Build & Distribution
- **Mac App Store** (single SKU).
- **Apple Developer Program** ($99/year, already in place).
- **App Store Small Business Program** (15% revenue cut up to $1M/year).
- No TestFlight web link - distribution exclusively via App Store.
- Bundle ID placeholder: `com.fedja.orbion` (finalize before App Store Connect registration).

---

## 4. Data Model

The SwiftData models below port directly from the existing Drizzle schema (`/Users/jaff/storepilot/src/db/schema.ts`). Field types translate `text → String`, `uuid → UUID`, `timestamp → Date`, `numeric → Decimal`, `jsonb → encoded Codable`. Add `@Model` and `@Attribute(.unique)` as appropriate.

> Naming note: `App` is reserved by SwiftUI. Use `TrackedApp` (or namespace via `enum Models { class App ... }`). Examples below use `TrackedApp`.

### 4.1 TrackedApp
```swift
@Model
final class TrackedApp {
    @Attribute(.unique) var id: UUID
    var appStoreId: String              // numeric ID, stable per region
    var bundleId: String?
    var name: String
    var developerName: String?
    var developerId: String?
    var appStoreUrl: URL?
    var iconUrl: URL?
    var primaryGenre: String?           // e.g. "News"
    var secondaryGenre: String?         // e.g. "Magazines & Newspapers"
    var price: Decimal?
    var currency: String?
    var averageRating: Decimal?
    var ratingCount: Int?
    var version: String?
    var country: String                 // 2-letter, lowercased ("us", "de")
    var rawJSON: Data?                  // preserved iTunes lookup response
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade) var trackedKeywords: [TrackedKeyword]
    @Relationship(deleteRule: .cascade) var competitors: [Competitor]
    @Relationship(deleteRule: .cascade) var metadataSnapshots: [AppMetadataSnapshot]
    @Relationship(deleteRule: .cascade) var experiments: [ASOExperiment]
    @Relationship(deleteRule: .cascade) var weeklyReports: [WeeklyASOReport]
    @Relationship(deleteRule: .cascade) var reviewThemes: [ReviewTheme]
}
```

### 4.2 TrackedKeyword
```swift
@Model
final class TrackedKeyword {
    @Attribute(.unique) var id: UUID
    var keyword: String                 // lowercased, trimmed
    var country: String
    var status: String                  // "active" | "paused" | "deleted"
    var addedManually: Bool             // false if AI-suggested
    var notes: String?
    var createdAt: Date
    var updatedAt: Date
    @Relationship var app: TrackedApp?
    @Relationship(deleteRule: .cascade) var rankings: [KeywordRanking]
    @Relationship var popularity: KeywordPopularity?
}
```

### 4.3 KeywordRanking
```swift
@Model
final class KeywordRanking {
    @Attribute(.unique) var id: UUID
    var keyword: String                 // denormalized for query speed
    var country: String
    var position: Int?                  // nil = "not found in top N"
    var isFound: Bool
    var resultLimit: Int                // typically 200
    var checkedAt: Date
    @Relationship var trackedKeyword: TrackedKeyword?
    @Relationship var app: TrackedApp?
}
```

### 4.4 KeywordPopularity (NEW - Apple Search Ads)
```swift
@Model
final class KeywordPopularity {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var popularityScore: Int            // 0-100, from Apple Search Ads
    var bidLow: Decimal?
    var bidHigh: Decimal?
    var fetchedAt: Date
    @Relationship var trackedKeyword: TrackedKeyword?
}
```

### 4.5 SerpSnapshot + SerpResult
```swift
@Model
final class SerpSnapshot {
    @Attribute(.unique) var id: UUID
    var keyword: String
    var country: String
    var platform: String                // "ios"
    var resultLimit: Int
    var resultAppIds: [String]          // ordered, denormalized
    var resultHash: String              // SHA-256 of joined IDs
    var rawJSON: Data?
    var fetchedAt: Date
    @Relationship(deleteRule: .cascade) var results: [SerpResult]
}

@Model
final class SerpResult {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var position: Int
    var name: String?
    var developerName: String?
    var iconUrl: URL?
    var averageRating: Decimal?
    var ratingCount: Int?
    @Relationship var snapshot: SerpSnapshot?
}
```

### 4.6 Competitor + CompetitorKeywordOverlap
```swift
@Model
final class Competitor {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var country: String
    var name: String?
    var developerName: String?
    var iconUrl: URL?
    var competitorScore: Decimal        // 0-1
    var status: String                  // "active" | "ignored"
    var primaryGenre: String?
    var ratingCount: Int?
    var rawJSON: Data?
    var createdAt: Date
    var updatedAt: Date
    @Relationship var app: TrackedApp?
    @Relationship(deleteRule: .cascade) var overlaps: [CompetitorKeywordOverlap]
    @Relationship(deleteRule: .cascade) var metadataSnapshots: [AppMetadataSnapshot]
    @Relationship(deleteRule: .cascade) var reviewThemes: [ReviewTheme]
}

@Model
final class CompetitorKeywordOverlap {
    @Attribute(.unique) var id: UUID
    var latestPosition: Int
    var bestPosition: Int
    var appearancesCount: Int
    var lastSeenAt: Date
    @Relationship var competitor: Competitor?
    @Relationship var trackedKeyword: TrackedKeyword?
}
```

### 4.7 AppMetadataSnapshot
```swift
@Model
final class AppMetadataSnapshot {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var platform: String
    var country: String
    var name: String?
    var subtitle: String?               // ← we explicitly capture this
    var appDescription: String?         // `description` is reserved on NSObject; rename
    var keywordsField: String?          // ← if we ever get App Store Connect read access
    var releaseNotes: String?
    var version: String?
    var iconUrl: URL?
    var screenshotUrls: [URL]
    var averageRating: Decimal?
    var ratingCount: Int?
    var price: Decimal?
    var currency: String?
    var rawJSON: Data?
    var contentHash: String             // SHA-256 of normalized fields
    var fetchedAt: Date
    @Relationship var app: TrackedApp?
    @Relationship var competitor: Competitor?
}
```

### 4.8 Review (NEW)
```swift
@Model
final class Review {
    @Attribute(.unique) var id: UUID
    var externalAppStoreId: String
    var country: String
    var sourceReviewId: String          // the iTunes RSS GUID
    var title: String?
    var body: String
    var rating: Int                     // 1-5
    var authorName: String?
    var appVersion: String?
    var submittedAt: Date
    var fetchedAt: Date
    @Relationship var app: TrackedApp?
    @Relationship var competitor: Competitor?
    @Relationship var theme: ReviewTheme?
}
```

### 4.9 ReviewTheme (NEW - output of Foundation Models clustering)
```swift
@Model
final class ReviewTheme {
    @Attribute(.unique) var id: UUID
    var label: String                   // "slow loading", "dark mode requests"
    var sentiment: String               // "complaint" | "praise" | "feature_request"
    var sampleQuotes: [String]
    var reviewCount: Int
    var lastSeenAt: Date
    @Relationship var app: TrackedApp?
    @Relationship var competitor: Competitor?
    @Relationship(deleteRule: .nullify) var reviews: [Review]
}
```

### 4.10 ASOExperiment + ASOExperimentKeyword
```swift
@Model
final class ASOExperiment {
    @Attribute(.unique) var id: UUID
    var title: String
    var hypothesis: String?
    var changeType: String              // "title" | "subtitle" | "description" | "keywords" | "icon" | "screenshots" | "promo_text" | "what_is_new"
    var beforeText: String?
    var afterText: String?
    var status: String                  // "draft" | "implemented" | "analyzed" | "rolled_back"
    var implementedAt: Date?
    var notes: String?
    var createdAt: Date
    var updatedAt: Date
    @Relationship var app: TrackedApp?
    @Relationship(deleteRule: .cascade) var experimentKeywords: [ASOExperimentKeyword]
}

@Model
final class ASOExperimentKeyword {
    @Attribute(.unique) var id: UUID
    var rankBefore: Int?
    var rankAfter: Int?
    var confidenceLabel: String?        // "likely_helped" | "no_signal" | "likely_hurt" | "too_early"
    var analysis: String?
    @Relationship var experiment: ASOExperiment?
    @Relationship var trackedKeyword: TrackedKeyword?
}
```

### 4.11 WeeklyASOReport
```swift
@Model
final class WeeklyASOReport {
    @Attribute(.unique) var id: UUID
    var weekStartDate: Date             // Monday 00:00 UTC
    var weekEndDate: Date               // Sunday 23:59 UTC
    var status: String                  // "generated" | "approved" | "dismissed"
    var reportJSON: Data                // structured WeeklyPlan, see §8
    var reportMarkdown: String
    var aiProvider: String              // "foundation_models" | "anthropic"
    var aiCostUSD: Decimal?
    var generatedAt: Date
    @Relationship var app: TrackedApp?
}
```

### 4.12 AIGenerationLog
```swift
@Model
final class AIGenerationLog {
    @Attribute(.unique) var id: UUID
    var generationType: String          // "weekly_plan" | "keyword_suggestions" | "review_clustering"
    var provider: String
    var model: String
    var input: Data                     // JSON
    var output: Data                    // JSON
    var inputTokens: Int?
    var outputTokens: Int?
    var costUSD: Decimal?
    var createdAt: Date
    @Relationship var app: TrackedApp?
}
```

### 4.13 UserSettings (singleton row)
```swift
@Model
final class UserSettings {
    @Attribute(.unique) var id: UUID    // always the same fixed UUID
    var primaryCountry: String          // default "us"
    var preferredAIProvider: String     // "foundation_models" | "anthropic"
    var anthropicAPIKey: String?        // stored in Keychain, this field is just a flag
    var searchAdsConnected: Bool
    var deepLAPIKey: String?            // Keychain
    var notificationsEnabled: Bool
    var subscriptionStatus: String      // "free" | "pro" | "lifetime"
    var subscriptionExpiresAt: Date?
    var lastSyncedAt: Date?
}
```

---

## 5. Core Features

### 5.1 Add an App
**Flow:** User pastes an App Store URL or ID → `parseAppStoreInput()` extracts the ID + country → `iTunesLookupClient.lookup(id:country:)` returns metadata → row inserted → background job dispatched (`importApp`).

**Source of truth:** `/Users/jaff/storepilot/src/lib/itunes/parse-url.ts` and `lookup.ts` - port directly to Swift.

**UX notes:**
- Single text field accepting any of: URL, `id123456789`, raw numeric `123456789`
- Country picker defaults to `us`, but if URL has `/de/`, `/fr/`, etc., extract that
- Show loading state, then redirect to the new app's overview tab
- On error (`ItunesNotFound`), show inline error with the suggestion to verify the ID

### 5.2 Daily Rank Tracking
**Flow:** For every active TrackedKeyword (across all apps), once per day:
1. One `iTunesSearchClient.search(term:country:limit:200)` call per unique `(keyword, country)` pair (fan-out - multiple apps tracking the same keyword share one call).
2. Store `SerpSnapshot` + `SerpResult` rows.
3. For each app sharing the keyword, compute `findAppRank(results, app.appStoreId)` and write a `KeywordRanking` row.
4. Update `CompetitorKeywordOverlap` for the top 50 SERP results.
5. Recompute `competitor.competitorScore` from updated overlaps.

**Source of truth:** `/Users/jaff/storepilot/src/inngest/dispatch.ts` → `runManualRankCheck` (line 147+). Port the algorithm.

**Scheduling:**
- launchd at 09:00 local
- "Sync now" button anywhere
- On-open warm read for *visible* apps only

### 5.3 Trend Charts
**Source of truth:** `/Users/jaff/storepilot/src/components/charts/rank-trend-chart.tsx`. Port to **SwiftUI Charts** (`Charts` framework). Lines per keyword, X = date, Y = inverted rank (1 = top). Show "not found" as a gap, not zero.

**Spec:** Last 30 / 90 / 180 days toggle. Smooth lines (catmull-rom). Color per keyword via stable hash. Click a point → show competitors at that rank position on that date.

### 5.4 Competitor Discovery & Scoring
**Source of truth:** `/Users/jaff/storepilot/src/lib/scoring/competitor.ts`. Port `computeCompetitorScore`:
```
score =
  sharedKeywordCount    * 0.30 +
  top10Count            * 0.30 +
  top50Count            * 0.10 +
  sameCategory          * 0.15 +
  ratingCountLogScale   * 0.15
```
(Verify weights against current implementation; this is the spirit.)

**UX:**
- Auto-discovered from SERPs; user can mark "ignore" to remove from tracking
- Sortable list: by score, by latest position, by name
- Selecting a competitor opens a detail view with: shared keywords table, rank deltas vs you, metadata diff timeline, review themes

### 5.5 Metadata Snapshots & Diffs
**Flow:** Daily for each (user app + active competitor):
1. `iTunesLookupClient.lookup` → normalize → SHA-256 hash
2. Insert new `AppMetadataSnapshot` only if hash differs from last snapshot, or last snapshot >20h old (forces refresh after 20h)
3. Compute diff between two most recent snapshots
4. Surface diffs in the Metadata tab + user notification (UNUserNotificationCenter) if a tracked competitor changes anything

**Diff fields to surface (priority order):** `name`, `subtitle`, `description` (first 500 chars + full diff in expanded view), `iconUrl`, `screenshotUrls`, `version`, `releaseNotes`, `price`.

**Source of truth:** `/Users/jaff/storepilot/src/lib/diff/metadata.ts` and `/Users/jaff/storepilot/src/inngest/functions/metadata-snapshot-daily.ts`.

### 5.6 Keyword Research Mode
**Source of truth:** `/Users/jaff/storepilot/src/app/api/research/route.ts` + `src/lib/scoring/keyword-research.ts`. Port the analyzer wholesale to Swift. Same scoring math, same verdicts.

**Mac UX:**
- Dedicated sidebar item with its own window scene
- Searchable history: every research session is saved (`KeywordResearchSnapshot` model - add this if not already in §4)
- "Save to watchlist" → puts the keyword into a "candidates" list separate from tracked-keywords-on-an-app
- "Promote to tracked" once user wants daily monitoring on it for one of their apps
- Multi-window support: open a research window per app via `WindowGroup(for: TrackedApp.ID.self)`

### 5.7 Apple Search Ads - Keyword Popularity
This is the **single most important feature for parity with Astro**. Without it, every keyword research result lacks the "is anyone searching for this?" answer.

**What it provides:**
- A 0-100 popularity score per `(keyword, country)`
- Bid range (low / high) - secondary signal of commercial intent
- Apple's own keyword recommendations for a given app

**Authentication flow (one-time per user):**
1. User signs into Apple Search Ads at `searchads.apple.com` with their Apple ID (free, no spend required)
2. User generates an API client in Account Settings → API: this gives them an Org ID, a Client ID, a Team ID, and a downloadable `.p8` private key
3. User pastes Org ID, Client ID, Team ID into our Settings → Search Ads pane and selects the `.p8` file via `NSOpenPanel`
4. We store the `.p8` content in **Keychain** (not SwiftData - never sync private keys via CloudKit). Use `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` so it never leaves this Mac.
5. We sign an ES256 JWT assertion and exchange it for an OAuth Bearer token at `https://appleid.apple.com/auth/oauth2/token`
6. Token cache: 1 hour, refresh on 401

**JWT signing in Swift (using CryptoKit):**
```swift
import CryptoKit

struct SearchAdsJWT {
    static func make(orgId: String, clientId: String, teamId: String, privateKeyPEM: String) throws -> String {
        let now = Int(Date().timeIntervalSince1970)
        let header = ["alg": "ES256", "kid": teamId, "typ": "JWT"]
        let payload: [String: Any] = [
            "iss": teamId,
            "iat": now,
            "exp": now + 86400 * 180,   // 180 days max
            "aud": "https://appleid.apple.com",
            "sub": clientId
        ]
        let h = try JSONSerialization.data(withJSONObject: header).base64URLEncoded()
        let p = try JSONSerialization.data(withJSONObject: payload).base64URLEncoded()
        let signingInput = "\(h).\(p)"
        let key = try P256.Signing.PrivateKey(pemRepresentation: privateKeyPEM)
        let sig = try key.signature(for: Data(signingInput.utf8))
        let s = sig.rawRepresentation.base64URLEncoded()
        return "\(signingInput).\(s)"
    }
}
```

**Endpoints we use:**
- `POST /api/v5/search-ads/keywords/popularity` - returns popularity scores for given keywords
- `POST /api/v5/search-ads/keywords/recommendation` - Apple's own related-keyword suggestions
- `GET /api/v5/search-ads/acls` - used during onboarding to verify credentials and list Org IDs

**Caching policy:** popularity is updated daily by Apple. We refresh per-keyword every 7 days to stay generous on rate limits. Manual refresh button on each keyword detail view.

**UI surface:**
- Popularity score column in the Keywords list (next to current rank)
- Sort by popularity in the keyword research mode results
- "Suggested keywords from Apple" panel on the app's keyword tab (powered by `recommendation` endpoint)

**Onboarding UX:** Five linear screens in a sheet with screenshots of where to click in `searchads.apple.com`. Time-to-connect target: ≤3 minutes. If user skips, a prominent CTA persists in Settings.

### 5.8 Review Mining (Public iTunes RSS)
**Source URL pattern:**
```
https://itunes.apple.com/{cc}/rss/customerreviews/page={n}/id={appStoreId}/sortby=mostrecent/json
```
- `{cc}` = 2-letter country (lowercased)
- `{n}` = 1..10 (max 10 pages)
- `{appStoreId}` = numeric app ID

**Coverage:** 50 reviews per page × 10 pages = **500 most-recent reviews per country, per app.**

**Sweep policy:**
- For user apps: all 60 supported countries, daily
- For active competitors: top 10 countries (by `userRatingCount`), daily; remaining countries weekly
- Cache reviews by `sourceReviewId` (Apple's RSS provides unique GUIDs); skip duplicates

**Storage:** `Review` rows. No need to store full RSS XML; we extract structured fields and discard.

**Foundation Models theme clustering** (the differentiator vs Astro):
- Triggered on demand when user opens an app's "Reviews" tab, and also after each daily refresh if there are >20 new reviews
- Input: review titles + bodies (truncated to 200 chars each), batched in groups of 50
- Output: array of themes, each with `label`, `sentiment`, `sampleQuotes`, and `reviewIds`
- Stored in `ReviewTheme`, linked to `Review` rows
- See §8 for the prompt + tool definition

**UX surfaces:**
- App detail → Reviews tab → top section is a horizontal list of theme chips ("12 mentions of slow loading", "8 dark-mode requests"). Clicking a chip → drill into the underlying reviews.
- Competitor detail → Reviews tab → same structure. **Killer feature: surface what competitors' users are *complaining about* that you could solve.**
- macOS user notification when a 1-star review lands on one of the user's own apps (within 6 hours of submission, given RSS lag).

### 5.9 AI Weekly Plan
**Same shape as the existing web implementation** (`/Users/jaff/storepilot/src/lib/ai/weekly-plan.ts`), but translated to Foundation Models with a redesigned prompt to fit the smaller context window.

**Trigger:** Manually from the Weekly Plan tab. Auto-trigger every Monday at 09:00 local if `notificationsEnabled` is true.

**Eligibility:** Same as web - ≥3 active keywords, ≥2 days of rank data, ≥3 active competitors. Show a friendly "Need more data" state otherwise.

**Foundation Models prompt strategy:** the existing prompt aggregates ~5-10k tokens of input. Foundation Models' context window is ~4k tokens. We must compress:
- Pre-summarize rank changes per keyword as a single line: `"keyword=X country=us position=12 (Δ -4 over 7d, Δ -8 over 30d)"`
- Drop full rawJSON from competitor entries; keep only `name`, `score`, `sharedKeywords` (count, not list), `recentMetadataChange` (one line if any)
- Drop full review bodies; pass clustered theme labels + counts: `"theme=slow_loading sentiment=complaint count=12 sample='app crashes on launch'"`
- Drop experiment full descriptions; pass status + before/after rank delta only

**Tool-use schema** (same as existing `WeeklyPlan` Zod schema in `src/lib/ai/weekly-plan.ts`):
```swift
@Generable
struct WeeklyPlan {
    @Guide(description: "2-3 sentence executive summary, plain language")
    let executiveSummary: String
    @Guide(description: "What's working - bullet list of recent wins")
    let wins: [String]
    @Guide(description: "What declined - bullet list of recent rank/metadata losses")
    let losses: [String]
    @Guide(description: "Notable competitor moves")
    let competitorObservations: [String]
    let keywordOpportunities: [KeywordOpportunity]
    let recommendedMetadataTest: MetadataTest?
    let keywordsToAvoid: [KeywordAvoid]
    @Guide(description: "Three concrete next actions, ordered by impact")
    let nextActions: [String]
    @Guide(description: "Full markdown report, 200-400 words")
    let markdownReport: String
}

@Generable
struct KeywordOpportunity {
    let keyword: String
    let country: String
    let currentRank: Int?
    let reason: String
    let recommendedAction: String
    let confidence: Confidence  // .high | .medium | .low
}

@Generable
struct MetadataTest {
    let changeType: String
    let before: String?
    let after: String
    let reason: String
    let targetKeywords: [String]
    let confidence: Confidence
}
```

**Foundation Models call** (Swift):
```swift
let session = LanguageModelSession()
let response = try await session.respond(
    to: weeklyPlanPrompt(input),
    generating: WeeklyPlan.self
)
```

**Anthropic fallback** (if user has provided a key + opted in):
- Use the existing prompt unchanged from `/Users/jaff/storepilot/src/lib/ai/weekly-plan.ts`
- Tool-use call to Claude Sonnet 4.6 (or successor)
- Track cost in `AIGenerationLog.costUSD`

### 5.10 ASO Experiments
**Source of truth:** `/Users/jaff/storepilot/src/lib/scoring/experiment-confidence.ts`, `src/inngest/functions/experiment-analyze.ts`, and `src/components/experiments/*`. Port wholesale.

**Confidence label calculation:**
- `tooEarly` if days since `implementedAt` < 7
- `likelyHelped` if ≥3 of target keywords improved by ≥5 positions, no offsetting drops
- `likelyHurt` if ≥3 dropped by ≥5 positions
- `noSignal` otherwise

**UI:**
- "New experiment" form: pick changeType, paste before/after text, select target tracked keywords
- After implementation: click "Mark implemented" → records `implementedAt`
- "Analyze now" runs the confidence calc and updates labels per keyword
- Timeline view: vertical list of all experiments, color-coded by label

### 5.11 DeepL Localization Helper
**Goal:** Translate the user's English title, subtitle, description, keyword field, promo text, and "what's new" into N target languages via DeepL - preserving keyword density.

**Setup:** User pastes their DeepL Pro API key in Settings (we don't host their key). Free DeepL API works too (500k chars/month limit).

**Flow:**
1. User opens Localization tab on an app
2. Selects target locales (multi-pick: DE, FR, JP, ES, BR, IT, KR, etc.)
3. App calls DeepL `/v2/translate` per field per locale
4. Result is shown as a side-by-side table: English on left, each locale to the right
5. Each cell is editable - user fine-tunes
6. "Copy localization for {locale}" button copies the full localized listing as a single text block formatted for App Store Connect

**Feature gate:** Pro tier only.

### 5.12 Plan Limits & Subscription Gating

| Feature | Free | Pro ($7.99/mo or $79/yr) |
|---|---|---|
| Apps tracked | 1 | unlimited |
| Keywords tracked | 5 | unlimited |
| Daily rank checks | ✅ | ✅ |
| Trend charts | last 30 days | unlimited history |
| Competitor discovery | up to 5 | unlimited |
| Metadata snapshots & diffs | ❌ | ✅ |
| Reviews (own apps) | ✅ | ✅ |
| Reviews (competitors) | ❌ | ✅ |
| Review theme clustering | ✅ (own apps only) | ✅ (own + competitors) |
| AI weekly plan | ❌ | ✅ |
| ASO experiments | up to 1 active | unlimited |
| Apple Search Ads popularity | ✅ (tracked keywords only) | ✅ (incl. research mode) |
| DeepL localization | ❌ | ✅ |
| Cloud AI fallback (Anthropic key) | ❌ | ✅ |
| Multi-Mac CloudKit sync | ✅ | ✅ |

**Implementation:** `SubscriptionStatus` enum drives all gating. StoreKit 2 receipt validation done locally; CloudKit syncs the `subscriptionStatus` field across devices.

**Important:** Free tier must be genuinely useful. If a free user can't see their rank trend on at least 5 keywords for 30 days, they won't convert. We're not trying to extract value at the floor; we're trying to win mindshare.

---

## 6. Auth & Onboarding

### 6.1 No User Auth
This is a single-user app per Apple ID. No login. CloudKit handles identity. The first time the app launches:
1. Check CloudKit availability (`CKContainer.default().accountStatus`)
2. If unavailable → show a non-blocking banner "Enable iCloud for sync across your Macs"
3. App works offline-only without iCloud, but user only ever sees their own data

### 6.2 First-Run Onboarding
1. **Welcome screen** - one paragraph, "Track your App Store rankings, mine reviews, and get a weekly plan that actually says something."
2. **Country picker** - sets `UserSettings.primaryCountry`
3. **Add your first app** - paste URL or ID; this creates the first `TrackedApp` row and seeds 5 AI-suggested keywords (paused)
4. **Review the keywords** - user activates the ones they want, can add more
5. **Optional: connect Apple Search Ads** - link to Settings, dismissable
6. **Done** - land on the dashboard

Onboarding total time target: **2 minutes**.

### 6.3 Settings Tabs
Implement using SwiftUI `Settings { TabView { ... } }` so it lives in the standard `Cmd-,` window:
- **General** - primary country, notifications toggles, theme (system / light / dark)
- **AI** - provider preference (Foundation Models default, Anthropic optional with API key field)
- **Apple Search Ads** - connection status, credentials management, `.p8` upload
- **DeepL** - API key field (Pro only)
- **Subscription** - current plan, manage in App Store
- **Data** - export all data as JSON (`NSSavePanel`), delete all data
- **Sync** - CloudKit status, last sync time, manual flush

---

## 7. Background Sync (Cron Replacement)

### 7.1 LaunchAgent

Install on first run after user grants Notification permission. The plist is written to `~/Library/LaunchAgents/com.fedja.orbion.sync.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.fedja.orbion.sync</string>
    <key>ProgramArguments</key>
    <array>
        <string>/Applications/Orbion.app/Contents/MacOS/SyncRunner</string>
        <string>--mode=daily</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key>
        <integer>9</integer>
        <key>Minute</key>
        <integer>0</integer>
    </dict>
    <key>StandardOutPath</key>
    <string>/tmp/orbion.sync.log</string>
    <key>StandardErrorPath</key>
    <string>/tmp/orbion.sync.err.log</string>
</dict>
</plist>
```

Install via `launchctl bootstrap gui/$UID`. Re-install on app update if version changed.

> **Sandboxing caveat:** Mac App Store apps run sandboxed and cannot freely write to `~/Library/LaunchAgents`. Two options:
>
> 1. **Use `SMAppService`** (macOS 13+) - register the helper as a daemon/agent through the Service Management framework. This is the App Store-compatible path.
> 2. Ship outside the App Store with a Developer ID notarized build if launchd plist install proves too restrictive.
>
> Default to option 1 unless distribution-channel decision changes.

`SyncRunner` is a separate command-line target in the same Xcode project, sharing the SwiftData container via App Group. It performs:
1. Rank tracking sweep (all active keywords)
2. Metadata snapshot sweep (user apps + active competitors)
3. Review fetch sweep
4. Apple Search Ads popularity refresh (weekly cadence per keyword)
5. CloudKit sync flush

Total runtime budget: ≤5 minutes. Skip and retry tomorrow if iTunes returns 429.

### 7.2 Manual Sync
"Sync now" button on every list view. Triggers the same `SyncCoordinator.runDailyRefresh()` path. Shows live progress (`ProgressView` with steps).

### 7.3 On-Open Warm Read
On app launch, for the currently-visible app's tracked keywords, fire one rank check per keyword *if* the last check was >12h ago. This is fast (≤5 keywords typically), keeps the dashboard feeling fresh, and doesn't replace the daily job.

---

## 8. AI - Prompts & Tool Definitions

### 8.1 Keyword Suggestions (port from `src/lib/ai/keyword-suggestions.ts`)
**Trigger:** After app import, and on demand from the Keywords tab.

**Foundation Models prompt:**
```
You suggest seed App Store keywords for a newly imported app. Use only the metadata provided. Avoid generic terms unless the app is unambiguously about that term. Prefer multi-word phrases that real users type. Mark intent for each suggestion.

APP NAME: {app.name}
SUBTITLE: {app.subtitle ?? "(none)"}
CATEGORY: {app.primaryGenre ?? "unknown"}
DESCRIPTION:
{app.description?.prefix(800) ?? "(none)"}

Return 12-20 suggestions across category, use_case, feature, branded, and competitor intents. Each must include keyword, intent, relevance (0-1), and a one-sentence reason.
```

`@Generable` output: `KeywordSuggestions { suggestions: [KeywordSuggestion] }`.

### 8.2 Weekly Plan
See §5.9. Pre-summarize all input data into compact lines before sending to Foundation Models. The full prompt template is in `/Users/jaff/storepilot/src/lib/ai/weekly-plan.ts` - adapt by tightening the input section.

### 8.3 Review Theme Clustering (NEW)
**Trigger:** On review tab open if there are >20 reviews with no current theming, or after a sync if there are >20 new reviews since the last clustering run.

**Foundation Models prompt:**
```
You are an analyst clustering App Store reviews into themes. Given a batch of reviews, identify the recurring themes mentioned across multiple reviews. A theme is a specific, actionable observation - not a vague summary.

Input reviews (rating, title, body):
{for each review: "★{rating} | {title} | {body[:200]}"}

Return 3-7 themes. Each theme must have:
- label: 2-4 words, lowercase, descriptive (e.g. "slow loading", "missing dark mode")
- sentiment: "complaint" | "praise" | "feature_request"
- reviewCount: how many of the input reviews mention this theme
- sampleQuotes: 1-3 verbatim short quotes from the reviews

Skip themes mentioned in fewer than 3 reviews unless they are critical (e.g., crash, data loss).
```

`@Generable` output:
```swift
@Generable
struct ReviewClusteringResult {
    let themes: [ReviewThemeOutput]
}

@Generable
struct ReviewThemeOutput {
    let label: String
    let sentiment: Sentiment   // enum: complaint, praise, feature_request
    let reviewCount: Int
    let sampleQuotes: [String]
    let reviewIndices: [Int]   // which input reviews map to this theme
}
```

**Batching strategy:** Foundation Models can comfortably handle 30-50 reviews per call. Batch in groups of 30. Merge themes across batches by case-insensitive label match, summing `reviewCount` and unioning `sampleQuotes`.

**Cost:** $0. Foundation Models is free per call on-device.

---

## 9. UI - Views & Navigation

### 9.1 Navigation Pattern

**Mac:** Sidebar navigation (`NavigationSplitView` with three columns where the third pane is the inspector).
- Sidebar root items: Dashboard, Research, Settings
- Sidebar app rows: each tracked TrackedApp expands into Overview, Keywords, Competitors, Reviews, Experiments, Weekly Plan, Metadata, Localization
- Detail pane shows the selected view
- Optional inspector pane (`Cmd-Opt-I`) for quick keyword/competitor info
- Toolbar: "Sync now", "Add app", search field

**Window scenes:**
- Main `WindowGroup` for the primary app window
- Secondary `WindowGroup(for: TrackedApp.ID.self)` so users can open per-app windows side-by-side
- `Settings { ... }` scene for the standard preferences window

### 9.2 Dashboard
- Greeting + total apps tracked + total keywords tracked
- "Today's signal" card: biggest rank movements in the last 24h across all apps (top 3 wins, top 3 losses)
- "Competitor moves" card: any metadata changes detected today
- "New reviews" card: count of new reviews per app, with sentiment breakdown
- "Weekly plan" card: link to the latest plan, or CTA to generate
- "Sync status" footer: last sync time + manual sync button

### 9.3 App Overview
- Hero: app icon + name + subtitle + category + primary country
- Stats row: ratings, version, days since last metadata change, days since last release
- "Quick actions": Generate weekly plan, Refresh metadata, Add keyword, View reviews
- Recent rank movements: top 5 keywords by 7-day rank delta

### 9.4 Keywords tab (per app)
- Sortable `Table`:
  - Keyword
  - Country
  - Current rank
  - 7-day Δ (colored pill)
  - Popularity (Apple Search Ads, 0-100)
  - Status (active/paused)
  - Last checked
  - Actions: Check now, Pause/Resume, Delete
- "Add keyword" form at the top
- "Suggested by Apple Search Ads" panel (powered by `recommendation` endpoint), one-click "Track this"

### 9.5 Keyword Detail (drill-down)
- Trend chart (Charts framework) - last 30/90/180 days toggle
- Top 10 SERP at last check, with each app's rank trajectory shown as a sparkline
- Apple Search Ads popularity history (line chart)
- "Compare with another keyword" picker - overlays a second line on the trend

### 9.6 Competitors tab
- Sortable `Table` of competitors with: icon, name, score, top10Count, top50Count, last seen, recent metadata change indicator
- Selecting → competitor detail: shared keywords table, rank deltas, metadata diff timeline, review themes (Pro), "Mark as ignored" action

### 9.7 Reviews tab
- Theme chips at top - click to filter
- Sentiment summary (last 30 days): rating distribution histogram
- Reviews list, sortable by date / rating / theme
- Each review: rating, title, body, country flag, version, author, date
- Pro-only: "Compare to competitor" → side-by-side themes between this app and a competitor

### 9.8 Experiments tab
- "New experiment" CTA at top
- Active experiments: title, days since implemented, current confidence label
- Past experiments: confidence label, before/after summary
- Each experiment detail: target keywords with rank-before / rank-now / Δ / confidence per keyword

### 9.9 Weekly Plan tab
- Latest plan rendered from `reportMarkdown` (use `Text(.init(markdown))` or `swift-markdown-ui`)
- Sections: Executive Summary, Wins, Losses, Competitor Observations, Keyword Opportunities (sortable table), Recommended Metadata Test, Keywords to Avoid, Next Actions
- "Create experiment from this recommendation" button on the metadata test card → pre-fills experiment form
- Past plans accessible via a date picker

### 9.10 Metadata tab
- Per-snapshot rows: date, what changed (compact diff)
- Selecting a row → full diff view, side-by-side text (NSAttributedString with red strikethrough / green underline)
- Filter: Your apps / Competitors / Both

### 9.11 Research tab (the `/research` mode)
- Search input + country picker
- Recent searches list below
- Result view: verdict, stat cards, top 10 SERP table - same content as the web `/research` page
- Results saved as `KeywordResearchSnapshot` rows; user can name and pin them
- "Track in {app}" button on each keyword → adds to that app's tracked keywords

### 9.12 Settings
See §6.3.

### 9.13 Notifications

Use `UNUserNotificationCenter` for local notifications.

| Trigger | Default |
|---|---|
| 1-star review on user's app | ON |
| Competitor metadata change | ON |
| Weekly plan ready | ON (Mondays) |
| Tracked keyword crashes (Δ > 20 negative in 24h) | ON |
| Apple Search Ads token expiring soon | Banner in app, always |

User can toggle each in Settings.

### 9.14 macOS-Native Touches
- **Menu bar commands** beyond defaults: File → New App, View → Toggle Sidebar / Inspector, Sync → Sync Now (`Cmd-R`), Sync → Generate Weekly Plan (`Cmd-Shift-W`)
- **Touch Bar** (deprecated but still present on some Macs): "Sync now", "Add keyword", "Generate plan" buttons when a relevant view is focused - skip if it adds non-trivial code
- **Dock badge** - count of unread weekly plans / 1-star reviews not yet acknowledged
- **Spotlight** via Core Spotlight - index tracked apps and keywords so `Cmd-Space → "things 3 ranks"` opens the right view via `NSUserActivity`
- **Drag-and-drop** - drag an App Store URL from Safari onto the Orbion dock icon to add an app

---

## 10. Pricing & Subscription

### 10.1 Pricing Tiers

**Free**
- 1 app, 5 keywords
- 30-day rank history
- 5 competitors
- Reviews + theme clustering for own apps
- Apple Search Ads popularity for tracked keywords
- Multi-Mac sync

**Pro** - $7.99/month or $79/year
- Unlimited apps + keywords
- Unlimited rank history
- Unlimited competitors
- All review features (own + competitors)
- AI weekly plan
- Unlimited ASO experiments
- DeepL localization
- Metadata snapshots & diffs
- Cloud AI fallback (user's Anthropic key)

### 10.2 StoreKit 2 Integration
- Both products configured as auto-renewable subscriptions
- 14-day free trial on the monthly plan, 30-day on annual
- StoreKit 2 receipt validation done locally on launch
- `subscriptionStatus` field synced via CloudKit so all Macs reflect the same plan

### 10.3 Billing UI
- Settings → Subscription → shows current plan, renewal date, "Manage Subscription" link to Apple
- Soft paywall on Pro features: click a Pro feature → sheet explaining the feature → "Start free trial" CTA
- No hard paywall on launch - let users try the app for as long as they want before hitting limits

---

## 11. App Store Distribution

### 11.1 App Store Connect Setup

| Field | Value |
|---|---|
| Primary category | Developer Tools |
| Secondary category | Productivity |
| Age rating | 4+ |
| Available territories | All |
| Languages (initial) | English (primary), Spanish, German, French, Japanese, Brazilian Portuguese |

### 11.2 ASO for Orbion Itself

(Yes, the irony is intentional. Use the product on its own listing.)

**Title (30):** `Orbion: ASO for Indie Devs`
**Subtitle (30):** `Track Ranks, Mine Reviews, Plan`
**Promotional text (170):** Update weekly with the latest feature.
**Keywords (100):** `aso,keyword,rank,searchads,competitor,metadata,review,sentiment,localization,subtitle,popularity,research,track`
**First description paragraph:** Lead with "Track keyword rankings, mine reviews, and get a weekly plan that actually says something." Counter-position against AppTweak ("for indie devs, not enterprise").

### 11.3 Screenshots
- 5-8 Mac screenshots
- Lead screenshot: the dashboard with real (anonymized) data
- Other screenshots: keyword research mode, weekly plan, review themes, Apple Search Ads integration, experiment tracker

### 11.4 App Privacy
- Data Not Collected: we don't transmit anything to our servers (we have none)
- Data Used to Track You: none
- Data Linked to You: app-listing data the user opts into (tracked keywords, settings) - synced via CloudKit, never seen by us

### 11.5 Review Notes for Apple
Include a short note explaining:
- We use only public Apple APIs (iTunes Search, iTunes Lookup, iTunes RSS) and the Apple Search Ads API with the user's own credentials
- We do not scrape or circumvent any Apple service
- AI is on-device via Foundation Models; optional cloud AI uses user-provided keys
- We comply with Apple Search Ads API terms

---

## 12. Build Phases

### Phase 0 - Project setup (2 days)
- Configure existing Orbion Xcode project for macOS 15.1+ minimum
- Add SwiftData container with CloudKit sync (`ModelConfiguration(cloudKitDatabase: .private(...))`)
- Configure StoreKit 2 with the two product IDs
- Add `SyncRunner` CLI target sharing the SwiftData container via App Group
- App Store Connect: register the app, reserve the SKU, set up subscriptions

### Phase 1 - Core data + iTunes integration (4 days)
- Port all SwiftData models from §4
- Implement `iTunesLookupClient`, `iTunesSearchClient`, `iTunesReviewsClient`
- Port `parseAppStoreInput` and `findAppRank` to Swift (direct ports of `/Users/jaff/storepilot/src/lib/itunes/*.ts`)
- Add app flow + onboarding screens 1-4

### Phase 2 - Rank tracking (4 days)
- `SyncCoordinator.runDailyRefresh()`
- LaunchAgent (or `SMAppService`) install + `SyncRunner` integration
- Manual "Sync now" + on-open warm read
- Keyword list view + add/pause/delete

### Phase 3 - Trend charts & competitors (4 days)
- SwiftUI Charts integration for keyword detail
- SERP snapshot writing + competitor discovery (port `runManualRankCheck` from `src/inngest/dispatch.ts`)
- Competitor list + detail views

### Phase 4 - Research mode (3 days)
- Port `analyzeKeywordSerp` to Swift (direct port of `src/lib/scoring/keyword-research.ts`)
- Research view + multi-window support
- `KeywordResearchSnapshot` storage + recent searches

### Phase 5 - Reviews + theme clustering (5 days)
- iTunes RSS client
- Review storage + 60-country sweep
- Foundation Models clustering pipeline (§8.3)
- Reviews tab + theme chip UI
- 1-star user notification

### Phase 6 - Apple Search Ads integration (10 days)
- ES256 JWT signing in CryptoKit
- OAuth client + token cache (Keychain)
- Onboarding sheet (5 screens with screenshots)
- Popularity fetch + `KeywordPopularity` storage
- "Suggested by Apple Search Ads" panel
- Popularity column in keywords list

### Phase 7 - Metadata snapshots + diffs (3 days)
- `contentHash` normalization (port `src/lib/diff/metadata.ts`)
- Snapshot writing + diff calc
- Metadata tab UI (side-by-side diff)
- User notification on competitor change

### Phase 8 - AI weekly plan (5 days)
- Foundation Models prompt + `@Generable` types (§5.9)
- Pre-summarization layer that compresses input to fit context
- Weekly plan tab UI (markdown rendering, sections, "Create experiment" CTA)
- Anthropic fallback path

### Phase 9 - Experiments tracker (3 days)
- New experiment form
- Confidence calc (port `src/lib/scoring/experiment-confidence.ts`)
- Experiments tab UI

### Phase 10 - Localization (3 days)
- DeepL API client
- Settings → DeepL pane (paste key)
- Localization tab UI per app

### Phase 11 - Subscription gating (3 days)
- StoreKit 2 receipt validation
- Feature gate enforcement throughout the app
- Subscription pane in Settings + soft paywall sheets

### Phase 12 - Polish + App Store submission (5 days)
- Screenshots
- App Privacy responses
- Review notes
- Final QA pass
- Submit

**Total: ~54 days of focused work, or ~10-11 weeks at indie pace.**

---

## 13. Acceptance Criteria

The app is shippable when all of the following are true on macOS 15.1+ (Apple Silicon):

1. **Setup works in <2 minutes.** Fresh install → app added → 5 suggested keywords visible → done.
2. **A daily rank check has demonstrably run** in the launchd / `SMAppService` path (visible in `lastSyncedAt` and a fresh `KeywordRanking` row).
3. **A keyword research search returns results in <2 seconds** including the verdict and all four stat cards, with real iTunes data.
4. **Apple Search Ads onboarding completes in <3 minutes** for a user who has never set up Search Ads before.
5. **A weekly plan generates in <30 seconds on M-series Mac** using Foundation Models, returning a non-empty `WeeklyPlan` with at least 3 keyword opportunities and one recommended metadata test.
6. **Review theme clustering produces sensible themes** for an app with 100+ reviews - manually inspected by the developer for each test app.
7. **CloudKit sync round-trips** a `TrackedApp` row from Mac → Mac (same Apple ID) in <30 seconds.
8. **Subscription gates correctly enforce** Free vs Pro limits with a clear soft paywall.
9. **No data leaves the device** except to: `itunes.apple.com`, `api.searchads.apple.com`, `appleid.apple.com`, `api.deepl.com` (only if user opted in), and Anthropic (only if user provided a key + opted in).
10. **App passes App Store Review** on first or second submission.

---

## 14. Open Questions to Resolve Before Phase 0

- **Final app name + bundle ID** - `com.fedja.orbion`? Or new namespace under a registered org?
- **Domain for support / marketing** - register `orbion.app` or similar?
- **Open source the whole thing, or just the algorithms (scoring, parsers)?** Recommend MIT-licensed publication of the entire app *except* the App Store Connect API client (if/when added later) - establishes trust, kills the "they're scraping my data" objection, becomes a content channel.
- **Anthropic API support in v1 or later?** Recommend later. Foundation Models first; layer in Anthropic only if early users beg for richer plans on older Macs.
- **Distribution channel** - Mac App Store only (sandboxed, `SMAppService`-based scheduling) vs. Developer ID notarized direct download (full launchd freedom)? Recommend App Store first; revisit if `SMAppService` blocks something material.
- **Pricing experiment plan** - start at $7.99/mo or aggressively at $4.99/mo for first 100 users? Recommend $7.99 from day one. Cheap signals lite, and discounting later is easier than raising.
- **iOS companion later?** The data model and CloudKit setup leave the door open; revisit after Mac v1 ships and we have signal.

---

## 15. Migration Notes from the Web App

The Next.js prototype in `/Users/jaff/storepilot/src/` should be **archived after successful Orbion v1 launch**, not maintained in parallel. During development:

- Keep the web app running locally for reference (`npm run dev:local` from `/Users/jaff/storepilot/`)
- Use it to validate behavior parity: when Swift produces different output than TypeScript, the TypeScript is the spec until proven wrong
- The Drizzle schema (`src/db/schema.ts`) is the canonical data model - update both if anything changes during the rebuild
- The AI prompts in `src/lib/ai/*` are the canonical prompts - only modify when adapting for Foundation Models' context limit (per §5.9)

After Orbion v1 ships:
- Tag the Next.js codebase as `archive/v0-web` in git
- Stop running it
- Redirect any incoming web traffic to the App Store listing

---

## 16. Reference - Files to Port from Web

A reading list for the Swift port. Each line: source file → Swift target inside Orbion.

| Web (TypeScript) | Swift target |
|---|---|
| `src/lib/itunes/parse-url.ts` | `Orbion/iTunes/AppStoreInputParser.swift` |
| `src/lib/itunes/lookup.ts` | `Orbion/iTunes/iTunesLookupClient.swift` |
| `src/lib/itunes/search.ts` | `Orbion/iTunes/iTunesSearchClient.swift` |
| `src/lib/itunes/types.ts` | `Orbion/iTunes/iTunesTypes.swift` |
| `src/lib/scoring/opportunity.ts` | `Orbion/Scoring/OpportunityScorer.swift` |
| `src/lib/scoring/keyword-research.ts` | `Orbion/Scoring/KeywordResearchAnalyzer.swift` |
| `src/lib/scoring/competitor.ts` | `Orbion/Scoring/CompetitorScorer.swift` |
| `src/lib/scoring/experiment-confidence.ts` | `Orbion/Scoring/ExperimentConfidenceScorer.swift` |
| `src/lib/diff/metadata.ts` | `Orbion/Diff/MetadataDiffer.swift` |
| `src/lib/utils/hash.ts` | `Orbion/Utilities/Hashing.swift` |
| `src/lib/utils/date.ts` | `Orbion/Utilities/DateMath.swift` |
| `src/lib/ai/weekly-plan.ts` | `Orbion/AI/WeeklyPlanGenerator.swift` |
| `src/lib/ai/keyword-suggestions.ts` | `Orbion/AI/KeywordSuggester.swift` |
| `src/lib/ai/anthropic.ts` | `Orbion/AI/AnthropicClient.swift` (Pro fallback only) |
| `src/db/schema.ts` | `Orbion/Models/SwiftDataModels.swift` (per §4) |
| `src/inngest/dispatch.ts` (the `runImportApp`, `runManualRankCheck`, `runWeeklyReport`, `runExperimentAnalyze` functions) | `Orbion/Sync/SyncCoordinator.swift` |
| `src/inngest/functions/metadata-snapshot-daily.ts` | `Orbion/Sync/MetadataSnapshotJob.swift` |
| `src/lib/plan-limits/quotas.ts` | `Orbion/Subscription/PlanLimits.swift` |

The components in `src/components/` and pages in `src/app/` do **not** port directly - SwiftUI is a different paradigm. Use them as behavioral specs.

---

## 17. Final Notes

This document is an opinionated, decision-complete spec. Treat deviations from it as conscious choices, not accidents. Where you make a different decision, update this file in the same commit so it stays the source of truth.

Orbion can succeed if you stay narrow, ship the AI plan with quality, and price honestly. Orbion fails if you try to match every Astro feature without finding the differentiation moats described in §1. Your moats are: (a) AI plan quality, (b) experiment tracker, (c) review theme clustering, (d) on-device AI cost advantage, (e) Mac-native polish that beats Astro's UX bar.

Build phase by phase. Don't skip Phase 6 (Apple Search Ads) - it's the unavoidable parity step.

Good luck. Ship it.
