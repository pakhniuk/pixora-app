# Pixora

A responsive React + TypeScript prototype of the **Home** and **Photo review** screens, with English copy and the “Focus on the shot” design.

## Run

```sh
npm install
npm run dev
```

Open the local URL printed by Vite. Build for production with `npm run build` and serve that build with `npm run preview`.

## Included

- Home screen with potential storage savings, the next group, and a queue.
- Direct routes at `/review/by-the-lake`, `/review/evening-walk`, and `/review/mountain-weekend`.
- Photo previews, previous/next controls, independent keep selections, and comparison with the Best shot.
- An explanation of the suggested Best shot, confirmation dialog, completed groups, and demo reset.
- Local browser persistence, keyboard-accessible controls, and mobile layouts.
- **Choose folder** imports photos, including nested folders, with progress, cancellation, and unsupported-file feedback.
- Local visual grouping, a basic sharpness/exposure recommendation, original file sizes, and persistent folder review.
- Automatic, sequential AI comparison after folder import, with a global progress indicator and pause/resume.
- Optional per-group reanalysis through the same server-side OpenAI integration.

## Connect AI

1. Copy `.env.example` to `.env.local` if a local settings file does not exist.
2. Set `OPENAI_API_KEY` in `.env.local`. Keep this key on the server. Never prefix it with `VITE_` or put it in browser storage.
3. Run or restart `npm run dev`.
4. Leave **Automatically analyze with AI** enabled and choose a photo folder. AI compares each group automatically after local import finishes.

The default vision model is `gpt-5.6-terra`; set `OPENAI_VISION_MODEL` to change it. The API key and selected model must be available to your OpenAI API project. API usage requires available quota/billing.

AI compares resized previews of every photo in a similar group, considering focus, exposure, composition, and visible portrait details such as open eyes and expression. With automatic analysis enabled (the default), choosing a folder starts the queue after local grouping. This sends re-encoded JPEG previews (up to 1,024 px) to OpenAI; original files, names, and paths are not sent. The folder picker explains this before selection, and the preference can be disabled for local-only imports. Single photos are kept without API requests. For more than 12 photos, the server compares batches, then their winners. The current limit is 60 photos per group; larger groups are flagged for manual review. Requests set `store: false`; this does not override the provider's API data handling policies.

Automatic analysis runs one group at a time, continues across page navigation, and caches each successful result immediately. Use the global pause button to stop; that pause survives reloads. Resume compares only unfinished groups. An import interrupted by a reload resumes if it was still enabled; already successful groups are not sent again. Changing folders or returning to the demo cancels the previous queue. A failure in one group does not block others; authentication/quota errors stop the whole queue until an explicit resume. The folder queue does not retry automatically in a loop. Older folders imported before this feature need a single **Resume AI analysis** action or a fresh selection to start.

The winning photo is identified by its ID. Thumbnails stay in filename order, so the recommendation can be photo 2, 3, etc. An untouched automatic selection follows the AI winner; if you manually change a group during background analysis, your exact keep selection has priority. Manual per-group reanalysis preserves previously chosen multiple favorites while adding the new suggestion. The explanation, confidence, winner, and selections persist locally. Close comparisons explicitly show low confidence. API errors, refusals, cancellation, and missing configuration preserve existing picks and never masquerade as a successful AI recommendation. Demo badges say **Demo pick**, local suggestions say **Suggested / Local pick**, and **Best shot / AI pick** appears for imported photos only after a successful model response.

The backend runs as server-only Vite middleware for both `npm run dev` and `npm run preview`. A static-only deployment cannot run these endpoints; provide a server and appropriate authentication/rate limiting before exposing a paid API outside this local prototype. The development server binds to `127.0.0.1` and rejects cross-origin API requests.

