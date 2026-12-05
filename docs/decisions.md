# Decisions

Product and architecture decisions, newest first. Each one says what was decided, why, and what it changes. Add a new entry instead of editing an old one; when a decision is reversed, say so in the new entry and link the old one.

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
