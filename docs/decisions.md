# Decisions

Product and architecture decisions, newest first. Each one says what was decided, why, and what it changes. Add a new entry instead of editing an old one; when a decision is reversed, say so in the new entry and link the old one.

## 2026-12-06: The icon and the logo are made of photo tiles

- **Decision:** the app icon is a P of rounded tiles on paper, the first tile darker; the in-app logo spells PIXORA in the same tiles instead of a typed wordmark with a dot.
- **Why:** the old icon was the whole word, unreadable at Home Screen size. The owner picked the tile P from four sketches (typed .P light and dark, tile P, overlapping photos). Tiles echo the scan grid and the photos the app sorts, and one tile set for icon and logo keeps them one brand.
- **Changes:** `StudioWordmark` in `StudioStyle.swift` (a `Canvas` with an accessibility representation, so VoiceOver and UI tests still find the "Pixora" text), `AppIcon.png`, new `scripts/make-app-icon.swift` (opaque PNG, as App Store Connect requires). Test: `WordmarkTests`.

## 2026-12-06: Home separates the total from the sections; the tray turns amber when it holds anything

- **Decision:** the space to free heads the Library card in black; Similar photos becomes a row like the clean-up sections; the progress bar on Similar photos is removed; the header button for Ready to clear is a bin, always shows its count and is soft yellow while Ready to clear holds a photo; the Ready to clear banner is soft yellow with a plain Review link (a strong amber and other colours were tried and were too loud); the scan animation is frameless and full width, with unrelated tiles among the similar ones.
- **Why:** the owner's review on the phone: the total read as one more section (a separate black card was tried and folded back into the card, since apart it read as an unrelated block), the large Similar figure competed with it, the bar repeated the text beside it, a grey tray did not say photos were waiting, and a framed grid looked like a card instead of the whole library being read.
- **Changes:** `LibraryHome.swift` (`LibraryDashboard`), `PixoraApp.swift` (Similar photos header), `ClearQueue.swift` (`QueuedRow`), `StudioStyle.swift` (`Color.amber`, `StudioQueueButton`, `StudioScanCard`, `ScanTileGrid`; `StudioProgress` and the butter colours removed). Existing UI tests and the accessibility audit cover these screens.

## 2026-12-06: TestFlight builds number themselves; the privacy policy lives in the repository

- **Decision:** the build number is a build setting the archive script sets to the UTC time; the privacy policy is written in `docs/privacy-policy.md`, published by the owner, and linked in Settings through the `PRIVACY_POLICY_URL` build setting (no row while it is empty). The app's manifest declares the device ID that TelemetryDeck hashes. Developer tools stay behind seven taps on the version line in Release, since the owner calibrates with Release builds on the phone and they send nothing.
- **Why:** QA item DIST-02: every upload needs a new build number, and external TestFlight review needs a privacy policy in the app and in App Store Connect. A timestamp never repeats and needs no commit per upload. A setting keeps an unpublished address out of the app, as with the TelemetryDeck ID. The app manifest should match the App Privacy answers, which include the SDK's device ID.
- **Changes:** `Info.plist`, `scripts/generate-ios-project.py`, `scripts/archive-testflight.sh`, `PrivacyPolicy` in `StudioSettingsView.swift`, `PrivacyInfo.xcprivacy`, `docs/privacy-policy.md`, `docs/testflight-checklist.md`. Tests: `testThePrivacyPolicyRowNeedsAFullHTTPSAddress`, `testPrivacyPolicyIsInSettingsOnceItsAddressIsSet`.

## 2026-12-06: Fixes from the first-beta QA review

- **Decision:** Delete waits for scans and regroups; a scan settles an unverified deletion only with full access and otherwise leaves the journal alone; with limited access the person can put the unverified groups back for review. Sizes are estimates from public PhotoKit properties. Opting out of usage numbers stops the SDK and deletes its queue. Each regroup has its own generation. Zoom keeps three images at most.
- **Why:** the QA review (`docs/beta-qa-roadmap.md`) found that a scan finishing during a Delete cleared the journal, that a limited-access scan treated hidden photos as deleted and cleared it too, that sizes came from the private `fileSize` key, that queued signals could still be sent after a No, and that a late regroup could overwrite a newer one. Photos cannot tell a hidden photo from a deleted one under limited access, so the only safe way out without full access is to undo the decision, never to count or forget anything.
- **Changes:** `canDelete`, `reviewLocked`, `regroupID` in `LibraryStore.swift`; `recover`, `returnUnverified`, `unverifiedMessage` and counting in `resolvePending` in `LibraryStore+Deletion.swift`; `regroup`, the scan's recovery step, pause watcher and commit guard in `LibraryStore+Scan.swift`; `ScanListing` in `ScanWorker.swift`; `PhotoSizes.estimate` in `Storage.swift`; `UsageStats.stop`; `MediaNoun` in `Models.swift`; Zoom, Compare and Ready to clear views. Tests: `JournalSafetyTests`, `MediaDetailsTests`, `UsageStatsTests`, `testZoomOffersAnotherTryWhenAPhotoCannotLoad`, the audit (`zoom-failed`). Still to check on the phone: recovery with limited access, Pause with a stalled iCloud download, opt-out with a queued signal offline, and estimated sizes against Settings › iPhone Storage.

