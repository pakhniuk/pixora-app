# Pixora for iPhone

A native SwiftUI iPhone app targeting iOS 18+, sharing the browser app's server-side AI contract. This is a development build; App Store distribution and a hosted backend are not configured.

## Run in the simulator

1. Only for AI, which is off in phase 1 (`Features.ai = false`): start the web development server with `cd web && npm run dev`.
2. Open `ios/Pixora.xcodeproj` in Xcode, select the **Pixora** scheme and an iPhone simulator, then Run.
3. Try the demo, or use **Choose Photos** and grant the Photos access you prefer.
4. The simulator defaults to `http://localhost:5173` for AI. The OpenAI key stays in the Mac's `.env.local` at the repository root.

Recreate the dependency-free Xcode project after adding Swift files with `python3 scripts/generate-ios-project.py`. The generated project and shared scheme are checked in, so no generator installation is needed.

## Run on an iPhone

Select your Apple development team under Signing & Capabilities, choose your own bundle identifier, select your connected iPhone, and Run. The simulator's localhost address points to the phone itself on a physical device, so configure a reachable **HTTPS AI server** and its **server access token** in Pixora Settings. The token is a separate application credential stored in Keychain; never paste an OpenAI key into the iPhone app.

The optional companion service provides only the AI endpoints, never the Mac's folder bridge:

```sh
cd web && npm run api:mobile
```

By default this binds to `127.0.0.1:5174`. A private random application token is created in `web/.pixora-local/mobile-access-token`; it is not printed in logs. Set `PIXORA_CLIENT_TOKEN` to provide your own token of at least 24 characters. Both status and comparison endpoints require `Authorization: Bearer <server-access-token>`.

To serve a physical phone, deploy this service behind HTTPS with a certificate trusted by the device, or set `PIXORA_MOBILE_HOST`, `PIXORA_TLS_CERT` and `PIXORA_TLS_KEY`. The service refuses non-loopback HTTP. `PIXORA_MOBILE_PORT` defaults to 5174. All OpenAI settings remain server-side. Public deployment still needs operational rate limits, account management and a privacy policy before distribution.

## Implemented behavior

