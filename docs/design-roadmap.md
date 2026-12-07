# Pixora Studio UX audit and roadmap

06 December 2026 · iOS closed beta · Working tree on `feature/pixora-studio`

The main opportunity is to make decisions legible from the first suggestion to the iOS confirmation. A person should know what stays, what is in Ready to clear, and what has actually left their library. Keep the existing Studio direction, the single Similar photos list, Compare on demand, and the approved scan animation.

For release blockers, test results and device sign-off, see the [beta QA roadmap](beta-qa-roadmap.md).

## Evidence and scope

Reviewed the current SwiftUI screens and store behavior, the iPhone 16e simulator Library with a seeded mixed-media library, and the latest UI-test captures of onboarding, scanning, Similar photos, Compare, Zoom and Settings. The available run passed 158 unit tests and 20 UI tests across two runs. The findings below are a design and code review. PhotoKit recovery, iCloud playback and latency in larger real libraries still need on-device checks. No tester interview or live product analytics informed the priorities.

Current flow · Onboarding → Scan → Library → Similar photos or a cleanup section → Ready to clear → iOS confirmation → Deletion summary.

## Design review

| Area | What works today | What needs attention |
| --- | --- | --- |
| Onboarding and permission | The cat series, local-processing message and native Photos prompt set expectations. The demo is available before granting access. | The three pages repeat task instructions before the person can try them. The timing promise needs a real-library baseline. Denied access sends people to Settings, while the demo is less discoverable. Limited access needs a visible scope beside the results. |
| Scan, pause and resume | The compact monochrome animation explains comparison with a checkmark and has a single real status line. Pause and resume are distinct. The animation loops and lets the current round finish when the scan ends. | A returning user needs to know whether the last scan finished, found nothing new, is waiting for iCloud or skipped some items. When a scan only partly covers the library, make the remaining work visible after returning to Library. Keep the real count prominent with Reduce Motion and at 100% while grouping. |
| Library | One dashboard contains similar groups, blurry or dark photos, videos and screenshots. The current header separates the resume action from the estimated total. Unknown estimates have words in place of a dash. | The total can show known bytes while a category still has unknown sizes. The seeded screenshot shows “≈ 244 MB” while Similar photos says “Size unknown”, but the total does not identify its partial coverage. “Freed so far” also reads like available iPhone storage although originals may still be in Recently Deleted. The scanned count includes videos while its label says photos. |
| Similar photos and bulk review | The list supports quick decisions. Tapping a card or its strip opens the same Compare flow, while the sage action keeps the suggestion. Groups already have a useful review order. | The persistent Keep all suggestions button is more prominent than the per-group actions and repeats the suggestion language at a larger scale. The list shows its first 30 groups and reveals more after decisions. Test whether users with large libraries can reach a specific later group. The thumbnail flight briefly crosses the tabs in a test capture. |
| Compare and Zoom | A large image and scrubber give the photo priority. Full-screen Zoom exposes the whole shot, and the draft can keep several. | The same small checkmark carries several meanings across the list and Compare. The clearest summary is the count in Save, after the user has already made decisions. An upward swipe saves a group and advances. In a group with a protected photo before the recommendation, the opening position can land on that protected photo. A user who unmarks the last editable shot can get the default suggestion again on re-entry before saving. |
| Cleanup | The three categories share a grid and bulk controls. Video tiles already show duration and size. Favorites and edited media are protected. | Long press hides the primary way to open an individual preview. “Preview selected” opens only the first selected item, and the video preview uses a still. Blurry and dark photos start selected, which raises the cost of overlooking a meaningful image. “Clear” does not tell the user where the selection goes. |
| Ready to clear, confirmation and summary | One queue holds pending items, thumbnails show what is leaving, and Put back is available. Actual deletion uses the Photos confirmation after revalidation. The summary explains Recently Deleted. | Put back operates on a whole group. Thumbnails offer no full-size check or per-item correction here. The first-batch action can show total queue bytes, and the selector can admit more than 500 items when the first cleanup group exceeds the cap. The queue and summary label mixed media as photos. |
| Settings, demo and beta | Similarity, permissions, reset, privacy, alerts and beta feedback are grouped. Reset and replacing review progress with demo content have confirmations. | Make the effect of a similarity change predictable, especially for drafts and queued items. Separate the useful sample library from the real-library path. Preserve the recognizable Studio palette and existing logo as other screens are aligned. |

## Delivery roadmap

**P0 · Before expanding the beta**

Status, 06 December 2026: items 1–3 are implemented (see `CHANGELOG.md` and `docs/decisions.md`). Still open from item 3: a separate state for iCloud skips beyond the count, and on-device checks of limited access, permission recovery and relaunch with a pending journal.

1. **Make the queue and the batch match.** Use a single data source for the next confirmation count and estimated bytes. Show queue totals separately when there is a remainder. Use “items” for mixed media. Split an oversized cleanup group into safe batches while preserving its unprocessed items. Keep journal writes, revalidation, protected-photo rules and system confirmation in the deletion path.
   - **Ready when** confirming a batch of 500 from 501 or more targets exactly the stated items and leaves the rest visible. A cancelled or blocked confirmation never appears as a successful deletion. Test a changed photo, a newly protected item, limited access and a relaunch with a pending journal.
2. **Make every Library number explain itself.** Distinguish known subtotals from full estimates, potential space from media already moved out of the library, and photos from videos. Keep the recently deleted explanation next to the number it qualifies. Example copy for testing includes “≈ 244 MB estimated so far” and “48 MB in items Pixora removed”.
   - **Ready when** a mixed fixture with one unsized category, a queued batch and earlier deletions stays understandable before and after size measurement. A person can identify the largest opportunity and explain when device storage changes.