## 2026-12-06: The suggested photo comes first in a group

- **Decision:** a group lists its suggested photo first, then the others in the order they were taken, on the card, in Compare and in Zoom.
- **Why:** the owner asked for it. What Keep suggested keeps is always the first tile, even when a group scrolls sideways, and Compare starts at the beginning of its strip instead of the middle.
- **Changes:** `PhotoGroup.suggestedFirst` in `Models.swift`, used by `StudioPendingGroupCard`, `CompareDraft.candidates` and `GroupZoomView`. The stored order of `shots` is unchanged. Tests: `testTheSuggestedPhotoComesFirst`, `testListReviewOpensCompareAndSavesOnRequest`, `testZoomKeepsChoicesInTheGroup`.

## 2026-12-06: Key actions stay in reach at the largest text size; transitions get timing marks

- **Decision:** at accessibility text sizes, bars that only explain (the empty clean-up hint, the note under Delete) step aside or move into the list, controls that stood side by side stack, and icons on small tiles keep their size; the logo shrinks rather than breaks. Screen changes and photo loading emit signposts for Instruments.
- **Why:** design roadmap P1, item 7: the new largest-text test found Home wider than the screen, the clean-up grid and Ready to clear photos hidden under their bars, and broken words; a latency target needs measurements on the phone first, taken apart for transitions and for thumbnails.
- **Changes:** `continueRow` in `PixoraApp.swift`, `StudioWordmark`, `CleanupView` and `StudioCleanupPreview`, `DeleteNote` in `ClearQueue.swift`, new `Timing.swift`. Tests: `testCheckingItemsBeforeDeleteAtTheLargestTextSize`, `testTimingMarksPassTheWorkThrough`.

## 2026-12-06: One photo can be kept from Ready to clear

- **Decision:** a photo in Ready to clear opens at full size and Keep this photo removes only it from the queue (`LibraryStore.spare`).
- **Why:** design roadmap P1, item 6: the only correction there was Put back for a whole group, so one wrong photo meant deciding the group again.
- **Changes:** `QueuedPhotoView` and tappable thumbnails in `ClearQueue.swift`, `spare` in `LibraryStore+Review.swift`. It refuses while `pending` is not empty, so the journal rule holds. Tests in `ClearQueueTests`, the audit (`queued-photo`) and `testNewPhotoAlertsOfferCanBeDeclinedAndChangedInSettings`.

## 2026-12-06: Clean-up items can be checked before they are chosen

- **Decision:** a visible corner button opens any item larger without changing the selection; the preview pages through the section or the selection; videos play from Photos; blurry and dark photos start unselected and show the reason they were suggested.
- **Why:** design roadmap P1, item 6: the larger view hid behind touch and hold, Preview selected showed only the first item, a video preview was a still, and a preselected blurry section made it easy to clear a meaningful photo unseen.
- **Changes:** `CleanupPreviewRequest`, `StudioCleanupPreview` and `CleanupVideo` in `Cleanup.swift`, `PhotoLibrary.playerItem` (network allowed, same timeout as photos), `LowQuality.reason` in `Models.swift`; `CleanupKind.selectsAll` is gone. Tests in `CleanupTests` and `testNewPhotoAlertsOfferCanBeDeclinedAndChangedInSettings`. Video playback from iCloud needs a check on the phone.

## 2026-12-06: Similar photos pages its groups

- **Decision:** the list shows 30 group cards, then a Show more button that adds up to 30 at a time.
- **Why:** design roadmap P1, item 4: beyond 30 groups the next ones appeared only after deciding earlier ones, so a specific later group could not be reached. A page keeps the plain stack, which the accessibility audit needs, at a size that stays quick.
- **Changes:** `GroupPage` in `GroupLists.swift`, `shownGroups` in `PixoraApp.swift`, the `--ui-test-many-groups` launch argument, `testShowMoreAddsOnePageOrWhatIsLeft` and `testShowMoreReachesGroupsPastTheFirstPage`.

## 2026-12-06: Compare names each state and saves only from the button

