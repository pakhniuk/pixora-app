# TestFlight checklist

Steps from a green branch to external testers. Items marked **Owner** need the owner's Apple account; the rest is in the repository. See `docs/beta-qa-roadmap.md` for the QA findings this release closes.

## 1. Accounts and records (Owner)

- [ ] Apple Developer Program membership is active. Note the team ID (developer.apple.com › Membership).
- [ ] The App ID `com.pixoraapp.pixora` exists for that team (Xcode creates it on the first archive with automatic signing).
- [ ] App Store Connect › Apps › New App: platform iOS, name Pixora, primary language English, bundle ID `com.pixoraapp.pixora`, SKU of your choice.
- [ ] Xcode › Settings › Accounts is signed in with the account that owns the team, so the archive script can upload.

## 2. Privacy (Owner, with the text in the repository)

- [x] `docs/privacy-policy.md` is published on GitHub Pages at https://pakhniuk.github.io/pixora-app/privacy/ (the `gh-pages` branch holds only that page). After changing the policy, update the page on that branch and the effective date.
- [ ] App Store Connect › App Privacy, matching `ios/Pixora/PrivacyInfo.xcprivacy`:
  - Data collected: **Product Interaction** and **Device ID**, both for **Analytics**, **not linked** to the person, **no tracking**.
  - Everything else: not collected. Photos are processed on the device only.
- [ ] App Store Connect › App Information › Privacy Policy URL: the published address.

## 3. Build and upload

```sh
# From a clean checkout of the branch that passed CI
DEVELOPMENT_TEAM=<team ID> scripts/archive-testflight.sh
```

- The build number is the UTC time (`202612061900`), so every upload is new. The version stays `0.1.0` (`MARKETING_VERSION` in `scripts/generate-ios-project.py`).
- `UPLOAD=0` exports the `.ipa` into `ios/build-archive/` without uploading, to check signing first.
- [ ] After the upload, App Store Connect › TestFlight shows the build as Processing, then Ready to Submit (about 10–30 minutes). Answer the export compliance question if asked: the app uses no non-exempt encryption (`ITSAppUsesNonExemptEncryption = NO` is already set).

## 4. Before inviting anyone

Release build on a dedicated test library (sample photos only), installed from TestFlight:

- [ ] Settings shows Privacy Policy, and it opens the published page.
- [ ] Settings › the version line reads "Pixora 0.1.0 beta". No AI server section, no calibration unless the version line is tapped seven times (developer tools stay on that device only and send nothing).
- [ ] Full access: scan, keep suggested, Delete, confirm in the iOS dialog, check Recently Deleted.
- [ ] Cancel the iOS dialog: nothing is deleted, the group stays in Ready to clear.
- [ ] Delete while a scan runs: the button is disabled with "Delete waits until Pixora finishes sorting your photos".
- [ ] Limited access: scan selected photos; Manage selected photos adds more.
- [ ] Usage numbers: answer No, check Settings shows it off.
- [ ] Send feedback opens TestFlight's feedback.

Launch arguments such as `--ui-test-usage-offer` remain in the Release binary, but only Xcode and `devicectl` can pass them; testers cannot.

## 5. TestFlight test information (Owner)

- **Beta App Description:** Pixora finds similar photos on your iPhone, suggests the best one in each group and deletes the rest after you confirm. It also gathers screenshots, large videos and blurry or dark photos. Everything happens on your iPhone; photos never leave it.
- **What to Test:**
  1. Scan your library (or try the demo from Settings › Demo).
  2. Open Similar photos, keep the suggestion in a few groups, and open Compare for one to choose yourself.
  3. Open Ready to clear, check the photos, tap one you want to keep, then Delete. iOS asks before anything is deleted; deleted photos stay in Recently Deleted for 30 days.
  4. Try a clean-up section: Screenshots, Large videos or Blurry and dark photos.
  Tell us anything that was confusing or slow: take a screenshot and tap Share Beta Feedback, or use Settings › Send feedback.
- **Feedback email:** an address you read.
- **Contact for App Review:** name, phone and email; no sign-in is needed, so no demo account.
- **Notes for App Review:** Pixora needs Photos access. Without photos, Settings › Demo › Use demo photos shows the whole flow on bundled images; deleting demo photos changes nothing.

## 6. Groups

- [ ] Internal testing: add yourself, install from TestFlight and run section 4 again on the uploaded build.
- [ ] External testing: create a group, add the build. The first external build goes to TestFlight App Review (usually within a day). Invite a small group first and widen it after the photo-safety and accessibility checks pass on their devices.