3. **Keep the next step visible after every scan.** Show the result of the last scan in one place near the header. Cover first success, nothing new, limited access, partial completion, iCloud skips and errors. Pair the state with one next action, such as **Continue scan**, **Manage access**, or **Review similar photos**. Surface **Try the demo** in the denied state.
   - **Ready when** a new or returning user can say what was scanned and act without visiting Settings to decode the result. Test full, limited and denied access, permission recovery, pause, resume, relaunch and a quick incremental scan on a phone.

**P1 · Improve the core review flow**

Status, 06 December 2026: from item 4, card outcomes and the Keep all scope and weight are done; item 5 is done (Compare opens on the suggestion and reopens on the last photo, states have words, a draft with every mark cleared is kept, only Save saves). Pagination past 30 groups is done (Show more). From item 6, the corner preview button, paging through the selection, video playback and unselected blurry photos with reasons are done. Ready to clear opens an item at full size and keeps it alone. Item 7: the new screens are in the accessibility audit and a largest-text test, the layout faults it found are fixed, and timing marks are in place. Still open: measuring warm Library → Similar photos → Compare and thumbnail loading on the iPhone with Instruments before setting a target, a VoiceOver pass on the phone, and on-device checks of video playback from iCloud.

4. **Make the first group easy to decide.** Keep one Similar photos list and the card tap to Compare. Put **Keep suggested** and **Compare** next to the group outcome, such as which count goes to Ready to clear. Preview the scope of **Keep all suggestions** before confirmation and give it secondary visual weight. Check whether explicit pagination or a lightweight position control is needed beyond 30 groups.
   - **Ready when** a first-time tester can keep one suggestion, enter Compare for another group, and predict what the bulk action does. The queue badge stays readable and motion avoids obscuring tabs or the next action.
5. **Make Compare and Zoom share one choice model.** Start at the suggested shot when the group has no draft. Restore the inspected frame and draft on re-entry. Show distinct labels for **Suggested**, **Kept**, **Protected** and **To clear**. Give Save a readable decision summary. Make the button the discoverable path, and verify or remove the upward-save shortcut if it is triggered unintentionally.
   - **Ready when** the user can keep two photos, zoom, return at the same position, change the selection and predict the exact queue count. Add a group with a protected photo before the suggested shot and a draft with only protected items marked.
6. **Give cleanup and queue a reliable preview.** Add a visible way to inspect an item without changing selection. Rename **Preview selected** to match the behavior or let users move through all selected items. Add video playback with loading and retry states. Explain why an item was suggested for blurry or dark cleanup and test a safer initial selection. Let the queue open a selected item at full size and correct it or take the user to the affected group.
   - **Ready when** a tester can watch a large video, keep it, queue a different one and correct a mistake before confirmation. Test mixed queue labels, protected items, iCloud and a long list of screenshots.
7. **Polish accessibility and perceived speed alongside each screen.** Keep black for primary actions, sage for recommendations, and red for deletion. Use the existing system type hierarchy, consistent outline icons, and text alongside state colors. Use the existing derived-state cache and benchmark the Release build on the owner’s iPhone with a large library.
   - **Ready when** changed screens pass the accessibility audit, VoiceOver conveys counts and actions, key actions can be reached at the largest text size, and Reduce Motion retains an equivalent static experience. Measure warm Library → Similar photos → Compare transitions and thumbnail loading separately before setting a latency target.

**P2 · After the first beta evidence**

8. **Refine onboarding and Settings.** Prototype a shorter onboarding that brings forward the result, one safety promise and the permission choice. Clarify what changing similarity can affect and wire the explanation to the actual grouping behavior. Keep advanced tools secondary.
   - **Ready when** the shorter flow improves time to the first meaningful decision while permission understanding and safety comprehension hold.
9. **Validate higher-effort additions.** Use sessions to decide whether on-demand reasons for a suggestion, a different comparison mode or any additional filter earns space. Keep the free beta and the current on-device scope through this design pass. Follow the product plan for later localization, monetization and AI work.

## How to validate the roadmap

Run five to eight short moderated sessions covering a first scan, a difficult group with several valid keepers, and a cleanup batch with a mistake to correct. Ask testers to explain what is queued and when storage is recovered. Compare with the current build before turning observations into beta targets. Use the product plan’s existing first-group and first-deletion measures, and keep usage sharing optional. App events do not establish whether someone later restores a photo in Recently Deleted.

**Suggested implementation order**

1. Library and queue terminology, precise batch accounting, and oversized-batch safety.
2. Scan result and permission states, then the first review and Compare controls.
3. Cleanup preview, video playback and item-level corrections in the queue.
4. Onboarding experiments and broader polish informed by beta sessions.

## Source map

- Entry and results · [Onboarding](../ios/Pixora/Onboarding.swift), [root navigation](../ios/Pixora/PixoraApp.swift), [Library dashboard](../ios/Pixora/LibraryHome.swift), [scan UI](../ios/Pixora/StudioStyle.swift).
- Review and cleanup · [group cards](../ios/Pixora/GroupLists.swift), [Compare](../ios/Pixora/GroupCompare.swift), [Zoom](../ios/Pixora/GroupZoom.swift), [cleanup](../ios/Pixora/Cleanup.swift), [queue and summary](../ios/Pixora/ClearQueue.swift).
- Safety and validation · [deletion batches](../ios/Pixora/LibraryStore+Deletion.swift), [PhotoKit revalidation](../ios/Pixora/PhotoLibrary.swift), [UI tests](../ios/PixoraUITests/PixoraUITests.swift), [Home performance tests](../ios/PixoraTests/HomePerformanceTests.swift), [product roadmap](product-plan.md#12-roadmap).