- **Decision:** the photo in Compare shows Suggested, and Kept, To clear or "always kept" in words; Compare reopens on the photo last looked at and keeps a draft where every mark was cleared; the swipe up that saved the group is removed.
- **Why:** design roadmap P1, item 5: one checkmark meant suggested, kept and protected; reopening jumped back to the suggestion and could mark it again behind the person's back; a vertical swipe could send a group to Ready to clear while the person only meant to scroll.
- **Changes:** `CompareDraft.inspected`, `emptiedInCompare`, `toggleMark` and `status` in `GroupCompare.swift`, `studioPhotoTag` in `StudioStyle.swift`, `QueuedRow` in `ClearQueue.swift` stacks at accessibility sizes. Tests in `CompareDraftTests` and `testListReviewOpensCompareAndSavesOnRequest`.

## 2026-12-06: Play the approved sequence in the main loader

- **Decision:** replace the repeating illustration with the approved sample sequence, from the scan line through the selected tile in each group.
- **Why:** the checkmarks should be visible during ordinary scans, including quick successful rescans.
- **Changes:** the animation plays once and holds its final image. A quick successful scan waits only for the rest of the sequence. Waiting is skipped with Reduce Motion, Pause and scan errors. The illustration is independent of the real counters and review choices.

## 2026-12-06: Keep the animation in the scan flow

- **Decision:** remove the temporary scan animation preview and replay controls from Settings.
- **Why:** the owner approved the animation and only needs it during scans.
- **Changes:** the scan still shows the sweep, grouping and the suggested tile with its checkmark.

## 2026-12-06: The scan finale can be replayed from Settings

- **Decision:** add a sample animation under Settings › Demo and hold the final frame with the checkmarks visible.
- **Why:** a repeat scan can have no new suggestions, and the real finale passes quickly.
- **Changes:** the preview uses the same grid as a completed scan and does not access the photo library or change the review.

## 2026-12-06: Show the selected tile before a group folds

- **Decision:** mark one suggested tile in each illustrative group with a sage checkmark before the other tiles dim and fold behind it.
- **Why:** the recommendation should be visible while the group is still together.
- **Changes:** the checkmark stays on the representative tile through the closing animation. Nothing is selected in the library by this illustration.

## 2026-12-06: The scan animation shows three distinct phases

- **Decision:** label the visual phases, sweep a line over the waiting tiles, outline the matches as they form, then hold the groups briefly before they fold into suggested tiles.
- **Why:** on the phone, a quick scan could end before the visual grouping was easy to see.
- **Changes:** the same compact grid illustrates scanning and grouping throughout the scan. A foreground scan with suggestions plays the full closing sequence before Library. The progress indicator remains tied to the library scan.

## 2026-12-06: The scan grid resolves into suggested shots

- **Decision:** replace the constellation with a compact monochrome grid of falling symbols. When a foreground scan returns suggestions, sweep a line over the visual groups and collapse each into one tile before showing Library.
- **Why:** the animation previews the review decision while the scan count and progress continue to reflect the actual library. The symbolic tiles represent no real photos.
- **Changes:** the visual follows the clock during scanning and plays its ending only after the store produces reviewable groups. Paused scans, alerts, background scans and Reduce Motion skip the ending.

## 2026-12-06: Group outcomes are visible before deciding

- **Decision:** group cards state the outcome of Keep suggested and fade the photos it clears; Keep all suggestions carries its count and uses the sage suggested style; Compare opens on the suggested photo when it is marked.
- **Why:** design roadmap P1, items 4 and 5: people saw what stays only after deciding, the bulk action outweighed the per-group ones, and Compare could open on a Favorite instead of the suggestion.
- **Changes:** `StudioPendingGroupCard.outcome` and tile opacity in `GroupLists.swift`, `keepAllBar` in `PixoraApp.swift`, `CompareDraft.openingIndex` in `GroupCompare.swift`, tests in `CompareDraftTests`.

## 2026-12-06: Large picks are deleted in parts of 500

- **Decision:** `nextBatch` returns items of a group with the photos this Delete removes. A group with more than 500 extras goes in parts of 500; the rest stays decided in Ready to clear. `PhotoLibrary.delete` accepts a subset of a group's extras and refuses more than 500 in one request. The note before Delete shows the size of this batch.
- **Why:** a clean-up pick is one group, so 2,000 screenshots went to Photos in one confirmation, against the promise of at most 500 per change. The note showed the whole queue's size while only the first batch was deleted.
- **Changes:** `DeletionBatchItem` and `nextBatch` in `LibraryStore+Deletion.swift`, the subset and limit checks in `PhotoLibrary.swift`, `resolvePending` keeps the rest of a partly deleted group queued, `DeleteBar` counts the batch. Tests in `ClearQueueTests`. The journal format is unchanged: it already lists the removed photos.

