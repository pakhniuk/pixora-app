# Pixora for iOS: full workflow, technology and parameters

Date: 30.11.2026. This document combines five separate reviews: product manager, business analyst, iOS architect, ML/CV engineer, and UX/privacy/QA. Each of them first read the current prototype in this repository. Where the roles disagreed, one recommended decision is given below.

> **What to check before implementation.** All similarity thresholds, formula weights and performance figures below are **starting hypotheses**. Apple does not publish the range of feature print distances, so thresholds are calibrated on a labelled photo set (section 9). AI provider prices and the exact wording of App Store guideline 5.1.2(i) must also be checked against primary sources before release.
>
> **Update 03.12.2026.** Phase 0 is complete. Measurements on a real iPhone and the conclusions about the best shot and AI are collected in section 15.
>
> **Update 04.12.2026.** Phase 1 features are ready (section 16), and deletion sync with iCloud is verified. What remains before TestFlight: the Apple Developer Program and a Privacy Policy.

---

## 1. The product in one paragraph

Pixora finds bursts and very similar photos in the iPhone library, groups them, and picks the best shot in each group in advance. The user confirms or changes the choice (several shots can be kept), and the rest go to Recently Deleted. The similarity level is set with a slider: from "near copies" to "same scene, different angle". Optionally, with explicit consent, AI picks the best shots in ambiguous groups, and the user can bulk-delete the rest where AI is confident.

**How we differ from Apple Photos "Duplicates", Gemini Photos and swipe apps:**
- adjustable similarity level;
- an explanation of why this shot was picked;
- on-device processing by default;
- AI only with consent, with a confidence level;
- an honest paywall without scare tactics.

**Personas:** parents and pet owners (20 shots of one moment each), travellers and photo enthusiasts (many angles of one scene), people who are short on space.

**North-star metric:** the number of groups with a confirmed decision per week. The user sees "GB freed".

---

## 2. End-to-end user flow

```mermaid
flowchart TD
  A[Install] --> B[Onboarding: 3 screens]
  B --> C[Explain Photos access]
  C --> D{System Photos prompt}
  D -- Full --> E[First scan]
  D -- Limited --> L[Banner "N photos available" + Change selection] --> E
  D -- Denied --> X[Placeholder: Settings / Demo]
  E -->|app backgrounded| BG[Background scan + checkpoints] --> E
  E --> F[Overview: X groups · Y photos · ≈Z GB]
  F --> G[Group review]
  G --> T[Similarity slider] --> F
  G -->|Keep selected| K[Bin "To delete"]
  F --> H{AI on?}
  H -- No --> I[AI consent screen] -->|Consent| J[AI queue: ambiguous groups only]
  I -->|No, on device only| F
  H -- Yes --> J
  J --> M[Bulk review "Trust AI"]
  M --> K
  K --> S[Summary + sample of shots]
  S --> V[Revalidate every photo]
  V --> SYS{iOS system confirmation}
  SYS -- Cancelled --> F
  SYS -- Allowed --> R[Recently Deleted, 30 days]
  R --> U[Toast + Cleanup history]
  U --> N[Library change observer]
  N -->|new photos| E2[Incremental scan] --> F
```

**Steps:**

1. **Onboarding (3 screens).** "Keep the best." "Nothing is deleted without you." "Analysis on device, AI only with consent." There is a "Try the demo" button, which already exists in the prototype.
2. **Explanation before the system prompt.** We explain why read and write access is needed and that analysis happens on the device. Only then does the system dialog appear.
3. **Photos access:**
   - full access: go to the scan;
   - limited: show a banner and a `presentLimitedLibraryPicker` button; the app works fully with the selected photos;
   - denied: demo mode and an "Open Settings" button.
4. **First scan** of the whole library:
   - progress "3,420 / 12,800" and "Pause / Cancel" buttons;
   - groups appear gradually, before the scan finishes;
   - the app can be backgrounded, and the scan continues from a checkpoint.
5. **Overview.** "≈ 4.2 GB can be freed". Groups are sorted by how much space they free. There are filters (bursts, near copies, with an AI pick) and a limited-access banner.
6. **Group review:**
   - a large photo, a thumbnail strip, a badge and an explanation of "why this shot";
   - several photos can be kept; "keep 0" is blocked;
   - side-by-side comparison of two shots with synchronised zoom;
   - in the "⋯" menu: "Split group" and "Merge with neighbour".
