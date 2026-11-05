# Pixora

A local-first AI photo review web app, plus a SwiftUI iPhone prototype.

Pixora groups similar photos, suggests the best shot in each group, and lets you decide what to keep. Nothing is removed until you confirm it.

| Desktop home                                      | Desktop review                                        | Mobile review                                        |
| ------------------------------------------------- | ----------------------------------------------------- | ---------------------------------------------------- |
| ![Home screen](docs/screenshots/desktop-home.png) | ![Review screen](docs/screenshots/desktop-review.png) | ![Mobile review](docs/screenshots/mobile-review.png) |

The screenshots show demo mode with the bundled sample photos.

## What it does

- **Demo mode:** try the full review flow on bundled photos. It runs no AI and deletes no files.
- **Folder import:** choose a folder, including subfolders. Similar photos are grouped in the browser, and each group gets a basic local sharpness and exposure suggestion.
- **AI comparison (optional):** OpenAI compares resized previews in each similar group, one group at a time. You can pause and resume, and your manual picks take priority.
- **Confirmed deletion (macOS only):** on the local app, the extras you confirm move to macOS Trash after their contents are verified. On other platforms, Pixora saves your picks and leaves the files alone.
- **iPhone prototype:** a native app that uses Photos access and the same AI endpoints. See [`ios/README.md`](ios/README.md).

## AI-assisted development

Developed with assistance from Claude Code. Commit co-author trailers identify AI-assisted work; they do not measure the share of code written by a person or an AI tool.

## Stack

- React 19, React Router 7, TypeScript and Vite 7
- Node middleware for the AI and folder endpoints
- OpenAI Responses API, with `gpt-5.6-terra` as the default model
- IndexedDB and `localStorage` for browser storage
- Playwright, ESLint and Prettier
- SwiftUI and PhotoKit for the iPhone prototype

## Architecture

| Part                                       | Role                                                                                        |
| ------------------------------------------ | ------------------------------------------------------------------------------------------- |
| `src/`                                     | Browser app: screens, grouping, local storage and the AI queue                              |
| `server/ai.ts`                             | Holds the API key and calls OpenAI. Accepts only same-origin requests to a loopback address |
| `server/folders.ts`                        | macOS folder picker and Trash bridge, with the same loopback check                          |
| `server/mobile.ts`, `server/mobile-api.ts` | Optional AI-only service for the iPhone app, protected by its own access token              |
| `ios/`                                     | SwiftUI iPhone prototype                                                                    |

The AI and folder endpoints run as Vite middleware, under `npm run dev` and `npm run preview`. A static deployment does not have them.

More detail is in [`docs/details.md`](docs/details.md).

## Run

```sh
npm ci
npm run dev
```

Open `http://127.0.0.1:5173`. The demo works without any configuration.

To turn on AI, run `cp .env.example .env.local`, set `OPENAI_API_KEY` in `.env.local`, and restart the server. Set `OPENAI_VISION_MODEL` to use a different model. API usage is billed to your OpenAI account.

## Test

```sh
npx playwright install chromium
npm run lint
npm run build
npm run test:e2e
```

Tests start their own server on port 5199, mock AI and the native folder picker, and use disposable folders. Two tagged `@native` tests skip themselves unless you opt in, because they use the real system Trash, and one also uses the native picker and paid AI requests. See [Opt-in native tests](docs/details.md#opt-in-native-tests).

CI runs lint, build and the Playwright suite without the `@native` tests, on Ubuntu with Node LTS.

## Privacy

- Original photos, file names and paths are not sent to OpenAI.
- **Automatic AI analysis is on by default** for folder imports. Clear **Automatically analyze with AI** on the Home screen before choosing a folder to stay local.
- When AI runs, re-encoded JPEG previews of up to 1,024 px are sent to OpenAI. Requests set `store: false`, which does not override OpenAI's own data handling policies.
- Previews of up to 1,600 px, file metadata and your picks are cached in this browser.
- On macOS, folder access is remembered in the ignored `.pixora-local/folders.json` file. Access granted by **Choose folder** on Home does not expire.
- The page loads the DM Sans font from Google Fonts, so Google receives a request from your browser, including in demo mode.

## Known limits

- **Live OpenAI behavior is not covered by automated tests.** The test suite mocks every AI response. A live request on November 5, 2026 reached OpenAI but was rejected for API credentials or model access, so a successful live comparison remains unverified. See [`docs/live-ai-check.md`](docs/live-ai-check.md).
- Automated tests run only in Chromium with iPhone 13 emulation and some desktop-sized checks. Safari, WebKit and Firefox are not tested.
- The two `@native` tests do not run in CI, so the real macOS picker and Trash are not covered there.
- Moving files to Trash needs macOS with `/usr/bin/trash`.
- HEIC and RAW support depends on what the browser can decode. Skipped files are listed.
- AI comparison handles up to 60 photos per group.
- Grouping is deliberately conservative and misses some changes in pose or angle.
- The web app and iPhone app do not sync review state.
- The iPhone app is a development build. See [`ios/README.md`](ios/README.md) for its limits.
- This is a local prototype. Add authentication and rate limits before exposing the paid AI API to anyone else.

Sample photo sources are in [`public/photos/credits.md`](public/photos/credits.md).
