# Changelog

What each phase shipped. The plan is in [docs/product-plan.md](docs/product-plan.md), the reasons in [docs/decisions.md](docs/decisions.md).

## Unreleased

- To review lists the groups with the most photos to clear first (favorites and edited photos do not count), the larger size breaking ties, so a few decisions free the most. Compare moves to the next group in the same order, and Keep all suggestions queues them that way. Saved data is unchanged.
- A scan screen worth watching. While Pixora reads the library, pastel tiles (lilac, mint, peach and sky) appear one by one across a dark card, lines reach out between tiles of the same family, and the tiles gather into four rings the way groups will be, then let go and start again; it shows no real photos and moves smoothly, since it follows the clock rather than scan events. Below, a large count ("1,240 of 7,057 photos") over a progress bar with the percentage. The count covers the whole library and only grows: photos read in an earlier scan count from the start, and photos waiting for iCloud count once downloaded, instead of a second count from zero. It moves in round steps (by 10 for photos on the iPhone, by 2 while downloading from iCloud) at most once a second, rolling its digits, instead of changing with every photo. Pause carries a pause icon. With Reduce Motion the picture holds still on the formed groups. `--ui-test-scanning` holds the screen for UI tests and the accessibility audit.
- To review and Done are a segmented control: the selected list is a dark pill that slides across a grey track, with its count beside the title, instead of underlined text that read as a second line beside the progress bar. The offers to help the beta and to hear about new similar photos are small coloured cards (lilac and pale blue) with one short sentence and two small actions; Settings keeps the full explanation.
- Onboarding pages fit the screen whole: on a shorter iPhone the photo gets smaller instead of the last lines being cut off above the dots. Compare's strip of thumbnails reports its visible frame to VoiceOver and opens centred on the suggested photo without sliding there.

- Tapping a group's photos on Home opens Compare, as the Compare button does. Photos are no longer set aside from the list; choosing happens in Compare.
- A photo whose preview cannot be read shows a quiet tile with a sharp outline icon, instead of a small system image stretched until it blurred.
- "N photos left" under Continue scan is larger and dark enough to read.
- One icon style. Every icon is an outline SF Symbol at regular weight, whatever the weight of the text beside it (`StudioLabelStyle`); a filled glyph only marks a state. Corner marks on photos share one badge (`studioBadge`), rows share one light chevron, and each idea has one icon: photos `photo.on.rectangle`, compare `square.on.square`, warnings `exclamationmark.triangle`, Continue scan `play`.

- The demo says so. While the sample photos are on screen, Home opens with a "Demo photos" card ("Try every step here. Nothing touches your photo library.") and one main button, Use my photos, in place of the scan button; it asks for Photos access and replaces the demo with the person's own groups. Clean up stays below it. In Settings, Use demo photos becomes Leave demo while the demo is on.

- Clearer Home and Ready to clear. Scan again is now Check new photos, since it only reads photos that are new or edited since the last scan; it stays grey beside Clean up (New photos when large text leaves no room). The tray in the header always shows how many photos wait. Ready to clear shows only the photos that will be deleted, as equal squares, with "N to clear · keeping M" under each group; the kept photos are no longer repeated there.

- Onboarding: the dots sit right above the button at the bottom edge, and a page taller than the screen scrolls, its last lines fading out above the dots instead of running under them. On the last page the same button becomes Choose Photos and rises smoothly as the demo and Not now links slide in. The second page shows a cat, like the other two.

- Even photo strips. On Home every group shows its photos as equal squares, four to the width: a smaller group leaves grey space on the right, a larger one scrolls sideways. In Compare the strip works like the one in Photos: equal square thumbnails run edge to edge, the current photo sits in the centre, and sliding the strip snaps from photo to photo and switches the large photo; tapping a thumbnail brings it to the centre.

- Compare keeps by tap. The large photo fills its whole frame, so the buttons sit on the photo instead of a dark band beside it; zoom still shows it uncropped. Tapping the photo marks it Keep or clears the mark, and a small circle in the corner shows which, as selection does in Photos; the large "Mark to keep" button is gone. VoiceOver still reaches the mark as the Keep button.

- One way to delete. Every Delete starts in Ready to clear, with the photos in view: Home shows one line, "N photos to clear" and a Review button, and the header tray opens the same screen. Its bottom bar holds the one red Delete button, the space it frees and where deleted photos go; the iOS confirmation follows, and Pixora's own "Delete?" alert and the "See what will be cleared" link are gone. Home is quieter: "Continue scan" fits on one line with the count of photos left below it, the "Similar photos" heading, the repeated review count, the group chevron and the footer are gone, the list hint shows only until the first decision, and Keep all suggestions moved below the groups. See [docs/home-ux-review.md](docs/home-ux-review.md).

