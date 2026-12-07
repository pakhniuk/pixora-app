# Changelog

What each phase shipped. The plan is in [docs/product-plan.md](docs/product-plan.md), the reasons in [docs/decisions.md](docs/decisions.md).

## Unreleased

- The Similar photos row on Home spins while a scan or regroup sorts photos, or while its groups have no size yet, instead of showing "Measuring…" or an early "All sorted"; with no groups yet it says "Finding similar photos…".
- A new app icon and logo: the icon is a P made of photo tiles, like the scan grid, with the first tile darker as the kept photo; the logo on Home, in Settings and in onboarding spells PIXORA in the same tiles. `scripts/make-app-icon.swift` draws the icon.
- Home, Similar photos and the scan screen, as asked after the first look on the phone: "You can free" is the black head of the Library card, and Similar photos is a row under it, like Screenshots ("3 groups to review", space to clear). Similar photos lost its progress bar; "1 of 3 groups" stays as text. The header button for Ready to clear is a bin, shows its count beside it and turns soft yellow once anything waits there. The Ready to clear banner is a soft yellow card with a trash icon, the space it frees and a plain Review link. The scan animation has no frame and runs edge to edge, with other photos (leaves, a car, a building) among the similar ones.
- TestFlight preparation: the build number and version come from build settings (`CURRENT_PROJECT_VERSION`, `MARKETING_VERSION`), and `scripts/archive-testflight.sh` archives and uploads with a timestamp build number. Settings shows Privacy Policy once `PRIVACY_POLICY_URL` is set; the policy text is in `docs/privacy-policy.md` and is published from the `gh-pages` branch at https://pakhniuk.github.io/pixora-app/privacy/, which the archive script uses by default. The app's privacy manifest now also declares the hashed device ID TelemetryDeck sends. `docs/testflight-checklist.md` lists the owner's steps, the checks before inviting testers and the TestFlight test information.
- Fixes from the first-beta QA review (`docs/beta-qa-roadmap.md`):
  - Delete waits while a scan or a regroup runs ("Delete waits until Pixora finishes sorting your photos"), since both replace the groups it deletes from. A scan never clears an unverified deletion: with full access it settles it from what Photos confirms before grouping; with limited access it stops and says so. Review choices, clean-up picks and size updates wait while a deletion is being verified.
  - With limited access an interrupted deletion cannot be checked, since a hidden photo looks like a deleted one. Ready to clear says so and offers Put back for review: nothing is deleted or counted, and the earlier choice is offered again.
  - A deletion settled after the app closed is counted once in the cleared totals and gets the usual summary.
  - Sizes are estimated from each file's format, pixel size and length instead of a private PhotoKit key (App Review requires public APIs). Nothing is downloaded or read to estimate them. Group cards say "Frees about".
  - Saying No to usage numbers stops the TelemetryDeck SDK at once and deletes the signals it kept for later; every launch without sharing deletes them too.
  - Changing the similarity level twice quickly applies only the latest choice, and a choice made in review while grouping runs is kept.
  - Pause stops photos in flight at once instead of waiting for a slow iCloud download. Listing the library at the start of a scan runs off the main thread, and the scan time includes grouping.
  - Keep all suggestions changes all groups in one update instead of one per group.
  - Zoom keeps only the shown photo and its neighbours in memory, says when a photo could not be loaded with Try again instead of spinning forever, offers Next and Previous to VoiceOver, and Compare opens on the photo Zoom showed last.
  - Videos play in Ready to clear before they are deleted. Each item there has its own VoiceOver label ("Video 3 of 5 to clear, 12 Mar 2026, 1 minute, 15 seconds"), and Delete says videos or items when the queue holds them. Clear in clean-up sections tells VoiceOver that nothing is deleted yet. The progress bar, Zoom and Compare's strip respect Reduce Motion.
  - The 500-item batch limit can be read off the main actor, which removes a Swift 6 warning in the PhotoKit check.
