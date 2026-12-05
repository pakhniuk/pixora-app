# Changelog

What each phase shipped. The plan is in [docs/product-plan.md](docs/product-plan.md), the reasons in [docs/decisions.md](docs/decisions.md).

## Unreleased

- Repository refactor, no behaviour change: the web prototype moved to `web/`; the README is about the iOS app; the product document is split into the plan, [decisions](docs/decisions.md), phase 0 results and this changelog; `LibraryStore` is split by area; Swift code is formatted with `swift format`; CI runs the iOS unit tests and format check.

## Phase 1: closed beta, without AI (03–04.12.2026)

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
- Deletion through "Delete" and the "Don't Allow" refusal were checked in phase 0 ([results](docs/phase-0-results.md)). **iCloud sync verified on 04.12.2026:** photos deleted in Pixora disappear from the library on other devices and appear there in Recently Deleted after about 5 minutes. This is the normal iCloud sync delay, not Pixora: on the iPhone itself photos go to Recently Deleted at once.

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
