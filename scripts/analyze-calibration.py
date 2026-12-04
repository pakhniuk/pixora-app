#!/usr/bin/env python3
"""Turn calibration labels from the iPhone app into similarity thresholds.

Copy the app's files from a connected iPhone first with `xcrun devicectl device copy from`, then:

    python3 scripts/analyze-calibration.py <folder with calibration-labels.json and scan-index.json>

Only numbers and opaque photo IDs are read. No image is needed.
"""
import base64
import json
import math
import struct
import sys
from pathlib import Path

ORDER = ["nearCopies", "verySimilar", "sameMoment", "sameScene", "different"]
CURRENT = {"nearCopies": 0.03, "verySimilar": 0.10, "sameMoment": 0.2, "sameScene": 0.35}


def f_beta(tp, fp, fn, beta=0.5):
    # F0.5 weighs precision higher: wrongly merging two different photos costs more than missing a match.
    if tp == 0:
        return 0.0
    p, r = tp / (tp + fp), tp / (tp + fn)
    return (1 + beta**2) * p * r / (beta**2 * p + r)


def best_threshold(labels, level):
    """Threshold that best separates pairs at least as alike as `level` from the rest."""
    rank = ORDER.index(level)
    points = [(l["distance"], ORDER.index(l["likeness"]) <= rank) for l in labels]
    positives = sum(p for _, p in points)
    if positives == 0 or positives == len(points):
        return None
    best = None
    for cut in sorted({d for d, _ in points}):
        tp = sum(p and d <= cut for d, p in points)
        fp = sum(not p and d <= cut for d, p in points)
        fn = positives - tp
        score = f_beta(tp, fp, fn)
        precision = tp / (tp + fp) if tp + fp else 0
        if best is None or score > best[1]:
            best = (cut, score, precision, tp / positives)
    return best


def evaluate(labels, level, cut):
    rank = ORDER.index(level)
    tp = sum(l["distance"] <= cut and ORDER.index(l["likeness"]) <= rank for l in labels)
    fp = sum(l["distance"] <= cut and ORDER.index(l["likeness"]) > rank for l in labels)
    fn = sum(l["distance"] > cut and ORDER.index(l["likeness"]) <= rank for l in labels)
    precision = tp / (tp + fp) if tp + fp else float("nan")
    recall = tp / (tp + fn) if tp + fn else float("nan")
    return precision, recall


def local_pick(a, b):
    """Mirror of BestShot.choose for two photos, kept simple: which one wins, and the margin."""
    qa, qb = a["features"]["quality"], b["features"]["quality"]
    people = max(qa.get("faceArea", 0), qb.get("faceArea", 0)) >= 0.02

    def norm(key, default=0.0):
        x, y = qa.get(key, default) or default, qb.get(key, default) or default
        return (0.5, 0.5) if abs(x - y) < 1e-9 else ((1.0, 0.0) if x > y else (0.0, 1.0))

    s, e, ae, fq = norm("sharpness"), norm("exposure"), norm("aesthetics"), norm("faceQuality")
    eyes = (qa.get("eyesOpen", 1) if qa.get("eyesOpen") is not None else 1,
            qb.get("eyesOpen", 1) if qb.get("eyesOpen") is not None else 1)
    scores = []
    for i, q in enumerate((qa, qb)):
        crop, util = (1 if q.get("cropped") else 0), (0.15 if q.get("isUtility") else 0)
        if people:
            scores.append(0.25 * fq[i] + 0.2 * eyes[i] + 0.2 * s[i] + 0.1 * e[i] + 0.1 * ae[i] + 0.05 * (1 - crop) - util)
        else:
            scores.append(0.3 * s[i] + 0.2 * e[i] + 0.25 * ae[i] + 0.1 * (1 - crop) - util)
    return ("first" if scores[0] >= scores[1] else "second"), abs(scores[0] - scores[1])


def main(folder):
    folder = Path(folder)
    labels = json.loads((folder / "calibration-labels.json").read_text())
    shots = {s["id"]: s for s in json.loads((folder / "scan-index.json").read_text())["shots"]}
    print(f"{len(labels)} labelled pairs")
    for level in ORDER:
        ds = sorted(l["distance"] for l in labels if l["likeness"] == level)
        if ds:
            print(f"  {level:12} n={len(ds):3}  distance min {ds[0]:.3f}  median {ds[len(ds)//2]:.3f}  max {ds[-1]:.3f}")

    print("\nThresholds (a pair groups when its distance is at or below the threshold):")
    print(f"  {'level':12} {'current':>8} {'precision':>10} {'recall':>7}   {'suggested':>9} {'precision':>10} {'recall':>7}")
    for level in ORDER[:-1]:
        p, r = evaluate(labels, level, CURRENT[level])
        best = best_threshold(labels, level)
        suggested = f"{best[0]:9.3f} {best[2]:10.2f} {best[3]:7.2f}" if best else f"{'n/a':>9}"
        print(f"  {level:12} {CURRENT[level]:8.3f} {p:10.2f} {r:7.2f}   {suggested}")

    judged = [l for l in labels if l.get("better") in ("first", "second")]
    equal = sum(l.get("better") == "equal" for l in labels)
    agree, rows = 0, []
    for l in judged:
        a, b = shots.get(l["firstID"]), shots.get(l["secondID"])
        if not a or not b or not (a.get("features") or {}).get("quality") or not (b.get("features") or {}).get("quality"):
            continue
        pick, margin = local_pick(a, b)
        agree += pick == l["better"]
        rows.append((margin, pick == l["better"]))
    if rows:
        print(f"\nBest shot: the on-device pick matches yours in {agree} of {len(rows)} pairs ({agree / len(rows):.0%}); "
              f"{equal} pairs you rated as equally good.")
        rows.sort()
        half = len(rows) // 2
        low, high = rows[:half], rows[half:]
        if low and high:
            print(f"  agreement when the score margin is small: {sum(ok for _, ok in low) / len(low):.0%}, "
                  f"when it is large: {sum(ok for _, ok in high) / len(high):.0%}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
