# Decisions

Product and architecture decisions, newest first. Each one says what was decided, why, and what it changes. Add a new entry instead of editing an old one; when a decision is reversed, say so in the new entry and link the old one.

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
