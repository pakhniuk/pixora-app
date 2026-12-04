# Pixora details

This page holds the detail behind the [README](../README.md). Live OpenAI behavior is not covered by automated tests, so the AI behavior below is described from the code and from tests with mocked responses.

## Screens and routes

- **Home** shows the photo source, the storage estimate, the next group and the queue.
- **Review** is at `/review/<group-id>`. The demo groups are `/review/by-the-lake`, `/review/evening-walk` and `/review/mountain-weekend`.
- Review has previous and next controls, independent keep selections, a comparison with the Best shot, an explanation of the suggestion and a confirmation dialog.
- At 960 px and wider, Home and Review use a two-column desktop layout. Smaller windows use the compact touch layout.

For a static deployment, configure the host to serve `index.html` for application routes so that direct review links work. The AI and folder endpoints are not available in that setup.

## Demo mode

The demo does not read a device's photo library, run AI or delete real photos. Each demo group uses crops of one sample photo, and its recommendations and file sizes are illustrative. Confirming a deletion only marks the group as reviewed in this browser. **Reset demo** restores the queue.

## Folder import

On the local macOS app, **Choose folder** opens one native picker. That one choice supplies the photos and grants access for later confirmed deletion, and originals are read through the loopback server. Elsewhere, the browser's directory or image picker is used for read-only sorting.

- Photos are decoded and compared in the browser. Close matches are grouped by a perceptual difference hash, color difference and aspect ratio.
- The first suggestion comes from a basic sharpness and exposure check, not from AI or face analysis.
- Photos with no match stay in their own group, with nothing suggested for removal.
- Previews of up to 1,600 px and file metadata are cached in IndexedDB. Picks and completed groups are restored after a reload.
- If browser storage fails, the app says so and keeps the folder usable for the current visit.
- **Use demo photos instead** restores the separate demo selection. Importing another folder replaces the cached one.
- Unsupported or damaged images are skipped and listed. HEIC and RAW depend on browser decoding, so they may need converting to JPG first. GIF previews use a still frame.
- Dates come from file modification times, not EXIF capture dates.

## AI comparison

### Setup

1. Run `cp .env.example .env.local`.
2. Set `OPENAI_API_KEY` in `.env.local`. Keep the key on the server. Never give it a `VITE_` prefix or put it in browser storage.
3. Restart `npm run dev`.