## 2026-12-06: Home states what each number covers

- **Decision:** the total says when it is an estimate so far; earlier deletions read "removed with Pixora"; the scanned count names videos; the last scan's result is saved (`ScanRecord` in `SavedLibrary`, decoded if present) and shown under the title; the demo is offered with Photos access off, only before any real review.
- **Why:** the design roadmap (`docs/design-roadmap.md`, P0) found numbers that could be read as more than they meant, and a returning person could not tell what the last scan did.
- **Changes:** `LibrarySummary.totalIsPartial`, `scannedText` and `videos`; `ScanRecord`; `libraryTitle` and `scanControls` in `PixoraApp.swift`; tests in `CleanupTests`, `LibraryStoreTests` and two UI tests.

## 2026-12-06: Derived lists are cached in the store

- **Decision:** `LibraryStore` keeps the lists and totals it derives (groups to review, decided and done groups, clean-up candidates, sizes, the Home summary) in `DerivedState`, cleared whenever `groups`, `scanned`, `keptInCleanup` or `cleared` change. Builds for the owner's iPhone use the Release configuration, as TestFlight will.
- **Why:** the owner saw screen changes take seconds. Home and the Similar screen read these values many times per redraw, and each read filtered and sorted the whole library. A Debug build on the phone made it several times slower again.
- **Changes:** `DerivedState` in `LibraryStore.swift`, cached reads in `+Review`, `+Cleanup` and `LibraryHome.swift`, sort keys computed once in `PhotoGroup.reviewOrder`, and `HomePerformanceTests` (a time budget on a large library, and that every change clears the cache).

## 2026-12-06: Found and freed space arrive with motion

- **Decision:** the Home total rolls up when it appears, and the summary after a Delete leads with the size in large type, a bouncing sage tick and a success tap. The size still reads "in removed items", since the space returns only when Recently Deleted empties.
- **Why:** finding space and freeing it are the two rewards in Pixora. Printed at once they passed unnoticed; the summary led with a count of photos rather than the space people came for.
- **Changes:** `LibraryDashboard.total` and `LibrarySummary.rollStart` in `LibraryHome.swift`, `DeletionSummaryView` in `ClearQueue.swift`, a test in `CleanupTests`.

## 2026-12-06: Home header holds the title only

- **Decision:** the Library header shows the title and the photo count. A paused scan is a row of its own (count left, advice, Continue scan); "freed so far" sits under the "You can free" total. Check new photos stays beside the title as a quiet pill.
- **Why:** three status lines and a dark button competed with the title. Space freed and space still to clear belong together, and the paused scan's button belongs with the count it acts on.
- **Changes:** `libraryHeader` and `continueRow` in `PixoraApp.swift`, `LibrarySummary.freedBytes` and the total row in `LibraryHome.swift`.

## 2026-12-06: One status on the scan screen; words where a size is missing

- **Decision:** the scan animation has no label of its own; the stage under the counter is the only status. Home never shows a bare dash for a size: it says "Measuring…", "Size unknown" or "Nothing to clear".
- **Why:** with the animation looping, its label changed every few seconds next to a different, real stage ("Finding similar photos"), and "tiles" meant nothing to people. A dash under "space to clear" read as an error.
- **Changes:** `ScanTileGrid` (label removed), `StudioScanCard` centred on Home, `LibrarySummary.sizeText` and `hasItems`, tests in `CleanupTests` and the scan UI test.

## 2026-12-06: The scan animation loops

- **Decision:** the sample animation on the scan card repeats every 4.4 seconds while the scan runs, with a short hold on the result and a fade between rounds. A finished scan lets the round in progress reach its checked tiles before the results appear, so the wait is never more than one round.
- **Why:** a scan of a large library takes minutes. Played once, the animation froze after three seconds and the rest of the scan looked like a still picture; the counter moving once a second was not enough to show the app was still working. The owner asked for it to repeat.
- **Changes:** `ScanTileGrid` in `StudioStyle.swift` (`loopTime`, `opacity`, `remaining`), unit tests in `ScanProgressTests`, and the scan UI test now waits for a round to start over.

## 2026-12-05: The first beta is free; bundle ID com.pixoraapp.pixora