References: [OpenAI vision inputs](https://developers.openai.com/api/docs/guides/images-vision), [structured outputs](https://developers.openai.com/api/docs/guides/structured-outputs).

## Sort your own photos

On the home screen, select **Choose folder**, then choose a directory in the system picker. On the local macOS app, one native folder picker grants both reading and confirmed Trash access. Originals are read sequentially through the loopback server, so import does not retain the entire original library in browser memory. On unsupported platforms, the browser directory/individual-image picker remains available for read-only sorting.

Photos are initially decoded and compared in the browser. Close visual matches are grouped using a perceptual difference hash, color difference, and aspect ratio. The initial local suggestion uses a basic sharpness/exposure heuristic, not AI or face analysis. Automatic AI comparison starts after import when enabled, as described above. Unmatched images stay in individual groups, with no suggested removals. Grouping is deliberately conservative and will miss some pose or angle changes.

Previews (up to 1,600 px) and file metadata are cached locally in IndexedDB; original photos are not uploaded to a remote server. The local deletion bridge reads originals from the folder you explicitly reconnect to verify their SHA-256 fingerprints. Resized previews are sent to OpenAI when automatic analysis is enabled or a manual comparison is requested. Picks and completed groups are restored after reloading. Browser storage can be cleared or unavailable; the app reports caching failures and keeps the folder usable for the current visit. Switching to **Use demo photos instead** restores the separate demo selection. Importing another folder replaces the previous cached folder.

JPG, PNG, WebP, AVIF, GIF, BMP and other images supported by the browser can be imported. Unsupported or damaged images are skipped and listed. HEIC/RAW support depends on browser decoding and may require conversion to JPG first. GIF previews use a still frame. Dates come from file modification times, not EXIF capture dates.

### Delete extra photos from the original folder

On this local macOS app (macOS 14+ with `/usr/bin/trash`), select **Choose folder** once on Home. That same selection supplies the images and grants access for later confirmed deletion. **Keep N · Delete M** then opens the exact keep/remove list with **Delete M photos**, without separate Connect/Reconnect actions. Folder access is remembered across browser reloads and server restarts in the ignored, private `.pixora-local/folders.json` file (directory mode 700, file mode 600, denied by Vite’s file server). The browser stores only its capability token with the cached folder, never an arbitrary filesystem path.

Older cached imports show **Choose folder** once in the confirmation: choosing the original directory verifies its photos against cached fingerprints/previews and also grants Trash access in that one dialog. Group IDs, AI recommendations, manual picks and review progress are preserved. Verification stays local and does not repeat AI requests. Changed or missing originals stop the upgrade without replacing the existing library. If the folder is moved, permissions are revoked, or local app storage is cleared, choosing it again is necessary.

Only unselected files in the confirmed group move to **macOS Trash**, using the system `trash` command. Selected files, other groups, non-images, skipped images and folders stay in place. Restore files from Trash in Finder if needed; disk space is reclaimed when Trash is emptied. The app does not empty Trash. With unsupported platforms or an unavailable local backend, **Set aside** explicitly saves picks without filesystem changes.

Before any move, the server verifies every kept and removed photo against its original SHA-256 fingerprint, checks paths remain inside the user-approved directory, and refuses symlinks, missing files, changed content or a different folder. Requests are accepted only on the loopback app with same-origin JSON requests and a random folder capability. Automatic analysis pauses while the deletion confirmation is open and resumes after it closes; the confirmed selection is frozen. Manual AI requests for that group are cancelled.

After a successful deletion, review opens the next unreviewed group, wrapping to earlier pending groups if needed; Home appears when the queue is finished. Successful removals also prune cached previews and group membership; resetting review cannot resurrect deleted photos. Partial failures report what moved and leave the remaining group available for review. A pending operation ID is saved before filesystem changes so a reload or lost response can recover the outcome from the running local server without repeating deletion. If both the server and browser restart before an outcome can be recovered, reimport is required to refresh actual file contents. Folder capabilities persist privately on this Mac; operation results remain in server memory.

The native picker uses AppleScript Standard Additions ([Apple documentation](https://developer.apple.com/library/archive/documentation/AppleScript/Conceptual/AppleScriptLangGuide/reference/ASLR_cmds.html)); `man trash` documents the system Trash command.

## Demo scope

The demo does not access a device’s photo library, run AI, or delete real photos. Each demo group uses several crops of the same sample photo; recommendations and estimated file sizes are illustrative. Confirming deletion marks the group as reviewed in this browser. Use **Reset demo** to restore the queue.

Sample photos are from Unsplash. Original image URLs are recorded in `public/photos/credits.md`.

For a deployed build, configure the host to serve `index.html` for application routes so direct review links work.

## Browser checks

```sh
npx playwright install chromium
npm run test:e2e
```

Browser tests intercept AI endpoints and native folder pickers and default to local-only import to avoid spending API quota. Queue tests explicitly enable automatic analysis and supply mocked model responses. Live API checks are separate, intentional runs using public test photos.

Deletion tests use disposable temporary directories and a separate temporary Trash adapter to verify actual disk changes, retained files, cancellations, changed files, partial failures, reload recovery, path validation, and duplicate requests. A macOS-only test also exercises the real system Trash command using a uniquely named test file. No user photos are used.

## Intentional live workflow check

On macOS, with the local API key configured:

```sh
PIXORA_LIVE_WORKFLOW=1 npx playwright test tests/live-workflow.spec.ts --workers=1
```

This opt-in test uses an isolated browser context and five uniquely named disposable copies of the bundled public sample photos. It opens the real system picker inside that fixture folder; select that folder when prompted. A guard refuses other directories before importing or sending any photos to AI. Two real vision requests run automatically, followed by cancellation/confirmation checks, real macOS Trash verification, exact kept-file byte comparisons, and navigation to the next group. The fixture originals are removed afterward; report and screenshots remain in `test-results/live-workflow/`. A deliberate reuse of an already human-confirmed fixture is recorded as such in the report's `pickerMode`. Normal test runs skip the live check and do not spend API quota.

## Browser and native iPhone versions

The React browser app now expands into a desktop workspace at 960 px and above: a source sidebar and review queue on Home, and side-by-side photo and decision controls in review. Smaller browsers retain the compact touch layout. Run it with `npm run dev`; the existing local macOS folder/Trash integration remains available. Ordinary hosted or non-macOS browsers can import and review photos but cannot use the local Mac Trash bridge.

The native SwiftUI app lives in [`ios/Pixora.xcodeproj`](ios/Pixora.xcodeproj). See [`ios/README.md`](ios/README.md) for simulator/device setup, Photos permissions, limits and validation. Both versions reuse the same server-side AI contract; the native app uses PhotoKit for deletion and never embeds the OpenAI secret. They do not yet sync review state.

An authenticated, optional AI-only companion service for iPhone deployments is available via `npm run api:mobile`. It binds to loopback by default and requires HTTPS before binding externally; its separate server access token is stored privately, and Photos/folder endpoints are not exposed by that service. The existing browser dev server remains unchanged.