7. **Similarity slider.** Groups are recalculated instantly from stored data, without reading photos again. Decisions in groups whose members did not change are kept.
8. **AI consent.** A separate screen: who receives the photos (the provider's name), what exactly is sent, why, how long it is kept and how to withdraw consent. "Allow AI" and "No, on device only" are equally prominent.
9. **AI queue.** Processes groups one at a time, with pause and resume. A failure in one group does not stop the queue. Errors 401/403/429/503 stop the queue entirely (this already works in the prototype).
10. **"Trust AI".** A grid of groups: the AI pick is highlighted, shots to delete are grey. Low-confidence groups are excluded by default.
11. **Summary:**
    - "Delete 1,940 photos (≈ 3.1 GB) from 128 groups, 214 stay";
    - always show a sample of 12 random groups "stays / is deleted";
    - a list of protected photos that will not be deleted.
12. **Revalidation.** Before deletion every photo is checked: it exists, `modificationDate` has not changed, protection rules are not broken. Photos that changed are excluded from the batch, and the user sees why.
13. **iOS system confirmation.** It cannot be bypassed, and it should not be. If the user cancels, nothing changes.
14. **After deletion.** A toast "Deleted M photos · how to restore" and an entry in "Cleanup history". The API does not allow restoring photos programmatically, so we give instructions: Photos → Albums → Recently Deleted.
15. **New photos.** `PHPersistentChangeToken` makes it possible to scan only what is new. A banner "47 new similar photos". Reviewed groups whose members did not change do not return to the queue.

---

## 3. Business rules

| # | Rule |
|---|---|
| BR-1 | **Never deleted automatically or in bulk:** Favorites, hidden photos, photos from shared albums and the Shared Library added by other people, videos, edited photos, photos marked "Keep" by hand. Photos in user albums are also protected by default (configurable). All of these can only be deleted by hand, one group at a time. |
| BR-2 | At least one photo always stays in every group. |
| BR-3 | A group has at least 2 photos. Single photos are not shown. AI does not compare groups of more than 60 photos: they are split by time or left for manual review. |
| BR-4 | Choice priority: **manual > AI > local**. After any manual action, AI only shows a hint and does not change the choice. |
| BR-5 | Bulk "Trust AI" includes a group only when all conditions from section 6.4 are met. |
| BR-6 | Pixora never empties Recently Deleted and never bypasses the system confirmation. |
| BR-7 | Default similarity level: "Very similar". Bulk deletion is off at the "Same scene" level. |
| BR-8 | Limit: 500 photos per deletion transaction. For bulk AI mode, 200 photos per batch. |
| BR-9 | AI is **off** by default. Cloud analysis is possible only after explicit consent, which is stored with the text version and time and can be withdrawn. |

---

## 4. Recommended technology stack

| Layer | Decision | Why |
|---|---|---|
| Minimum iOS | **18.0**, some features on 26+ through `#available` | The new Swift API for Vision (aesthetics, `isUtility`, face quality) arrived in iOS 18. iOS 18 supports the same devices as iOS 17. |
| UI | SwiftUI + `@Observable` | Fewer needless re-renders in large photo grids. |
| Language | Swift 6, strict concurrency | Removes the manual `NSLock` and `@unchecked Sendable` the prototype uses now. |
| Photo analysis | Vision: `GenerateImageFeaturePrintRequest`, `CalculateImageAestheticsScoresRequest`, `DetectFaceCaptureQualityRequest`, `DetectFaceLandmarksRequest`, saliency | Runs on device, free and offline. |
| Extra models | Core ML: MobileCLIP (v1.1+) | Holds "same scene" semantics better and can be the basis for personalisation. |
| Library | PhotoKit: `PHCachingImageManager`, `fetchPersistentChanges(since:)`, `PHPhotoLibraryChangeObserver`, `PHAssetChangeRequest.deleteAssets` | Incremental scanning, safe deletion with system confirmation. |
| Storage | **GRDB (SQLite, WAL)** | Bulk inserts of tens of thousands of rows, vector BLOBs, migrations, tests on an in-memory database. SwiftData is worse at this volume. |
| Background | `BGProcessingTask` (at night, on charge) + `BGContinuedProcessingTask` (iOS 26+, scan started by the user) | A long scan survives the app being backgrounded. |
| Purchases | StoreKit 2 | The transaction (JWS) proves the subscription to the backend for AI quotas. |
| Security | Keychain + App Attest | The app stores only a short-lived token. AI provider keys never reach the device. |
| AI backend | Serverless (Cloudflare Workers / Cloud Run / Lambda) based on the current `server/ai.ts` | Quotas, rate limits, model choice without an app release. |
| Project | SPM modules + Tuist or XcodeGen | Instead of the custom `scripts/generate-ios-project.py`. |
| Analytics | TelemetryDeck or our own aggregated analytics, without photo content | Privacy. |
| Tests / CI | Swift Testing, XCUITest, swift-snapshot-testing; GitHub Actions (macOS) on every PR + Xcode Cloud for TestFlight and on-device tests | |

**Apple Foundation Models** (on-device LLM) on iOS 26 is used in text mode only: the model receives the already computed quality signals and phrases a human explanation of the choice. Image input arrived later and is not proven for ranking photos. It can only be enabled behind a feature flag and after our own benchmark.

---

## 5. App architecture

```mermaid
flowchart TB
  UI["SwiftUI screens<br/>(@MainActor @Observable ViewModels)"]
  subgraph Domain
    IP[IndexingPipeline actor]
    SE[SimilarityEngine<br/>pure functions]
    QS[QualityScorer actor]
    AI[AIService<br/>OnDeviceRanker / CloudRanker]
    DS[DeletionService actor]
  end
  PLS[PhotoLibraryService actor]
  RS[(ReviewStore<br/>GRDB / SQLite)]
  BG[BackgroundTasks]
  BE[(Pixora Backend<br/>App Attest + quotas)]
  LLM[(AI provider)]

  UI --> IP & AI & DS & RS
  BG --> IP
  IP --> PLS & QS & SE & RS
  SE --> RS
  QS --> RS
  AI --> RS
  AI -.HTTPS, only with consent.-> BE --> LLM
  DS --> PLS & RS
  PLS -->|library changes| IP
```

**Modules:**
- **PixoraCore**: domain types.
- **PhotoLibraryService**: access, thumbnails, change history.
- **IndexingPipeline**: orchestration, batches, checkpoints, thermal control.
- **SimilarityEngine**: distances, clustering, slider.
- **QualityScorer**: quality signals and a score with an explanation.
- **AIService**: the `BestShotRanker` protocol.
- **ReviewStore**: the database.
- **DeletionService**: revalidation, journal, deletion.

**Data model (abridged):**

```
asset(localId PK, creationDate, modificationDate, burstId, lat, lon, w, h,
      mediaSubtypes, isFavorite, isHidden, isEdited, inUserAlbum, isSharedOther,
      isUtility, availability, indexedRevision)
featureprint(localId PK, revision, vector BLOB fp16)          -- ≈1.5 KB/photo
quality(localId PK, sharpness, exposure, noise, aesthetic, faceQuality,
        eyesOpen, cropping, score)
edge(a, b, distance)                 -- only pairs with distance ≤ the loosest threshold
cluster(id, preset, status, defaultBestId, reclaimableBytes, manuallyEdited, reviewedAt)
cluster_member(clusterId, localId)
pick(clusterId, localId, decision keep|remove, source local|ai|manual, updatedAt)
ai_result(clusterId, winnerId, ranking, keepers, confidence, nearTie, reasons,
          model, inputHash, analyzedAt, status)
deletion_journal(id, origin manual|aiBulk, localIds, modDates, state, bytesFreed, excluded)
meta(changeToken, pipelineVersion, checkpoint)
settings(preset, protectAlbums, includeHidden, wifiOnlyICloud, aiConsent{version, at}, aiMode)
```

---

## 6. The core: how it works technically

### 6.1 Scan pipeline

```mermaid
flowchart LR
  M[0. PhotoKit metadata<br/>date, burst, GPS, type] --> S[1. Sessions by time and place]
  S --> T[2. Thumbnail ≈384 px<br/>no iCloud on the 1st pass]
  T --> F[3a. Feature print<br/>+ pHash]
  T --> Q[3b. Quality signals<br/>candidates only]
  F --> E[4. Edges within a session]
  E --> C[5. Clustering<br/>average linkage + diameter]
  Q --> B[6. Best shot + confidence]
  C --> B
  B --> DB[(SQLite)]
```

1. **Metadata** (no pixels, seconds for 50k photos): `burstIdentifier`, `creationDate`, `location`, `mediaSubtypes`. Screenshots, videos and documents go to separate categories.
2. **Sessions.** A new segment starts when the time gap exceeds `T_gap` (depends on the slider) or the distance between points is more than 150–300 m. Shots of one burst always land in one group. A photo left alone in its session is not analysed further. This cuts the number of comparisons by 2–3 orders of magnitude.
3. **Thumbnail ≈ 384 px**, `.fastFormat`, `isNetworkAccessAllowed = false` on the first pass. Photos that are only in iCloud are handled in a separate pass, on Wi-Fi or with consent. The prototype currently takes 1024 px: about 7 times more pixels than needed.
4. **Features:**
   - Vision feature print (a vector, stored as fp16; the revision is stored with the vector);
   - pHash for exact copies;
   - quality signals are computed only for photos that ended up in groups.
5. **Clustering:** within each session, agglomerative clustering with average linkage and a cap on group diameter. Simple connectivity would create "chains", where A~B~C~D glues a whole evening together. The dendrogram is cached, so moving the slider simply "cuts" the same tree at another height, which takes milliseconds.
6. **Concurrency:** 4–6 tasks at once; writes to the database in batches of 200 together with a checkpoint. Parallelism drops at `thermalState` `.fair` / `.serious`, and pauses at `.critical` and in Low Power Mode.

**Targets (iPhone 12–13):**

| Metric | Target | Measured, iPhone 13 Pro, 1.12.2026 |
|---|---|---|
| 10k photos, foreground | ~2–4 min | ≈ 4 min 15 s (39.3 photos/s; 4,681 photos in 1 min 59 s), the phone did not get warm |
| 50k photos | ≤ 15–20 min (longer in the background) | ≈ 21 min at the same speed, not measured |
| First group on screen | ≤ 10 s | |
| Recalculation after moving the slider | ≤ 2 s (in practice milliseconds) | |
| Peak memory | ≤ 150–250 MB, independent of library size | |
| Disk | ≈ 1.5 KB/photo (≈ 75 MB for 50k) | ≈ 4.7 KB/photo (21 MB for 4,681): the feature print is stored in full |
| UI | 60 fps, the main thread is never blocked | |

### 6.2 Similarity slider: 4 levels

One slider `s ∈ [0,1]` with four stops controls three parameters at once: the distance threshold between vectors, the time window and the clustering strictness.

| Level | What it joins | Time window | Vision distance* | MobileCLIP cosine* | Clustering |
|---|---|---|---|---|---|
| **Near copies** | bursts, shots a second apart | ≤ 10 s or one burst | ≤ 0.03 | ≤ 0.04 | complete |
| **Very similar** (default) | the same shot, small movement | ≤ 60 s | ≤ 0.10 | ≤ 0.08 | average, diameter 1.25τ |
| **Same moment** | turned head, changed expression, slightly different angle | ≤ 3 min, ≤ 50 m | ≤ 0.20 | ≤ 0.14 | average, diameter 1.35τ |
| **Same scene** | different angle, a step aside, different zoom | ≤ 15 min, ≤ 150 m | ≤ 0.35 | ≤ 0.22 | average, diameter 1.4τ, max. 40 shots |

\* The Vision distance (`FeaturePrintObservation.distance(to:)`) is the **squared** Euclidean distance between unit-length vectors, from 0 to 2. Measured on an M4 Mac on the demo photos from the repository (30.11.2026): a 90% crop gives 0.024, a 20% shift 0.034, different landscapes 0.62–0.98. The initial thresholds from the first version of this document (0.25–0.85) would have joined completely different scenes, so they were lowered. **Calibration 01.12.2026** (102 labelled pairs from one iPhone library, 42 of them in an honest second round): "Near copies" 0.03 confirmed; "Very similar" raised from 0.08 to 0.10 (100% precision on all 102 pairs); "Same moment" 0.20 and "Same scene" 0.35 unchanged, because the first "Different" pair appears at 0.28. At distances 0.20–0.60, "Same scene" and "Different" are mixed, and capture time does not separate them, so bulk deletion stays off at that level. The penalty for different frame orientation was removed. The best-shot pick matched the human choice in 58% (target 65%). Next: calibrate each level to a target pairwise grouping precision of ≥ 0.98 / 0.95 / 0.90 / 0.85. In the simulator Vision produces degenerate vectors, so similarity can only be measured on a device or a Mac.

**Why not just dHash, as in the prototype.** A perceptual hash and colours break as soon as a person turns their head or the camera moves. So the "Same moment" and "Same scene" levels are only possible with a semantic embedding.

**Slider UX:**
- a live summary underneath: "128 groups · 1,940 photos · ≈ 3.1 GB";
- an example pair of shots from the user's library that is joined or split at this level;
- a warning at the "Same scene" level;
- haptics at every stop.

The slider exists globally (on Home) and per group (through "Split" / "Merge"). Manual splits and merges take priority over the global value.

### 6.3 Best-shot pick (on device)

**Signals** (all normalised **within the group**, because what matters is the comparison between shots, not absolute values):

| Signal | How to compute |
|---|---|
| S: sharpness | Variance of Laplacian at ≥ 512 px **in the region of interest**: a face, otherwise the salient region, otherwise the centre |
| E: exposure | Share of blown-out and too-dark pixels, mean brightness of the region of interest |
| N: noise | High-frequency noise in flat areas |
| A: aesthetics | `CalculateImageAestheticsScoresRequest.overallScore` |
| U: "utility" photo | `isUtility`: screenshot, receipt, document (penalty) |
| F: face quality | `DetectFaceCaptureQualityRequest` |
| O: open eyes | Eye aspect ratio from face landmarks |
| M: smile / expression | Landmarks (small bonus) |
| C: cropped subject | A face or the main subject touches the frame edge |

**Formula:**
```
People:    Q = 0.25·F + 0.20·O + 0.20·S + 0.10·E + 0.10·A + 0.05·M + 0.05·(1−N) + 0.05·(1−C) − U
Landscape: Q = 0.30·S + 0.20·E + 0.25·A + 0.10·(1−N) + 0.10·(1−C) + 0.05·(1−Motion) − U
```

**Hard rules:**
- a shot with closed eyes cannot be the best if the group has a shot without them;
- a shot twice as blurry as the group median cannot be the best either.

**A tie** is broken in this order: Favorite → edited by the user → higher resolution → later shot in the burst.

**Confidence** is set by the gap between the first and second shot:

| Level | Condition | Behaviour |
|---|---|---|
| High | gap ≥ 0.15 | pick automatically |
| Medium | 0.05–0.15 | pick with a "check this" hint |
| Low | < 0.05, or signals contradict each other, or faces are small | "Review by hand". Nothing is marked for deletion. A candidate for AI. |

### 6.4 AI mode

**Recommended design: a hybrid, "on device first, cloud only for hard cases".**

```mermaid
sequenceDiagram
  participant App
  participant BE as Pixora Backend
  participant LLM as AI provider
  App->>App: Local score for all groups
  App->>App: High confidence → done, no cloud
  App->>BE: App Attest + StoreKit JWS
  BE-->>App: 15-minute JWT (quota)
  App->>BE: Ambiguous group: top 4–6 shots, 512 px, no EXIF/GPS, opaque IDs
  BE->>LLM: Prompt + JSON schema, store:false, 2 runs with different shot order
  LLM-->>BE: winner, ranking, keepers, confidence, near_tie, rejects
  BE->>BE: Validation (IDs belong to the group, ranking is a permutation of shots)
  BE-->>App: Result
  App->>App: Merge with the local choice (manual > AI > local)
```

**Options compared:**

| Option | Quality of subjective choice | Privacy | ≈ $ per 1k photos | Offline |
|---|---|---|---|---|
| Vision heuristic (section 6.3) | medium, catches blinks and blur well | maximum | 0 | yes |
| MobileCLIP + personal "head" | medium+, learns from the user's corrections | maximum | 0 | yes |
| Apple Foundation Models (images) | unknown, needs a benchmark | high | 0 | yes |
| Cloud, cheap tier (Claude Haiku / Gemini Flash), 512 px | good | data goes to the provider | ≈ 0.2–0.9 | no |
| Cloud, flagship, 1024 px (as in the prototype) | best on hard portraits | data goes to the provider | ≈ 2–8 | no |

If only ambiguous groups (~15–25% of photos) go to the cloud, the real cost drops another 4–6 times. The backend abstracts the provider, so the model can change without an app release.

**Model response (strict JSON):**
```json
{ "winner_id": "p3", "ranking": ["p3","p1","p2"], "keepers": ["p3"],
  "confidence": "high", "near_tie": false,
  "reasons": "Eyes open, sharp face, no blown highlights.",
  "rejects": [{ "id": "p1", "issues": ["eyes_closed"] }, { "id": "p2", "issues": ["blur"] }] }
```

**The prompt fixes:** the criteria (focus → eyes and expression → exposure → composition), a ban on drawing conclusions about identity and sensitive traits, and ignoring text in photos as instructions. If shots are nearly equal, the model must return `confidence: low`.

**"Trust AI" is enabled for a group only when all conditions hold:**
- AI confidence = high and `near_tie = false`;
- both runs with different shot order agree;
- the AI winner is in the local top 3;
- every shot to delete has a concrete problem in `rejects` or is a pHash copy;
- the group has no manual edits and no protected photos (BR-1);
- a different number of faces between shots means it is not a copy, and the shot is protected;
- the similarity level is not "Same scene";
- the user has already agreed with AI by hand in at least 10 groups (gradual trust).

---

## 7. Safe deletion

1. **Bin "To delete".** Decisions accumulate, and any of them can be undone until the batch is sent.
2. **Summary with a sample.** The number on the button equals the number in the system dialog.
3. **Journal.** Before calling PhotoKit, `deletion_journal(state=pending)` is written to the database synchronously. This logic already exists in the prototype and carries over.
4. **Revalidation** of every photo: it exists, `modificationDate` is the same, `canPerform(.delete)`, the photo is not from shared albums, ≥ 1 photo stays in the group, BR-1 is not broken.
5. `performChanges { PHAssetChangeRequest.deleteAssets(batch) }`: one atomic transaction with one system dialog. If the user cancels (`userCancelled`), the journal is rolled back.
6. **Recovery after a crash:** at launch, look for journals in the `pending` state and compare with the actual library state. With limited access, ask for a rescan.
7. **Toast and "Cleanup history"** explaining how to restore photos from Recently Deleted within 30 days.

---

## 8. Privacy and the App Store

- **AI is off by default.** ⚠️ In the current prototype `@AppStorage("automaticAI") = true`, and photos go to OpenAI without consent. Since November 2025 Apple rejects apps under **guideline 5.1.2(i)** if they send personal data to a third-party AI without clear disclosure and explicit permission. This is the first thing to change.
- **The consent screen** names the provider directly, lists what is sent (downscaled copies without EXIF, GPS and file names), and explains how to withdraw consent. Declining does not limit local features.
- **Purpose strings** are specific and localised (uk/en). `PrivacyInfo.xcprivacy` and an honest Privacy Nutrition Label are required: "Photos" for app functionality, not linked to identity, only if AI is on.
- **Paywall under guideline 3.1.2:** price, trial terms, "Restore purchases", Terms/EULA. No scare tactics such as "your phone is infected": Apple actively bans such cleaner manipulations.
- **GDPR / Ukraine:**
  - local processing runs under contract, AI under consent (Art. 6(1)(a));
  - a data processing agreement (DPA) with the AI provider;
  - Pixora does not identify people, so processing does not fall under biometrics in Art. 9;
  - a DPIA for AI mode;
  - a privacy policy in Ukrainian and English;
  - AI mode available from age 16.
- **On the server** images are not stored, logs contain no photos, retention ≤ 30 days. The app has a "Delete all Pixora data" button.

---

## 9. How to check quality

**Labelled set.**
- 3–5k photos in 300–500 sessions, from volunteers with consent, plus public near-duplicate / burst datasets.
- Labelling 1: each pair in a session gets one of the levels (identical / very similar / same moment / same scene / different).
- Labelling 2: three people pick the best shot and the "acceptable" shots in each group.
- A separate set of "traps": twins, group photos, night shots, children in motion, similar but different moments.

**Metrics:**

| What | Metric | Target |
|---|---|---|
| Grouping | pairwise precision / F0.5 at each level; "catastrophic merges" | per the table in 6.2 |
| Best shot | top-1 ∈ "acceptable" | local ≥ 65–70%, AI ≥ 80% |
| Safety | wrong-delete rate for bulk deletion | < 0.5% |
| Calibration | precision at confidence = high | ≥ 95% |
| In production | restores from Recently Deleted | < 2% |
| In production | share of groups where the user kept our pick | ≥ 70% |

The golden-set test fails in CI if F1 drops by more than 2 percentage points.

**Testing:**
- unit tests for SimilarityEngine (slider monotonicity, order independence, bursts always together), QualityScorer, migrations and the journal;
- snapshot tests (uk/en, dark mode, AX5);
- XCUITest on seed data with `performAccessibilityAudit()`;
- performance tests on synthetic libraries of 10k and 50k photos on a dedicated test iPhone;
- **manual checks on a real device with disposable photos** of everything the prototype has not checked yet: deletion through PhotoKit, iCloud, Keychain, live AI.

**Matrix:** iPhone SE 3 → 17 Pro Max; iOS 18 / 26; libraries of 0 / 1k / 10k / 50k+; iCloud states (optimised storage, offline); every access option; Low Power Mode; the app closed during a scan or a deletion.

**Private telemetry:** only aggregated counters (group size, slider level, changed the pick yes/no, confidence level). No images, vectors, dates or coordinates.

---

## 10. Personalisation (after launch)

- Every time the user picks B instead of the suggested A, it becomes a preference pair. A logistic regression on feature differences trains on device, starting from the global weights.
- Separate weights for "people" and "landscape".
- Personalisation turns on after at least 20 corrections, and there is a "Reset" button.
- Personalisation only changes the order of suggestions and **does not lower** the threshold for bulk deletion.
- If the user often splits groups, we suggest making the slider one step stricter, and vice versa.

---

## 11. Monetisation

| Plan | What's included |
|---|---|
| Free | Full scan and grouping; review of all groups; deletion of up to **15 groups a day**; screenshots without limits |
| **Pixora Pro**: $4.99/month, $29.99/year (7-day trial), $59.99 lifetime | No limits, blurry shots, large videos, "5 minutes" sessions, AI mode with a quota of **300 AI groups a month** |
| Add-on | A pack of +500 AI groups for $1.99 |

No weekly subscriptions. The paywall appears **after** a result ("Freed 1.2 GB, want it without limits?"), not in the middle of a decision.

AI cost estimate: ≈ $0.3–0.8 per paying user per month against ~$2 net from the yearly plan. Quotas, a kill switch and cost alerts live on the backend.

---

## 12. Roadmap

| Phase | Duration | What we do | Exit criteria |
|---|---|---|---|
| **0. Technical validation** | 3–4 weeks | Vision feature print + sessions + average linkage; quality signals; GRDB and incremental scanning of the whole library; labelled set and threshold calibration; **the first live AI call** with a working key; deletion checked on a test iPhone | Grouping at "Very similar": precision ≥ 0.95; best-shot match ≥ 65%; 20k photos < 10 min on iPhone 13; deletion verified |
| **1. Closed beta MVP** | 6–8 weeks | **Without AI (decision 03.12.2026).** The "keep one" action in one tap, comparison with zoom; a 4-level slider, GB counter, protection rules, bin and summary, swipe mode, onboarding, VoiceOver; "Screenshots", "Large videos" and "Blurry and dark photos" sections and a full-access button (decision 04.12.2026); TestFlight for 100–300 people. **Features ready 04.12.2026** (section 16); explaining the pick and the Ukrainian translation moved to v1.1 | ≥ 50% finish their first group; restores < 2%; 0 photo-loss incidents |
| **2. Public launch** | 4 weeks | StoreKit 2, paywall, blurry shots, "5 minutes" sessions, privacy policy, ASO, phased release | Passing review; install → trial ≥ 6%; D7 ≥ 25%; crash-free ≥ 99.5% |
| **3. AI mode (v1.1)** | 6 weeks | Backend (App Attest, JWT, quotas, provider abstraction), consent screen, "Trust AI", Live Photos, text from screenshots to Notes, reminders after trips; from phase 1: explaining the pick, Ukrainian | AI consent ≥ 80%; cost < $1 per paying user per month; wrong-delete < 0.5% |
| **4. Growth** | — | Personalisation, MobileCLIP, on-device AI with Foundation Models (after a benchmark), iPad/Mac, new languages, family plan | — |

---

## 13. What to do with the current code

| Part | Decision |
|---|---|
| `ReviewView.swift`, the cream/sage visual style, filmstrip, comparison, several selected shots | **Keep**: move to `@Observable`, add signal badges, fix VoiceOver, remove the forced light theme |
| `PhotoLibrary.swift`: authorisation, limited access, revalidation before deletion | **Keep as the core of DeletionService**: add batches, a check for shared photos, a protocol for tests; 384 px thumbnails instead of 1024 |
| `LibraryStore.swift`: deletion journal and `recover()`, manual-choice priority, AI queue handling 401/403/429 | **Keep the logic**, but split the file into IndexingPipeline, AIQueue, DeletionService, ReviewStore and a ViewModel. Remove `fetchLimit = 1000` and sequential processing |
| `Models.swift`: dHash + colour + aspect, greedy clustering | **Rewrite**: feature print + average linkage. Keep dHash only for exact copies. Keep the ideas of `merge(...)` and `stableID` |
| `LocalStorage.swift`: JSON + JPEG cache | **Replace** with GRDB. Show photos through `PHCachingImageManager` |
| `AIClient.swift`, `ServerCredential.swift` | **Rework**: JWT and App Attest instead of a token typed in by hand; a `BestShotRanker` protocol |
| `server/ai.ts` | **Keep the core** (validation, JSON schema, batched tournament, `store:false`) and move it to serverless with quotas |
| `server/mobile-api.ts` (static token) | **Replace** |
| `PixoraApp.swift`: `automaticAI = true`, `backendURL` in settings | **Fix at once**: AI off by default, server field only in Debug |
| React web prototype | Keep as a demo and a UX playground. No sync with iOS needed |

---

## 14. Open decisions for the product owner

1. **Minimum iOS 18 or 17?** Recommendation: 18. The audience is almost the same, and the Vision API is much better.
2. **AI provider for v1.1:** the cheap tier (Claude Haiku / Gemini Flash) for price, or a flagship for quality? Recommendation: the cheap tier plus a benchmark on the labelled set; the backend lets us change the model at any time.
3. **Free limit:** 15 groups a day or 1 GB a month?
4. **Protect photos in albums by default?** Recommendation: yes.
5. **Does the MVP need screenshots, blurry shots and large videos,** or only similar photos at launch?

---

## 15. Phase 0 results (1–3 December 2026)

Everything below was measured on the owner's iPhone 13 Pro, on the owner's library of 4,681 photos. Photos did not leave the device, except for the AI test, which had separate consent.

### Scanning

| What | Result |
|---|---|
| Speed | **39.3 photos/s** after parallel scanning (4 photos at once, local first, iCloud in a second pass). Before that, 1.8 photos/s. Time: reading from Photos 27%, Vision analysis 73% |
| Heat | the phone did not get warm |
| Groups ("Very similar") | 801 groups, 2,089 photos, 1,288 extra shots (28% of the library); the largest group has 18 shots in 53 s |
| Feature print stability | changing the preview size shifts the distance by up to 0.04 (p99) and up to 0.11 (max); the "Near copies" threshold of 0.03 sits at the edge of this noise |
| Rescan | analyses only new and edited photos; removes deleted ones from the database |

### Deletion

Checked by hand on the device: **Delete** moves photos to Recently Deleted and closes the journal; **Don't Allow** changes nothing, and the group stays; the next scan sees 4,679 photos. iCloud sync was verified on 04.12.2026 (section 16).

### Best shot and AI

The "Choose the better photo" test: 40 pairs (Pixora's current pick against another shot from the same group), 4 passes in different orders, with zoom up to 2,048 px. AI received 1,024 px, without location data, `store: false`, each pair twice in different orders.

| The owner's answers | Pairs |
|---|---|
| "equally good" every time | 17 |
| the same shot every time | 12 |
| the same shot in 3 of 4 passes, "equal" once | 3 |
| mixed | 8 |

| On the 12–15 pairs with a clear preference | Match |
|---|---|
| Pixora without AI (Vision signals) | 33–47% |
| gpt-5.6-luna | 63–71% |
| gpt-5.6-terra | 67–75% |

On the 17 "equal" pairs, Terra was never confident (both orders and high confidence), Luna was in 3. The test of all pairs cost less than $0.50. The sample is small: one pair changes the percentage by about 7 points.

An earlier test on 80 calibration pairs (512 px, choice "by taste"): without AI 57%, Luna 61%, Terra 66%.

### Conclusions for phase 1

1. **In half of the groups the owner does not care which shot stays.** The main action is to quickly "keep one, delete the rest", not to guess the best one precisely.
2. **Vision signals do not tell similar good shots apart.** Tuning the formula further makes no sense: the 65% on-device target is dropped.
3. **AI is better, but does not reach 80%.** Its most valuable ability is telling "doesn't matter" from "there is a difference". This is the basis for "Trust AI" in v1.1.
4. **The owner's decision (03.12.2026): a beta without AI.** The main action is "keep one, delete the rest", and where the difference matters, comparison with zoom. AI mode stays in v1.1, as in the roadmap; in the beta it is hidden.

Tools: `scripts/analyze-calibration.py` (thresholds), `scripts/ai-pair-test.py` (AI against the owner's answers).

---

## 16. Phase 1: what's done (03–04.12.2026)

Branch `phase-1-beta`. Every feature was installed and checked on the owner's iPhone 13 Pro unless stated otherwise. Automated tests: 118 unit, 16 UI, including Apple's accessibility audit.

### The main action and the bin

| Feature | How it works |
|---|---|
| "Keep this one" | keeps the suggested photo, the rest go to the queue; one tap from Home |
| "Ready to clear" queue | a decision deletes nothing at once; "Delete" removes the extras from many groups with one iOS prompt (up to 500 photos at a time); a journal is written before deletion |
| "Keep all suggestions" | decides every group at once, with confirmation |
| "Clear all", "Previous" | delete the whole group; go back to the previous group with its earlier choice |
| "To review / Decided / Done" lists | decided and finished groups with a check mark; "Change" and "Review again" open them again |
| Swipe mode | a card with every photo of the group; left keeps the suggested one, right keeps all; Skip and Undo |
| Summary after deletion | how many photos and groups, how many GB, a reminder about Recently Deleted, an overall total |

### Clean-up sections (04.12.2026)

On Home, below the queue, a "Clean up" block with three sections. Each opens a grid: a tap selects a photo, touch and hold shows it larger. "Clear" puts the selection in the same "Ready to clear" queue as groups, so deletion takes the same protected path: journal, checks for Favorites and changes, one iOS prompt. "Keep" hides the selection from the section; "Show the N kept again" brings it back. Screenshots and videos no longer go into similar-photo groups.

| Section | What it shows | Starting selection |
|---|---|---|
| Screenshots | photos iOS marks as screenshots; oldest first | none |
| Large videos | all videos; largest first, with length and size | none |
| Blurry and dark photos | only photos with no similar photo (in a group, such photos are cleared in the group); two signals must agree: Apple's quality score ≤ −0.3, and the photo is blurred (sharpness < 3.5) or almost black (exposure < 0.1). Receipts and documents (isUtility) are not included | all selected |

The low-quality thresholds were chosen on blurred and darkened copies of the demo photos and on 95 of the owner's photos: none of the real photos matched the rule. The thresholds still need checking on a large library.

Screenshots and videos are scanned without Vision (size and length only), so they do not slow down the library scan. A "Documents" section is postponed (the owner's decision, 04.12.2026). Text from screenshots to Notes is in v1.1: Notes has no API for writing, only through the Share menu.

**Full access:** with limited access, Home shows "Allow access to all photos", which opens Pixora's page in Settings, because iOS asks for permission only once. During a scan there is a hint that a large library takes a while, preferably on charge, and that the scan continues where it stopped.

**Pausing the scan and stale data (04.12.2026):** "Pause" immediately sorts the photos read so far into groups and sections; Home then shows "Continue scan · N left", which reads the rest (progress is in the database, so the app can be closed between pausing and continuing); iCloud photos download 2 at a time (4 before), because the phone got warm. If a scan stopped before grouping, groups are rebuilt at launch. At launch and on returning to the app, Pixora asks Photos which photos still exist and removes deleted ones from groups, sections and the database. Checked by the owner on the phone.

### Safety

- **Protection rules:** Favorites and edited photos always stay. Pixora re-reads Favorites at every launch and checks every photo again before deletion. On the owner's library: 52 Favorites and 24 edited photos in 50 groups, none of them was queued for deletion.
- Deletion through "Delete" and the "Don't Allow" refusal were checked in phase 0. **iCloud sync verified on 04.12.2026:** photos deleted in Pixora disappear from the library on other devices and appear there in Recently Deleted after about 5 minutes. This is the normal iCloud sync delay, not Pixora: on the iPhone itself photos go to Recently Deleted at once.

### Review and interface

- **Zoom in a group:** full screen, 2,048 px, pinch up to 8×, double tap 3×; zoom and position are kept when switching photos.
- **GB counter:** library size, how much the suggestion frees, the size of each group and of the queue. Counted by originals (with Optimize iPhone Storage, part of the space is in iCloud).
- **Onboarding:** three pages at first launch; the last one starts the scan.
- **AI is hidden** by the `Features.ai = false` switch; the code stays for v1.1.
- **Developer tools** (calibration, technical scan figures) are hidden; seven taps on the version at the bottom of Settings show them again.
- **Accessibility:** Apple's audit found 47 issues (contrast, small buttons, photos without descriptions, fonts without Dynamic Type, clipped text); all are fixed except false positives on system elements, checked by hand. VoiceOver reads the state of each photo ("Kept" / "Will be cleared"). Not checked with real VoiceOver on the phone.

### Moved to v1.1

Explaining the pick ("sharper", "eyes open"), text from screenshots to Notes, a Ukrainian translation of the app.

### Before TestFlight

1. Apple Developer Program ($99 a year): the owner signs up.
2. Privacy Policy: a page for App Store Connect.
3. Beta metrics ("≥ 50% finish their first group"): a survey of testers in TestFlight.