- The suggested photo comes first: on each group card, in Compare's strip and in Zoom, followed by the others in the order they were taken. Compare opens on the first photo.
- Largest text sizes: Home no longer runs wider than the screen when a scan is paused (Continue scan wraps), and the Pixora logo shrinks instead of breaking. In clean-up sections the selection marks keep their size on small tiles, the empty bar under the grid is gone (the note above says the same), and Previous / Next stack. In Ready to clear the note about Recently Deleted moves from the Delete bar into the list, so the bar no longer covers the photos. The clean-up note uses words only, since VoiceOver read its symbol as "Enter Full Screen".
- Timing marks for Instruments (Points of Interest): opening Similar photos and Compare, each screen appearing, and each preview and thumbnail read from Photos, so transitions can be measured on the iPhone with a Release build. They record nothing about the photos and stay on the device.
- Ready to clear: tapping a photo opens it at full size, with the rest of its group a swipe away, and Keep this photo takes just that one out of the queue. A similar group counts as done once nothing is left to clear; a clean-up photo is kept as in its section. Nothing changes while a deletion is being verified.
- Clean-up sections: every item has a button in its corner that shows it larger without selecting it, and the preview steps through the section with Previous and Next. Preview selected walks through all selected items ("Preview 3 selected"). Select to clear and Don't clear in the preview leave it open for the next item. Videos play in the preview, downloading from iCloud with "Loading video…" and a Try again if that fails. Blurry and dark photos start unselected and say why each is suggested ("Very blurry", "Very dark", "Blurry and dark").
- Similar photos lists 30 groups at a time and ends with "Show 5 more of 35" (up to 30 more per tap), so a later group can be reached without deciding every group before it.
- Compare: the large photo carries words for its state, so a checkmark never stands alone: "Suggested" at the top, and "Kept", "To clear" or "Favorite · always kept" / "Edited · always kept" at the bottom. Leaving a group and coming back returns to the photo last looked at, and a group where the person cleared every mark stays that way instead of marking the suggestion again. Only Save saves: the swipe up that saved a group and opened the next one is gone, since it could queue a group by accident. The Ready to clear row in Similar photos stacks at the largest text sizes instead of breaking words.
- Similar photos: each card says what Keep suggested does ("4 photos · 3 to clear · 12 MB") and fades the photos it would clear. Keep all suggestions shows how many photos it moves and is sage, like each card's Keep suggested, instead of the screen's black main button. Compare opens on the suggested photo even when a Favorite comes before it.
- Deletion never asks Photos about more than 500 items at once. A decided group or clean-up pick with more extras goes in parts of 500; the rest stays in Ready to clear, decided, for the next Delete, and a recovered journal entry for a part leaves the rest waiting too. Ready to clear shows what this Delete frees, not the whole queue, and how many items stay for the next one.
- Home numbers explain themselves: a total that leaves out an unsized part says "Estimate so far"; space already deleted reads "removed with Pixora", since it returns only once Recently Deleted empties; the scanned count names videos apart from photos.
- Under the Library title, the last scan's result stays across launches ("Checked 2 hours ago · nothing new", with items that could not be read). With Photos access off and no review yet, Try the demo sits under Open iPhone Settings.
- Faster screen changes on large libraries. The review lists, the clean-up sections and Home's totals are worked out once per change instead of on every redraw: 50 redraws of Home on 9,000 photos and 1,200 groups went from 1.9 s to 0.03 s in the simulator. The review order works out each group's sort keys once.
- The "You can free" total rolls up from a tenth of its value when Home shows it, and to each new value after that. After a Delete, the summary opens with a sage tick that bounces in, the size in large type rolling up, and one success tap; the demo gets no tap. VoiceOver hears the final numbers; Reduce Motion shows them at once.
- Home header: "Library" and the photo count stand alone. A paused scan gets its own row under them, with what is left, the advice and Continue scan together; "freed so far" moved under "You can free", next to the space still to clear.
- Scan screen: one status line. The label under the animation ("Scanning tiles", "Grouping matches") is gone, so only the stage under the counter tells what is happening; the card sits in the middle of the screen instead of at the top.
- Home: a missing size reads "Measuring…", "Size unknown" or "Nothing to clear" instead of a dash, in smaller type than a number. Sizes in the section rows use the regular font with even digits, and the "photos left" note keeps the count in ink with the advice muted.
- The scan animation loops for as long as the scan runs: each round shows the photos being read, grouped and the best shot checked, holds for a moment and fades into the next, so a long scan never looks frozen. When the scan ends, the round in progress plays out and the checked tiles stay. Reduce Motion still shows one still picture.
- The scan screen uses a compact monochrome grid. The approved sample sequence plays in the main loader: a scanning line crosses the tiles, outlines show the matches, and a checkmark selects one tile in each group. The checked tiles stay visible until Library opens, even when a successful rescan completes quickly. Photo counts, iCloud progress and Pause still follow the scan.