- **Decision:** the TestFlight beta has no paywall and no limits; pricing and the free limit (15 groups a day or 1 GB a month, section 11 of the product plan) are decided before the public launch. The app's bundle ID is `com.pixoraapp.pixora`. The app ships a privacy manifest and declares that it uses no non-exempt encryption.
- **Why:** testers should use Pixora the way they would without a limit, so the beta's numbers (groups decided, time to first deletion) show real behaviour and can inform a fair limit. TestFlight builds are free to testers anyway. The privacy manifest is required for uploads, since Pixora reads `UserDefaults`; the encryption key saves the compliance question on every build.
- **Changes:** `PrivacyInfo.xcprivacy` (UserDefaults reason CA92.1; product interaction for analytics, not linked, no tracking) in the app's resources, `ITSAppUsesNonExemptEncryption = NO` in `Info.plist`, bundle IDs in `scripts/generate-ios-project.py`. "What to Test" should tell testers that the beta is free and the release will have a free tier and Pixora Pro. Builds for personal iPhones on a free development team may keep their own bundle ID until the paid account exists.

## 2026-12-05: Layouts switch on text size, not on what fits

- **Decision:** screens choose between a row and a column, or a photo size, from the Dynamic Type size (and on onboarding the screen height) instead of `ViewThatFits`.
- **Why:** with `ViewThatFits` a larger text size swaps in another view, which Apple's accessibility audit reports as text that cannot change size. It went unnoticed while the test simulator was set to the largest size. The choice by size is also predictable on every device.
- **Changes:** `LibraryDashboard`, `RootView.libraryHeader` and `OnboardingView.photoHeight`. `ViewThatFits` stays only around Check new photos / New photos, a label that never reaches the audit in a test. The paywall and its free limit (phase 2) wait for the owner's decision on the limit.

## 2026-12-05: Keep all leads to Ready to clear; sizes come with their caveats

- **Decision:** after Keep all suggestions, Ready to clear opens at once. Home shows the total space to free, says "Measuring…" while sizes are unknown, and explains under the card that sizes are of originals and that space returns after Recently Deleted. Beta feedback goes through TestFlight.
- **Why:** the owner expected Keep all to delete the other photos; going straight to Delete meets that expectation without weakening the rule that deciding deletes nothing. A figure that iPhone Storage does not confirm the same day would cost trust, so the caveat sits next to it. TestFlight feedback needs no address or server, keeping phase 1 free of anything leaving the phone.
- **Changes:** `LibraryDashboard` gains the total and `LibrarySummary.measuring`; `SpaceNote` under the card; `keepAllBar` opens the queue and shows from two groups; Settings › Beta always shows Send feedback (`itms-beta://`).

## 2026-12-05: Beta numbers measure the first group and the first deletion

- **Decision:** the daily usage signal adds three numbers: groups decided, Keep all uses, and once per install the minutes from the first scan to the first deletion. Pushed screens use the system navigation bar so the back swipe works.
- **Why:** the beta's exit criteria are "half of testers finish their first group" and the time to the first deletion; the signal counted only scans and deleted photos, so neither could be answered. The back swipe is an iOS habit, and with a hidden bar iOS 26 turns it off.
- **Changes:** `UsageStats.decided`, `Summary.groupsDecided`, `keepAll` and `minutesToFirstDeletion`; consent, the one signal and "numbers only" are unchanged. `HomeRoute` drives a `NavigationStack` in `RootView`. Restores from Recently Deleted are still not measurable from the app.

## 2026-12-05: Home is a Library dashboard; similar groups get their own screen

- **Decision:** Home shows what the last scan found instead of the group list: the number of photos scanned, then one card with Similar photos (groups to review, space to clear) and a row for each clean-up section with its count and size. Similar photos opens its own screen with the group cards and a Keep all suggestions button pinned to the bottom. Before the first scan Home is a single invitation to scan.
- **Why:** the person wants to see at a glance where the space is and choose where to start. A long list of groups hid the clean-up sections behind a button, and Keep all suggestions sat below every card, out of reach. The design follows the owner's reference screens.
- **Changes:** `LibrarySummary` (in `LibraryHome.swift`) computes the numbers from the same sources as before (`pendingGroups`, `suggestedBytes`, `candidates`); `LibraryDashboard`, `ScanInvite` and `PixelField` draw Home; `RootView` switches between Home, Similar photos and Compare. `StudioCleanupLibrary` and `CleanupSection` are removed. Keep all suggestions still confirms and only queues; nothing about deletion changes.

## 2026-12-05: Groups with the most photos to clear come first

- **Decision:** To review is ordered by how many photos each group can clear, largest first; ties go to the larger size, then to the scan's order (newest first). Compare's next group and Keep all suggestions follow the same order.
- **Why:** the person wants to clear the worst cases quickly. A burst of twelve frees more than a pair, and starting there makes the first minutes count. Favorites and edited photos never leave, so they do not make a group look bigger than it is.
- **Changes:** `PhotoGroup.reviewOrder` sorts a copy; the saved `groups` array keeps its order, so nothing on disk and nothing about deletion changes. Done and Ready to clear keep their own order.

## 2026-12-05: The scan screen draws a constellation; Home gets pastel accents

