# Pixora — Photo Review

A local-first React application that groups similar photos and helps you choose what to keep, with a SwiftUI iPhone prototype.

| Desktop home | Photo review | Mobile review |
| --- | --- | --- |
| ![Home screen](docs/screenshots/desktop-home.png) | ![Review screen](docs/screenshots/desktop-review.png) | ![Mobile review](docs/screenshots/mobile-review.png) |

Screenshots show the bundled demo. It runs without an API key, makes no AI requests, and deletes no files.

## What it demonstrates

- Browser-side photo grouping with perceptual hashing, sharpness, and exposure checks.
- A server-side OpenAI integration with validated structured responses, cancellation, and error handling.
- A resumable analysis queue that preserves manual choices.
- Playwright tests for import, review, API errors, and file-handling checks, plus GitHub Actions CI.
- A native SwiftUI / PhotoKit prototype alongside the web interface.

**Stack:** React, TypeScript, Vite, Node.js, OpenAI Responses API, IndexedDB, Playwright, SwiftUI.

## Run locally

```sh
npm ci
npm run dev
```

Open `http://127.0.0.1:5173` and choose the demo. To configure the optional AI integration, follow the [setup and architecture notes](docs/overview.md#run).

## Checks

```sh
npx playwright install chromium
npm run lint
npm run build
npm run test:e2e
```

CI runs the mocked suite in Chromium; native macOS operations and live AI are not covered there.

## Status and limits

This is a local prototype. Successful live OpenAI photo comparison remains **unverified**: the latest credential check returned an expired-key error. See the [live-check record](docs/live-ai-check.md).

Folder imports analyze automatically with AI when configured; disable that option before import to stay local. Live AI sends resized previews to OpenAI. Confirmed file removal is supported only through the local macOS Trash bridge. Static hosting has no AI or native-folder endpoints.

Read the [privacy details, setup, platform limits, and AI-assisted development note](docs/overview.md), [technical details](docs/details.md), and [iPhone prototype guide](ios/README.md).
