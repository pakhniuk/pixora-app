# Home UX review (2026-12-05)

A pass over Home, Ready to clear and Clean up with one goal: show only what helps the next decision. Findings come from the code and from the demo in the simulator (iPhone 16e).

## What stays

- **Deciding and deleting stay apart.** Groups wait in Ready to clear until the person deletes them (photo rule 5).
- **The iOS confirmation stays.** It is the last step of every deletion (photo rule 1).
- **The tray in the header stays.** It is visible from anywhere on Home, even after scrolling, and it bounces when photos arrive.

## Roadmap

### Step 1: one deletion flow (fix, done)

**Problem.** There are two ways to delete, and they behave differently:

- The tray in the header opens a review of the photos; the Delete button sits at the bottom of that review.
- The **Delete N photos** button on the Home card goes straight to an alert, with no review.

**Change.**

- Every Delete goes through the review sheet. The Home card's button opens the sheet; it no longer deletes.
- The sheet's bottom bar holds one red **Delete N photos** button and the space it frees. The iOS confirmation follows.
- Pixora's own "Delete N photos?" alert goes. After the review it is a third confirmation that says nothing new. Its text about Recently Deleted moves into the sheet as one line.
- **See what will be cleared** goes. It looks like neither a link nor a button, and the review is now always shown.

### Step 2: Home without repetition (fix, done)

**Continue scan wraps to two lines.** "Continue scan · 7,057 left" does not fit in half the width.

- The button says only **Continue scan**.
- The count moves into the line below it: "7,057 photos left. Best on Wi-Fi while charging."
- Both top pills get one line, with the text shrinking slightly before it wraps.

**The Ready to clear card repeats the tray.** The card shows a title, a count, a size, a red button and a link; the tray shows the same count.

- The card becomes one compact row: trash icon, "3 photos · 12 MB", and a **Review** button that opens the sheet.
- There is no red button on Home. The red action lives only in the sheet.

**Repeated counts and headings.**

- "Similar photos" at 37 pt takes a quarter of the screen. It becomes a normal section heading, or goes: the To review / Done picker already says what the list is.
- "2 to review" repeats "To review 2" in the picker. Only "frees about X" stays, on the picker's line.
- The hint "Tap the photos you don't need…" shows until the first decision, then hides.
- The footer "You're always in control of what stays." goes. Onboarding and every confirmation already say it.

**Two ways to open a group.**

- Both the group's title row (with a chevron) and the **Compare** button open Compare.
- The chevron goes. The title row stays tappable; the button is the visible way in.

**Keep all suggestions.**

- This full-width pill is a bulk action that looks the same as one group's button.
- It moves to the end of the list, or into a "⋯" menu beside the picker.

### Step 3: Clean up and Ready to clear sheets (polish)

**Clean up.**

- "Library" above "Clean up" and the line "Choose a category to review." go.
- Each row shows what is waiting ("214 screenshots · 1.3 GB") instead of only "All sorted" or a status.
- The Home **Clean up** button shows a count when something is waiting.

**Ready to clear.**

- The title appears twice: as the heading, and again in the bottom card. The bottom bar keeps only the button and the size.
- "Put back for review" becomes a smaller text button, so it does not compete with Delete.

### Step 4: one type scale and button hierarchy (consistency)

**Type scale.** Today there are seven sizes: 42, 37 and 30 pt headings, plus title3, headline, subheadline and caption. They come down to four, all with Dynamic Type:

| Role | Style |
|---|---|
| Screen title | `largeTitle` |
| Section | `title3.semibold` |
| Body | `subheadline` |
| Note | `caption` |

**Buttons.** Today every pill looks the same: Scan again, Clean up, Keep all, Keep suggested and Compare. The hierarchy becomes:

| Kind | Look | Used for |
|---|---|---|
| Primary | Dark | The next step on the screen; at most one |
| Secondary | Grey pill | Other actions |
| Text button | Text only | Minor actions |
| Destructive | Red | Only inside the Ready to clear sheet |

On a group card, **Keep suggested** becomes the primary action and **Compare** stays secondary.

**Text.** Labels get shorter:

| Today | After |
|---|---|
| Keep suggested · 3 to clear | Keep best · clear 3 |
| 3 photos from 1 group | 3 photos · 12 MB |

## Not changing

- **The To review / Done picker.** Done is the only place to see what was decided and to undo it. It stays, without counts in the heading.
- **The thumbnails strip on group cards.** Tapping a photo to set it aside is the fastest path, and it needs the strip.

## Tests per step

- **Step 1:** UI tests for both entries reaching the same sheet, and a check that Home never deletes directly.
- **Step 2:** the existing audit run with the paused scan state and a large Dynamic Type size.
- **Every step:** `testAccessibilityAudit` covers the changed screens.