- **Decision:** while a scan runs, the card shows an abstract constellation: pastel tiles appear, link to their own family and gather into groups, over a count that rolls in round steps once a second and a progress bar with the percentage. Home's offers (help the beta, new similar photos) are small cards in pale lilac and pale blue, and To review / Done is a segmented control.
- **Why:** the person compared several prototypes. Real photos on the scan screen and a sheet that changed with every scan event felt chaotic; a quiet contact sheet felt bland; digits flipping for every photo tired the eye. Gathering into groups says what Pixora is doing without words. A mini-game during long scans was considered and set aside for after the beta.
- **Changes:** `Constellation` replaces `ContactSheet`, follows the clock only and holds still with Reduce Motion. The pastel tones live in the scan card; the offer colours are `Color.sky` and `Color.lilac`, each with its own ink for 4.5:1 text. Nothing about scanning or deletion changes.

## 2026-12-05: Tapping a group's photos opens Compare; one icon style

- **Decision:** on Home the strip of a group's photos opens Compare, as the Compare button does, and photos are no longer set aside from the list. Every icon is an outline SF Symbol at regular weight; a filled glyph marks only a state (kept, selected, favorite), and each idea has one icon.
- **Why:** one tap had two meanings (set aside on a photo, open Compare beside it), and Compare already does the choosing with a tap on the photo. Icons had drifted into mixed weights, filled and outline variants, and two icons for one idea.
- **Changes:** `StudioPendingGroupCard` has no set-aside toggles (the `CompareDraft.setAside` model stays, always empty from Home); `StudioLabelStyle` is applied at the root, `Image.studioBadge()` and `Image.studioChevron()` are the shared marks.

## 2026-12-05: Motion on Home shows where decisions go

- **Decision:** Home animates what changes: decided photos fly to the tray and the card folds away, numbers roll, the Ready to clear line springs in, set-aside photos shrink and turn grey, tabs slide. All of it is off with Reduce Motion. Home also shows review progress ("2 of 5 groups") once a group is decided.
- **Why:** the screen felt static, and a decision only changed a number in the header. Movement toward the tray says, without words, that the photos are waiting there and not deleted. Progress makes the end of the list feel near.
- **Changes:** the flight is drawn in a layer above the screen (`FlightDeck`, `FlightLayer`) and never delays the decision itself; nothing about deletion changes. Measure on TestFlight whether more people finish their first group.

## 2026-12-05: Sage marks the suggested choice; groups are named by date

- **Decision:** the palette gets one soft accent, sage (`Color.sage`, text `Color.sageInk`), used only for Keep suggested on group cards. Groups are named by the date and time of their first photo instead of "Similar photos N".
- **Why:** Keep suggested and Compare looked equal, a black button made Home too dark, and an outline still looked like a plain button. Sage reads as "keep" and stays calm beside the monochrome palette. A number said nothing about which moment a group was.
- **Changes:** a second soft tint, pale yellow (`Color.butter`), marks the Ready to clear line on Home: waiting photos are noticed without a warning colour. Red stays only for Delete and black for a paused scan. The stored title is unchanged, so older saves load as before.

## 2026-12-05: Every deletion starts from the photos

- **Decision:** Home no longer deletes. Its Ready to clear line and the header tray open the same screen, where the photos are shown and the one red Delete button sits at the bottom. Pixora's own "Delete N photos?" alert is removed; the iOS confirmation stays as the last step.
- **Why:** the Home button deleted after a text alert, while the tray showed the photos first, so the same action had two flows. Seeing the photos is the useful check; after it, a second alert from Pixora only repeated what iOS asks next.
- **Changes:** two confirmations instead of three outside the demo (review, then iOS); in the demo, only the review. Photo rule 1 is unchanged: nothing is deleted without the iOS confirmation. Steps 3 and 4 of [the Home review](home-ux-review.md) are still open.

## 2026-12-05: Beta usage numbers through TelemetryDeck

- **Decision:** the beta measures its exit criteria with TelemetryDeck, opt-in, through one summary signal: days used, scans finished, photos deleted. Asked once on Home; Settings → Beta changes it. A build without an app ID offers and sends nothing.
- **Why:** without numbers the exit criteria (first group finished, D7) cannot be checked. A no-server variant (testers share a text) undercounts people who leave, the group the criteria are about. TelemetryDeck is privacy-focused and its free tier (50,000 signals a month for new accounts) fits 300 testers sending one or two signals a day.
- **Changes:** Pixora now talks to a third-party service; photos still never leave the device. The Privacy Policy and App Privacy in App Store Connect must list usage data (product interaction, not linked to identity, no tracking) before a build with an app ID ships. Debug builds send signals in TelemetryDeck's test mode.

