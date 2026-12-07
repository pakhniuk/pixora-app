# Pixora

An iPhone app that finds similar photos, suggests the best one in each group and clears the rest, plus clean-up sections for screenshots, large videos and blurry or dark photos. Everything runs on the phone; nothing is deleted until you confirm in the iOS prompt.

**Status:** phase 1, a closed beta without AI. Features are done and checked on a real iPhone; TestFlight waits on the Apple Developer Program and a Privacy Policy. See the [CHANGELOG](CHANGELOG.md).

## Screenshots

Home and Compare in the [Pixora Studio beta](https://github.com/pakhniuk/pixora-app/tree/phase-1-beta), shown with the app's demo photos.

<p>
  <img src="docs/screenshots/home.png" alt="Pixora Home in demo mode, showing photo groups and cleanup categories" width="250" />
  <img src="docs/screenshots/compare.png" alt="Pixora Compare screen with a cat photo and a filmstrip of similar shots" width="250" />
</p>

## How it works

1. Pixora scans the library on the phone (Vision feature prints and quality signals) and groups similar shots. A large iCloud library can be paused and continued.
2. Each group gets a suggested best shot. "Keep this one" keeps it and queues the rest; the comparison screen and swipe mode are there when the choice matters.
3. Nothing is deleted while you decide. Queued photos wait in "Ready to clear" on Home, and one tap on Delete removes them through a single iOS confirmation. They go to Recently Deleted.
4. Favorites and edited photos are always kept, and every photo is checked again right before deletion.

## Repository

| Path | What it is |
|---|---|
| [`ios/`](ios/README.md) | The product: SwiftUI app for iOS 18+, unit and UI tests |
| [`docs/`](docs/product-plan.md) | [Product plan](docs/product-plan.md), [decisions](docs/decisions.md), [phase 0 results](docs/phase-0-results.md) |
| `scripts/` | Xcode project generator, calibration analysis, AI pair test |
| [`web/`](web/README.md) | The earlier React prototype and the AI server, kept as a demo; not developed further |
| [`AGENTS.md`](AGENTS.md) | Context and rules for coding agents and contributors |

## Build and test

Requires Xcode 26 and an iOS 18+ simulator or iPhone.

```sh
open ios/Pixora.xcodeproj
```

```sh
xcodebuild -project ios/Pixora.xcodeproj -scheme Pixora \
  -destination 'platform=iOS Simulator,name=iPhone 16e' -derivedDataPath ios/build \
  CODE_SIGNING_ALLOWED=NO test
```

Format Swift code with `xcrun swift format --in-place --recursive ios/Pixora ios/PixoraTests ios/PixoraUITests`. CI checks formatting and runs the unit tests for changes under `ios/`, and runs the web checks for changes under `web/`.

Details, limits and what was checked by hand on a device are in [`ios/README.md`](ios/README.md).

## Privacy

In phase 1 photos never leave the phone. AI comparison returns in v1.1 only with explicit consent, and will never receive originals or location data.
