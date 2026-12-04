# Phase 0 results (1–3 December 2026)

Part of the [product plan](product-plan.md), phase 0 of the roadmap (section 12).

Everything below was measured on the owner's iPhone 13 Pro, on the owner's library of 4,681 photos. Photos did not leave the device, except for the AI test, which had separate consent.

## Scanning

| What | Result |
|---|---|
| Speed | **39.3 photos/s** after parallel scanning (4 photos at once, local first, iCloud in a second pass). Before that, 1.8 photos/s. Time: reading from Photos 27%, Vision analysis 73% |
| Heat | the phone did not get warm |
| Groups ("Very similar") | 801 groups, 2,089 photos, 1,288 extra shots (28% of the library); the largest group has 18 shots in 53 s |
| Feature print stability | changing the preview size shifts the distance by up to 0.04 (p99) and up to 0.11 (max); the "Near copies" threshold of 0.03 sits at the edge of this noise |
| Rescan | analyses only new and edited photos; removes deleted ones from the database |

## Deletion

Checked by hand on the device: **Delete** moves photos to Recently Deleted and closes the journal; **Don't Allow** changes nothing, and the group stays; the next scan sees 4,679 photos. iCloud sync was verified on 04.12.2026 ([CHANGELOG](../CHANGELOG.md)).

## Best shot and AI

The "Choose the better photo" test: 40 pairs (Pixora's current pick against another shot from the same group), 4 passes in different orders, with zoom up to 2,048 px. AI received 1,024 px, without location data, `store: false`, each pair twice in different orders.

| The owner's answers | Pairs |
|---|---|
| "equally good" every time | 17 |
| the same shot every time | 12 |
| the same shot in 3 of 4 passes, "equal" once | 3 |
| mixed | 8 |

| On the 12–15 pairs with a clear preference | Match |
|---|---|
| Pixora without AI (Vision signals) | 33–47% |
| gpt-5.6-luna | 63–71% |
| gpt-5.6-terra | 67–75% |

On the 17 "equal" pairs, Terra was never confident (both orders and high confidence), Luna was in 3. The test of all pairs cost less than $0.50. The sample is small: one pair changes the percentage by about 7 points.

An earlier test on 80 calibration pairs (512 px, choice "by taste"): without AI 57%, Luna 61%, Terra 66%.

## Conclusions for phase 1

1. **In half of the groups the owner does not care which shot stays.** The main action is to quickly "keep one, delete the rest", not to guess the best one precisely.
2. **Vision signals do not tell similar good shots apart.** Tuning the formula further makes no sense: the 65% on-device target is dropped.
3. **AI is better, but does not reach 80%.** Its most valuable ability is telling "doesn't matter" from "there is a difference". This is the basis for "Trust AI" in v1.1.
4. **The owner's decision (03.12.2026): a beta without AI.** The main action is "keep one, delete the rest", and where the difference matters, comparison with zoom. AI mode stays in v1.1, as in the roadmap; in the beta it is hidden.

Tools: `scripts/analyze-calibration.py` (thresholds), `scripts/ai-pair-test.py` (AI against the owner's answers).