## 2026-12-05: Notice new similar photos in the background

- **Decision:** with the person's consent, Pixora checks new photos in a background processing task and sends one passive notification with the number of new photos that joined similar groups still to review. Threshold 5 photos, at most one notification in 20 hours, only when charging. The consent is asked on Home after the first Delete, not at launch; Settings can change it.
- **Why:** scanning started only by hand, so people came back only when they remembered. A count of new similar photos is a concrete reason to return and the main lever for D7 retention (target ≥ 25%). Asking after the first Delete gives the iOS permission request a reason the person has just seen.
- **Changes:** the background scan uses the incremental scan with a `quiet` mode: photos stored on the iPhone only (iCloud-only photos wait for the next scan the person starts), no alerts, an open group stays open. It never runs while the deletion journal is not empty. Photos still never leave the device. Measure on TestFlight: share of testers who turn it on, notification opens, D7.

## 2026-12-05: Polish pass: feedback, Settings and appearance

- **Decision:** decisions get a haptic and the tray bounces when photos arrive. Settings keeps its Studio rows; developer tools stay behind seven taps on the version. The app keeps its fixed appearance (light library, dark Compare) and does not follow the system dark mode in the beta.
- **Why:** feedback shows where a choice went without extra text. Rebuilding Settings on system rows would undo the reviewed Studio direction for little gain. A system dark mode would need a second palette checked for contrast on every screen, which belongs to the redesign phase.
- **Changes:** Reduce Motion turns the bounce off. Dark mode is reconsidered in phase 1.5.

## 2026-12-05: One main button per screen, two lists on Home

- **Decision:** each screen has one main (black) button, and red stays on Delete. On Home the group cards' actions are secondary; scanning is the main button only before the first scan. Home lists To review and Done; decided groups appear only in Ready to clear. Headings and empty-state titles have no full stop. Sheets close with Done.
- **Why:** a black button on every group card made the list loud and gave no single next step. The Decided list showed the same groups as Ready to clear under a second name.
- **Changes:** decided groups are put back or changed from Ready to clear. The suggested photo is outlined in the group strip, so Keep suggested says what it keeps.

## 2026-12-05: The group list is the only way through groups