- Ready for TestFlight uploads: a privacy manifest (`PrivacyInfo.xcprivacy`: UserDefaults read for the app's own settings; product interaction collected for analytics, not linked to the person, no tracking), `ITSAppUsesNonExemptEncryption = NO`, and the bundle ID `com.pixoraapp.pixora` (tests `.uitests` and `.unittests`). The first beta is free, with no paywall or limits.
- The "Suggested" label in Compare sits on an opaque capsule, so it stays readable over bright photos and while Compare fades in.
- Home shows what deletions have freed so far ("1.2 GB freed so far", in sage under the title) once anything real was deleted. Compare fades in from the list and back, instead of a cut from the light library to the dark screen.
- Layouts that switched with `ViewThatFits` (the Library header, the similar figures, onboarding pages) now switch on the text size, and onboarding sizes its photo from the screen height and text size, scrolling only when needed. Apple's accessibility audit read the swapped views as text that cannot grow. In the bar of Similar photos the tray shows no number, since iOS caps text there and the Ready to clear line below already shows it.
- Home says how much space the person can free in all ("You can free ≈ 5.2 GB") at the top of the Library card, and under it what the sizes mean: they are of the originals, so some may be in iCloud, and deleted photos free their space only after 30 days in Recently Deleted or once it is emptied. While sizes are still being read, the card says "Measuring…" instead of a dash.
- Keep all suggestions opens Ready to clear right after it, with Delete in reach, so deciding everything and deleting are one flow; nothing is deleted until Delete there and the iOS confirmation. The pinned button shows from two groups to review; one group has its own Keep suggested.
- Settings › Beta has Send feedback for every tester: it opens TestFlight, where a screenshot and Share Beta Feedback reach the team with the build attached. Outside TestFlight it says so.
- Similar photos and each clean-up section open on a navigation stack: the system back button and the swipe from the left edge return to the Library, as everywhere in iOS. Similar photos keeps the tray and Settings in its bar. A section is no longer a sheet with Done.
- Review progress counts only groups worth a decision. Lone photos, groups of protected photos and clean-up picks no longer count, so the bar no longer starts half full before the first decision.
- Beta usage numbers answer the exit criteria: with consent, the daily signal also carries how many similar groups were decided (`groupsDecided`), how many times Keep all was used (`keepAll`) and, once, the minutes from the first scan to the first deletion (`minutesToFirstDeletion`). Demo groups do not count. Still only numbers.
- Home is a Library dashboard. Under the title, how many photos the last scan read ("7,057 photos scanned") beside Check new photos (Continue scan while one is paused). One card follows: Similar photos with the groups to review and the space they would clear, then a row each for Blurry and dark photos, Large videos and Screenshots with their count and approximate size. Each part opens its own screen; the separate Clean up screen is gone, since its sections are now on Home. Ready to clear and the one-time offers sit above the card.
- Similar photos is its own screen, opened from the card. It holds what Home held before: review progress, the To review / Done tabs and the group cards. Keep all suggestions is pinned to the bottom while there are groups to review; it still asks first, and the other photos only move to Ready to clear, where Delete is.
- Before the first scan, Home invites one: "Scan your library", a quiet field of squares piling up like a bar chart, "Your photos stay on this iPhone.", Scan Photos and Try the demo. `--ui-test-empty` shows this state for UI tests.
- Blurry and dark photos use the `camera.aperture` icon.
- To review lists the groups with the most photos to clear first (favorites and edited photos do not count), the larger size breaking ties, so a few decisions free the most. Compare moves to the next group in the same order, and Keep all suggestions queues them that way. Saved data is unchanged.
- The scan screen shows a large library-wide count over a progress bar with a percentage. Earlier scans count from the start, and photos waiting for iCloud count once downloaded. The count updates in steps (10 locally and 2 for iCloud) at most once per second. Pause carries a pause icon. With Reduce Motion, the grid shows a static arrangement. `--ui-test-scanning` holds the screen for UI tests and the accessibility audit.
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
