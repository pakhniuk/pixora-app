# Pixora for iPhone

A native SwiftUI iPhone app targeting iOS 17+, sharing the browser app's server-side AI contract. This is a development build; App Store distribution and a hosted backend are not configured.

## Run in the simulator

1. Start the web development server from the repository root: `npm run dev`.
2. Open `ios/Pixora.xcodeproj` in Xcode, select the **Pixora** scheme and an iPhone simulator, then Run.
3. Try the demo, or use **Choose Photos** and grant the Photos access you prefer.
4. The simulator defaults to `http://localhost:5173` for AI. The OpenAI key stays in the Mac's `.env.local`.

Recreate the dependency-free Xcode project after adding Swift files with `python3 scripts/generate-ios-project.py`. The generated project and shared scheme are checked in, so no generator installation is needed.

## Run on an iPhone

Select your Apple development team under Signing & Capabilities, choose your own bundle identifier, select your connected iPhone, and Run. The simulator's localhost address points to the phone itself on a physical device, so configure a reachable **HTTPS AI server** and its **server access token** in Pixora Settings. The token is a separate application credential stored in Keychain; never paste an OpenAI key into the iPhone app.

The optional companion service provides only the AI endpoints, never the Mac's folder bridge:

```sh
npm run api:mobile
```

By default this binds to `127.0.0.1:5174`. A private random application token is created in `.pixora-local/mobile-access-token`; it is not printed in logs. Set `PIXORA_CLIENT_TOKEN` to provide your own token of at least 24 characters. Both status and comparison endpoints require `Authorization: Bearer <server-access-token>`.

To serve a physical phone, deploy this service behind HTTPS with a certificate trusted by the device, or set `PIXORA_MOBILE_HOST`, `PIXORA_TLS_CERT` and `PIXORA_TLS_KEY`. The service refuses non-loopback HTTP. `PIXORA_MOBILE_PORT` defaults to 5174. All OpenAI settings remain server-side. Public deployment still needs operational rate limits, account management and a privacy policy before distribution.

## Implemented behavior

- Native Home, review, comparison, filmstrip, multiple keep selections, settings, and explicit confirmation screens in the same cream/sage visual style.
- PhotoKit read/write authorization, including limited access and a link to manage selected photos. The first scan covers the **most recent 1,000 accessible images**, explicitly disclosed on Home. It is not a whole-library scanner yet, and there is no album picker in this version.
- Sequential preview downloads, local perceptual-hash/color/aspect grouping within a 10-minute capture window, a local sharpness suggestion, and on-device preview caching. iCloud originals may require a network connection. Unsupported/unavailable photos are skipped.
- Automatic sequential AI comparison through `/api/ai/best-shot`. Only resized JPEGs and opaque IDs leave the phone. Successful recommendations persist; manual picks take priority; cancellation and failures keep picks intact. Analysis pauses in the background and during deletion review; resume from Home when ready.
- Persistent groups, picks and completed reviews in the app's protected Application Support directory. Demo recommendations are labelled as demo picks, not live model results.
- Explicit app confirmation followed by Apple's Photos deletion confirmation. Every asset is revalidated before the atomic PhotoKit deletion transaction. Cancellation/failure keeps the group open. Successful deletion prunes previews and advances to the next pending group. Recovery uses a saved pending-operation journal; ambiguous permission states require a new authorized scan.
- Demo mode never accesses or deletes real Photos assets. Deletion works through Apple Photos, not the Mac Trash bridge. Deleted real assets follow Photos' Recently Deleted recovery behavior.

## Validation and limits

Simulator UI tests exercise preview/keep independence, cancel/confirm, automatic next-group navigation, keeping zero prevention, and settings, using bundled demo images only. They do **not** authorize, upload, or delete personal photos. The native target builds with the installed Xcode; real-device limited permissions, iCloud downloads, system deletion prompts, and AI connectivity should be verified with disposable photos on your device before daily use. No real iOS Photos deletion or App Store release is claimed by the demo tests.

```sh
xcodebuild -project ios/Pixora.xcodeproj -scheme Pixora \
  -destination 'platform=iOS Simulator,name=iPhone 16e' \
  -derivedDataPath ios/build CODE_SIGNING_ALLOWED=NO test
```

The native app does not currently sync review state with the browser. They share the AI backend and interaction model; each version keeps its own local library. Demo sample photo credits are in `../public/photos/credits.md`.

Apple references: [PhotoKit](https://developer.apple.com/documentation/photos/phphotolibrary), [Photos change requests](https://developer.apple.com/documentation/photos/phassetchangerequest).