- **Decision:** the list with Compare, tried in [the preview](#2026-12-05-one-way-through-the-groups-tried-as-a-preview), replaces Swipe mode, the separate review screen and the large photo at the top of Home. "Keep all suggestions" stays as a secondary action above the list. The bin is called Ready to clear everywhere, and red is used only for Delete.
- **Why:** three ways through the same groups made people choose a method before they saw a photo. Several names for one bin (Queue, Ready to clear, Clear) and red on actions that delete nothing weakened the one warning that matters.
- **Changes:** "Previous" and "Clear all" go with the old review screen; keeping nothing in Compare asks before sending the whole group. Zoom reads and changes Compare's marks. Swipe mode can return later if testers ask for it.

## 2026-12-05: One way through the groups, tried as a preview

- **Decision:** the list review preview becomes the candidate for the only way through similar groups. In the list, tapping a photo sets it aside without opening the group. Compare shows one large photo, a strip of the remaining photos to drag across, and a Keep mark on the photo. Saving, by button or by swiping the photo up, sends the unmarked and set-aside photos to Ready to clear.
- **Why:** Home offered three ways through the same groups (Review groups, Swipe through groups, and the cards with Keep and Compare). The owner prefers a list: obvious rejects go at a glance, and only the close calls need a closer look.
- **Changes:** this refines the preview from [Test a group-list review flow](#2026-12-05-test-a-group-list-review-flow); the standard Home is unchanged until the owner chooses. Set-aside choices stay in memory until the group is saved. Favorites and edited photos cannot be set aside. The Queue badge is monochrome.

## 2026-12-05: Test a group-list review flow

- **Decision:** add an opt-in preview of a group-list-first Home in development builds, plus a queue count on the tray icon.
- **Why:** the list supports fast triage and lets people open a single-photo comparison when the recommendation needs a closer look.
- **Changes:** Compare uses a swipeable photo, a position slider and a filmstrip. Choices stay in the comparison until Save moves the extras to Ready to clear and returns to the group list.

## 2026-12-05: Native Studio screens follow the reviewed prototype

- **Decision:** align the current Studio screens and their empty, in-progress and error states with the reviewed interactive design.
- **Why:** people can recognize the same actions in the prototype and on the phone, including direct comparison, cleanup preview, and queue recovery.
- **Changes:** SwiftUI shares Studio headings, controls and state panels. iPhone Settings, Photos permission dialogs and Photos deletion confirmation use their native system interfaces.

## 2026-12-04: Pixora Studio wordmark

- **Decision:** keep the dot and PIXORA lettering, with a smaller dot whose bottom edge sits on the lettering baseline.
- **Why:** the owner preferred the existing wordmark and chose a baseline-aligned dot in the Studio mockup.
- **Changes:** Home, Settings and the iPhone app icon use the same alignment.

## 2026-12-04: Pixora Studio selected

- **Decision:** move the approved Studio concept into SwiftUI on a feature branch. Use warm neutral surfaces for the library, an ink-dark review workspace, and a four-frame cat series for the bundled demo.
- **Why:** a photo booth gives capture and comparison a familiar visual language. The photos carry the emphasis while the actions remain legible in both palettes.
- **Changes:** the native UI exposes cleanup categories and the existing queue directly. The system Photos permissions, deletion journal and confirmation remain part of the existing workflows. The new demo photos contain no PhotoKit identifiers.

## 2026-12-05: A redesign phase before the public launch

- **Decision:** add phase 1.5, a full redesign towards a calm, minimal and aesthetic look, between the closed beta and the public launch. The current design stays until then. When the phase starts, directions are prototyped directly in SwiftUI rather than in a design tool, and the owner picks one on the phone.
- **Why:** features in this category are the same everywhere; the feeling of calm and trust is what can set Pixora apart. Doing it after the beta lets real feedback shape it, and before the launch avoids making App Store screenshots, onboarding and the paywall twice. SwiftUI prototypes are faster to try on a real phone and turn straight into code.
- **Changes:** the beta is not delayed and ships with today's design. The redesign must not hide safety messages or weaken accessibility. A first set of three directions (Gallery, Paper, Night) was tried in SwiftUI on 05.12.2026 and set aside: the owner chose to keep the current design for now.

## 2026-12-04: Repository layout and docs split

- **Decision:** the iOS app is the product and the root README describes it. The web prototype and AI server move to `web/`. The product document is split into the [plan](product-plan.md), [phase 0 results](phase-0-results.md), this log and the [CHANGELOG](../CHANGELOG.md). `LibraryStore` is split into one file per area (scan, review, clean-up, deletion, AI). Swift code is formatted with `swift format` (`.swift-format` at the root), and CI runs the iOS unit tests.
- **Why:** one long document mixed the plan, measurements and history, and agents and people had to find the current state in section 16. A 1,000-line store made every change touch the same file.
- **Changes:** behaviour stays the same. The web app now runs from `web/`; `.env.local` stays at the repository root.

## 2026-12-04: Pause instead of Stop, continue later

- **Decision:** the scan has Pause, which sorts the photos read so far into groups and sections. Home then offers "Continue scan · N left". iCloud downloads run 2 at a time instead of 4.
- **Why:** reading iCloud originals took long and warmed the owner's phone. Stopping lost the sense that the scan was unfinished.
- **Changes:** groups are rebuilt at launch if a scan ended before grouping; photos deleted outside Pixora are removed at launch and on return to the app.

## 2026-12-04: Clean-up sections; no Documents section

- **Decision:** Home gets "Screenshots", "Large videos" and "Blurry and dark photos" sections, plus "Allow access to all photos" under limited access. A "Documents" section is postponed. Text from screenshots to Notes moves to v1.1, because Notes has no API for writing.
- **Why:** similar photos are only part of what fills a library; these sections answer "what else can I clear" with the same safe path.
- **Changes:** picks go to the same "Ready to clear" queue and deletion path as groups. Screenshots and videos leave similar-photo groups. Low quality requires two signals to agree, so it errs on the side of keeping.

## 2026-12-03: Phase 1 beta without AI

- **Decision:** the core action is "keep one, delete the rest", with comparison and zoom where the difference matters. AI stays in the code behind `Features.ai = false` and returns in v1.1.
- **Why:** in [phase 0](phase-0-results.md) the owner did not care which shot stayed in about half the groups. Vision signals matched the owner's clear preferences in 33–47% of pairs; AI did better (63–75%) but stayed below 80%.
- **Changes:** the 65% on-device best-shot target is dropped. AI's most useful ability, telling "doesn't matter" from "there is a difference", becomes the basis for "Trust AI" in v1.1. Explaining the pick and the Ukrainian translation also move to v1.1.

## 2026-11-30: Product plan

- **Decision:** a native iOS 18+ app with on-device grouping (Vision feature print, average linkage), GRDB for the scan index, deletion through PhotoKit with a journal, and AI only with consent. See the [plan](product-plan.md) for the full reasoning and the open questions.
- **Why:** five reviews of the web prototype agreed that the product needs the whole Photos library, which only a native app can read.
- **Changes:** the React app becomes a prototype and UX playground, not kept in sync with iOS.