The default model is `gpt-5.6-terra`. Set `OPENAI_VISION_MODEL` to change it. The key and model must be available to your OpenAI API project, and usage needs available quota. References: [vision inputs](https://developers.openai.com/api/docs/guides/images-vision), [structured outputs](https://developers.openai.com/api/docs/guides/structured-outputs).

### What is sent

- Each photo in a similar group is sent as a re-encoded JPEG of up to 1,024 px, with an opaque ID. Original files, names and paths are not sent.
- The model is asked to consider focus, exposure, composition and visible portrait details such as open eyes and expression. It is told not to infer identity or sensitive traits.
- Single photos make no API request.
- For more than 12 photos, the server compares batches and then their winners. A group of more than 60 photos is not compared: it shows an error and keeps your current picks.
- Requests set `store: false`. This does not override OpenAI's data handling policies.

### Automatic queue

Automatic analysis is on by default. Clear the checkbox on Home before choosing a folder to import locally only.

- The queue runs one group at a time, continues across page navigation and saves each successful result immediately.
- The global pause button stops the queue, and the pause survives reloads. Resume compares only unfinished groups.
- An import interrupted by a reload resumes if analysis was still enabled. Groups that already succeeded are not sent again.
- Changing folders or returning to the demo cancels the queue.
- A failure in one group does not block the others. Authentication and quota errors stop the whole queue until you resume it.
- The queue does not retry automatically in a loop.
- Folders imported before this feature need one **Resume AI analysis** action or a fresh import to start.

### Results and picks

- The winner is identified by ID. Thumbnails stay in file name order, so the recommendation can be photo 2 or 3.
- An untouched automatic pick follows the AI winner. If you changed a group during background analysis, your selection takes priority.
- Manual reanalysis of a group keeps your existing favorites and adds the new suggestion.
- The explanation, confidence, winner and selections are saved locally. Close comparisons show low confidence.
- API errors, refusals, cancellation and missing configuration keep your existing picks.
- Labels: demo groups say **Demo pick**, local suggestions say **Suggested / Local pick**, and **Best shot / AI pick** appears on imported photos only after a successful model response.

### Access rules

The browser AI endpoints accept only requests addressed to `127.0.0.1`, `localhost` or `[::1]`. They reject a different `Origin` and any request marked `Sec-Fetch-Site: cross-site`. Other requests get a 403. The development and preview servers bind to `127.0.0.1`. These checks do not replace authentication and rate limiting, which a shared deployment would need.

## Moving extras to macOS Trash

This needs a macOS machine where `/usr/bin/trash` exists. The code checks for that file, not for an OS version. On other platforms, or when the local server is unavailable, **Set aside** saves your picks and leaves files alone.

### What moves

Only the unselected files in the confirmed group move to Trash. Selected files, other groups, non-images, skipped images and folders stay in place. You can restore moved files in Finder, and disk space is freed when Trash is emptied. The app never empties Trash.

### Folder access

- Access from **Choose folder** on Home is stored in the ignored `.pixora-local/folders.json` file (directory mode 700, file mode 600), which Vite's file server denies. It survives browser reloads and server restarts, and it has no expiry.
- The browser stores only a capability token with the cached folder, never a filesystem path.
- Cached imports without file fingerprints or a token show **Choose folder** once in the confirmation. The original folder is verified against the cached fingerprints and previews, and access is remembered in the same way. Group IDs, AI results, picks and progress are kept, and no AI requests are repeated.
- Changed or missing originals stop that upgrade without replacing the existing library. If the folder moves or local app storage is cleared, choose the folder again.

### Safety checks

- Before any move, the server verifies every kept and removed photo against its SHA-256 fingerprint.
- It checks that paths stay inside the approved folder, and it refuses symlinks, missing files, changed content and a different folder.
- Requests must pass the same loopback and same-origin check as the AI route. Deletion also needs a JSON request and a folder token.
- Automatic analysis pauses while the deletion confirmation is open and resumes after it closes. The confirmed selection is frozen, and a manual AI request for that group is cancelled.

### After a deletion

- Review opens the next unreviewed group, wrapping to earlier pending groups if needed. Home appears when the queue is finished.
- Removed photos are pruned from cached previews and groups, so resetting a review cannot bring them back.
- A partial failure reports what moved and leaves the rest of the group available.
- A pending operation ID is saved before files change, so a reload or lost response can recover the result from the running server without repeating the deletion.
- Operation results live only in server memory. If the server and browser both restart before recovery, you need to import the folder again.

The native picker uses [AppleScript Standard Additions](https://developer.apple.com/library/archive/documentation/AppleScript/Conceptual/AppleScriptLangGuide/reference/ASLR_cmds.html), through `/usr/bin/osascript`. `man trash` documents the Trash command.

## iPhone AI service

`npm run api:mobile` starts an optional AI-only service for the iPhone app. It has no folder endpoints.

- It binds to `127.0.0.1:5174` by default and refuses non-loopback HTTP, so binding elsewhere needs `PIXORA_TLS_CERT` and `PIXORA_TLS_KEY`.
- Every request needs a separate access token, stored in `.pixora-local/mobile-access-token` or supplied through `PIXORA_CLIENT_TOKEN`.
- Because the phone reaches it by network name, this service skips the loopback check and relies on the token. It still rejects a mismatched `Origin`.

See [`ios/README.md`](../../ios/README.md) for the iPhone setup.

## Automated tests

`npm run test:e2e` starts its own dev server on port 5199 and never reuses a running server. The Playwright project is `chromium-iphone-13-emulation`: Chromium with iPhone 13 metrics and user agent, not WebKit or Safari. Some tests resize to desktop or narrow widths.

- AI endpoints and native pickers are intercepted, and imports default to local-only. Queue tests opt in to automatic analysis and supply mocked model responses.
- Deletion tests use disposable temporary folders and a temporary Trash adapter. They check disk changes, retained files, cancellations, changed files, partial failures, reload recovery, path validation and duplicate requests.
- No user photos are used.

### Opt-in native tests

Both tests are tagged `@native` and skip unless you opt in on macOS. CI excludes them with `--grep-invert @native`.

Real system Trash, on one disposable file. The test moves the file back if it can read `~/.Trash`. Otherwise the file stays in Trash:

```sh
PIXORA_NATIVE_TRASH_TEST=1 npx playwright test tests/folder-deletion.spec.ts -g "native macOS adapter" --workers=1
```

Full live workflow, which needs a configured API key and makes two paid vision requests:

```sh
PIXORA_LIVE_WORKFLOW=1 npx playwright test tests/live-workflow.spec.ts --workers=1
```

The live test uses an isolated browser context and five uniquely named copies of the bundled sample photos. It opens the real system picker inside that fixture folder, and you select that folder when prompted. A guard refuses other folders before anything is imported or sent to AI. It then runs real AI, cancellation and confirmation checks, real Trash verification and exact byte comparisons on kept files. The fixture originals are removed afterward. The report and screenshots stay in `test-results/live-workflow/`.

## Screenshots

The images in `docs/screenshots/` were captured with Playwright from demo mode at 1440 x 900 and at iPhone 13 emulation size, using only the bundled sample photos.