- Clearer buttons on Home. A paused scan's Continue scan is dark, so the next step stands out from the grey ones. The To review and Done tabs use the Studio palette instead of the system grey. Group cards show Keep suggested and Compare (now with an icon) at equal width; the count of photos to clear moved to VoiceOver. Keep suggested is sage, the one soft accent colour, so the suggested action stands out from Compare without another black button.

- The Ready to clear line on Home is one pale yellow button, "N photos to clear · Review ›", noticeable without looking like a warning.

- Home moves. Keep suggested flies the extra photos into the tray while the card folds away; counts roll instead of jumping; the Ready to clear line arrives with a spring; a set-aside photo shrinks, turns grey and gets a bin mark; the To review and Done tabs are light text with a bar that slides between them. Reduce Motion turns all of it off. Home is also more compact: no cover beside each group name, up to four photos share the strip's full width, and once a group is decided a thin bar shows "2 of 5 groups". While the Ready to clear line is on screen, the tray drops its number (VoiceOver still hears it).

- Groups are named by when they were taken: "Today, 14:32", "Yesterday, 9:10", "Sat, 30 Nov", "12 Mar 2024", with the region's clock and the app's English names. "Similar photos 3" said nothing about the moment. Demo and clean-up names stay.

- Usage numbers for the beta, only with consent. Builds with a TelemetryDeck app ID (`TELEMETRYDECK_APP_ID`) ask once on Home, and Settings → Beta changes the answer. Pixora then sends one signal, `Pixora.daily`, when it is first opened each day, plus one right after each finished scan or deletion. Its only parameters are the number of finished scans and of deleted photos. Never photos, names, Photos identifiers or places. Without an app ID nothing is offered or sent.

- New similar photos, noticed on their own. With the setting on, Pixora checks for new photos in the background (a `BGProcessingTask` that iOS runs while the iPhone charges), reads only photos stored on the iPhone, and sends one quiet notification such as "47 new similar photos" once at least 5 have added up, at most once a day. Opening Pixora clears it. Home offers the setting once, after the first Delete; Settings → Notifications changes it. The check never runs before a first scan, during a scan or while a deletion needs verifying, keeps decided groups as they are and deletes nothing. Developer tools can run it at once.

- Feedback on decisions: a light haptic when a photo is set aside or marked Keep, a success haptic when photos reach Ready to clear, and the tray icon bounces (not with Reduce Motion). Onboarding describes the list flow and Ready to clear.

- Consistency pass. Each screen has one main button: Keep suggested and Compare on group cards, Try the demo and Scan again on Home are secondary; scanning leads only before the first scan. Home lists To review and Done; decided groups are in Ready to clear only. The suggested photo is outlined in each group's strip. Headings and empty states drop the trailing full stop. Sheets close with Done.

- One way through similar groups. Home is the group list: tap a photo to set it aside, Keep suggested decides the group in one tap, and Compare (or tapping the group) opens one large photo with a strip to drag across and a Keep mark on the photo. Save, or a swipe up, sends the unmarked and set-aside photos to Ready to clear and opens the next group; after the last one, the list returns. Swipe mode, the separate review screen, "Previous" and the large photo at the top of Home are removed. Scan and Clean up sit at the top of Home. The bin is called Ready to clear everywhere; its count sits beside the tray icon. Red is used only for Delete: Clear in Clean up and its selection marks are black. Scanning no longer shows a sample photo.

- The Queue icon shows the number of photos waiting to be cleared, in black rather than red: red is kept for the final Delete. Debug builds offer a list review preview in Settings: in the group list, tapping a photo sets it aside; Compare then shows one large photo with a strip to drag across, a Keep mark on the photo, and Save (or a swipe up) sends the unmarked and set-aside photos to Ready to clear.

- Aligned the iOS screens with the reviewed Studio prototype. Home has compact group cards and opens Compare directly. A denied Photos permission shows a path to iPhone Settings. Cleanup offers a full-screen preview with selection and keep actions. Onboarding, review, zoom, queue states, the deletion summary, Settings, and calibration share the Studio controls and typography.

- Pixora Studio redesign for iOS: a warm monochrome library, studio portrait demo, dark group review with a filmstrip and persistent comparison, and direct access to cleanup and the deletion queue. Onboarding, scanning, swipe review and the deletion summary use the same visual system. Settings uses Studio rows with a dedicated similarity screen. The app icon and wordmark use a small dot on the text baseline.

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