- Native Home, review, comparison, filmstrip, multiple keep selections, settings, and explicit confirmation screens in the same cream/sage visual style.
- PhotoKit read/write authorization, including limited access and a link to manage selected photos. Scans cover every accessible image. Each analysed photo is stored in a SQLite index (`scan.sqlite`, through the GRDB package) every 50 photos, so a closed app resumes where it stopped and later scans only analyse new or edited photos. Home shows how many photos the last scan analysed and how long it took. There is no album picker in this version. With limited access, Home also offers "Allow access to all photos", which opens Pixora's page in Settings.
- Clean-up sections on Home: Screenshots (oldest first), Large videos (largest first) and Blurry and dark photos (photos with no similar shot, where Apple's aesthetics score is at most −0.3 and the photo is blurred or almost black; see `LowQuality`). Screenshots and videos are scanned without Vision and are not grouped with photos. Picks join the same Ready to clear queue as groups, so they are deleted through the same journal and checks; "Keep" hides photos from their section.
- Parallel scanning (four photos at a time for photos stored on the phone, then iCloud-only photos two at a time in a second pass, so the phone stays cool; Pause sorts what was read and Home offers to continue) and on-device preview caching. Home shows the speed and how the time split between reading and analysis. Each photo gets a Vision feature print plus quality signals (sharpness and exposure in the face or centre region, aesthetics, face capture quality, open eyes). Photos are split into sessions by time, place and burst, then grouped by average-linkage clustering with a size limit. Settings offers four similarity levels (Near copies, Very similar, Same moment, Same scene); changing it regroups the last scan without reading Photos again. The default best shot comes from those signals with a high, medium or low confidence. Thresholds were calibrated on the owner's labelled pairs; see `docs/phase-0-results.md`. iCloud originals may require a network connection. Unsupported/unavailable photos are skipped. Cancel interrupts a preview download, and a download that takes over 90 seconds is skipped.
- Photos with no similar match are not reviewed or counted, and their previews are removed after a scan. Photos in finished groups stay reviewed after another scan unless a photo was edited or a new similar photo joins them.
- AI is hidden in the phase 1 beta (`Features.ai = false` in `Models.swift`); everything happens on the phone. With the flag on, AI comparison is off until the person turns it on. Then it runs sequentially through `/api/ai/best-shot`. Only resized JPEGs and opaque IDs leave the phone. Successful recommendations persist; manual picks take priority; cancellation and failures keep picks intact. A failed group does not stop the queue, and Home shows how many failed. HTTP 401, 403, 429 and 503 stop the queue. A group over the server's limits (60 photos, 2 MiB per encoded image, 28 MiB per request) is not split: it fails on its own with a clear message and is left for manual review. Analysis pauses in the background and during deletion review; resume from Home when ready.
- Persistent groups, picks and completed reviews in the app's protected Application Support directory. Demo recommendations are labelled as demo picks, not live model results. This folder, including the saved review, is excluded from device backups, so a restored device starts with a new scan.
- Developer tools are hidden from testers: tap the version at the bottom of Settings seven times to show scan timings and Settings → Calibration. Calibration has two tests that stay on the phone: **Label photo pairs** (how alike two photos are, for the similarity thresholds) and **Choose the better photo** (40 pairs from your groups, repeated in several passes, with full-screen zoom), for measuring the best-shot pick against your own choices.
- Deciding a group deletes nothing. "Keep this one", "Keep all suggestions", the group screen and the swipe mode put the extras in a "Ready to clear" queue on Home; groups can be put back, reopened from the Decided and Done lists, or undone with Previous. "Delete" removes the queued extras of many groups with one Apple Photos confirmation (up to 500 photos at a time), then shows how much space was freed. Every asset is revalidated, and favorites and edited photos are refused, immediately before the atomic PhotoKit transaction. Recovery uses a saved multi-group journal and removes previews no group uses; ambiguous permission states require a new authorized scan.
- Favorites and edited photos are always kept. Pixora rereads favorites on every launch, adds protected photos to every unfinished group, and finishes a decided group left with nothing to clear.
- Photo sizes (originals, including edits and Live Photo videos) are read in the background and shown for the library, each group, the suggestions and the queue.
- Full-screen zoom on the group screen (2,048 px, pinch and double-tap); the zoom stays when switching photos.
- Three-page onboarding on first launch. Accessibility: Apple's accessibility audit runs as a UI test on every main screen; secondary text meets 4.5:1 contrast, tap targets are at least 44 points, large titles follow Dynamic Type, and VoiceOver reads whether each photo is kept.
- Replacing real groups with demo photos asks for confirmation first, and is refused while a deletion journal is pending. Demo mode never accesses or deletes real Photos assets. Deletion works through Apple Photos, not the Mac Trash bridge. Deleted real assets follow Photos' Recently Deleted recovery behavior.

## Validation and limits

Simulator UI tests exercise preview/keep independence, cancel/confirm, automatic next-group navigation, keeping zero prevention, settings, the demo confirmation, the AI failure count and single-photo exclusion, using bundled demo images or in-memory groups only (the `--ui-test-seed` launch argument exists only in Debug builds). Unit tests in `PixoraTests` cover grouping, the AI queue against a local URL stub, saving, preview caching, journal recovery logic, backup exclusion and request cancellation with a stubbed request. No test authorizes Photos, uploads, or deletes personal photos.

**Checked by hand on an iPhone 13 Pro (December 2026):** a 4,681-photo scan at 39 photos/s, PhotoKit deletion to Recently Deleted, and cancelling the system deletion prompt, and iCloud deletion sync. A live AI comparison ran from the Mac with `scripts/ai-pair-test.py`, not through the app. **Not tested:** cancelling a real iCloud download (`PHImageManager` is not called by any test), storing a token in Keychain, and live AI from the app. The native target builds with the installed Xcode; real-device limited permissions, iCloud downloads, system deletion prompts, and AI connectivity should be verified with disposable photos on your device before daily use. No real iOS Photos deletion or App Store release is claimed by the demo tests.

```sh
xcodebuild -project ios/Pixora.xcodeproj -scheme Pixora \
  -destination 'platform=iOS Simulator,name=iPhone 16e' \
  -derivedDataPath ios/build CODE_SIGNING_ALLOWED=NO test
```

The native app does not currently sync review state with the browser. They share the AI backend and interaction model; each version keeps its own local library. Demo sample photo credits are in `../web/public/photos/credits.md`.

Apple references: [PhotoKit](https://developer.apple.com/documentation/photos/phphotolibrary), [Photos change requests](https://developer.apple.com/documentation/photos/phassetchangerequest).
