#!/usr/bin/env python3
"""key_reference.py -- a bit-exact Python model of key_finder, used to tune it and to check it.

For each picture (images/<name>.hex, 320x240 8-bit grey) and each edge detector it computes exactly
what the hardware computes:

  1-D     e(x,y) = 4*|p(x,y) - p(x-1,y)|                    columns 1..W-2 (key_finder drops W-1)
  Sobel   e(x,y) = |Gx| over the 3x3 window centred on (x,y) columns 1..W-2, rows 1..H-2
  profile P(x)   = sum of e(x,y) over rows Y0..Y1           (columns never written read 0)
  picker  every centre x = 1..W-2 with P(x) > thr and P(x) >= both neighbours is a peak; a peak closer
          than min_gap to the last kept one replaces it only if it is larger; at most NMAX are kept
  lanes   lane l = (b[K0+l], b[K0+l+1]), valid if there are at least K0+NL+1 boundaries

Then it
  * scans the threshold and reports the range where every picture/detector gives evenly spaced
    boundaries (every key width within +-TOL of the median: no missing or extra boundary) and valid lanes,
  * prints the boundaries and lanes at the chosen threshold,
  * saves images/profiles.png (the report's Q2 profile figure: profile, threshold, boundaries, lanes),
  * writes images/key_expected.hex for tb_key_finder_pictures, which checks that the hardware finds
    exactly these boundaries. Layout, one hex value per line:
        thr, min_gap, then for piano1/1-D, piano1/Sobel, piano2/1-D, piano2/Sobel: count, NMAX positions

"""
import argparse
import os
import sys

import numpy as np

W, H = 320, 240
Y0, Y1 = 155, 205          # key_finder defaults: the band below the black keys
NMAX, NL, K0 = 32, 4, 1
PICTURES = ["piano1", "piano2"]
DETECTORS = ["1-D", "Sobel"]
TOL = 0.25                 # a key may be 25 % wider or narrower than the median key

HOME = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMAGES = os.path.join(HOME, "images")


def load_hex(name):
    path = os.path.join(IMAGES, name + ".hex")
    vals = [int(line, 16) for line in open(path) if line.strip()]
    if len(vals) != W * H:
        sys.exit(f"{path}: {len(vals)} values, expected {W * H}")
    return np.array(vals, dtype=np.int64).reshape(H, W)


def edges_1d(p):
    e = np.zeros_like(p)
    e[:, 1:] = 4 * np.abs(p[:, 1:] - p[:, :-1])
    e[:, W - 1] = 0                       # dropped in key_finder so both detectors write 1..W-2
    return e


def edges_sobel(p):
    e = np.zeros_like(p)
    gx = ((p[:-2, 2:] - p[:-2, :-2])          # row y-1: -1 0 +1
          + 2 * (p[1:-1, 2:] - p[1:-1, :-2])  # row y  : -2 0 +2
          + (p[2:, 2:] - p[2:, :-2]))         # row y+1: -1 0 +1
    e[1:-1, 1:-1] = np.abs(gx)
    return e


def profile(e):
    return e[Y0:Y1 + 1, :].sum(axis=0)


def pick(P, thr, min_gap):
    pos, val = [], []
    for c in range(1, W - 1):
        v = P[c]
        if v > thr and v >= P[c - 1] and v >= P[c + 1]:
            if pos and (c - pos[-1]) < min_gap:
                if v > val[-1]:
                    pos[-1], val[-1] = c, v
            elif len(pos) < NMAX:
                pos.append(c)
                val.append(v)
    return pos


def lanes(pos):
    if len(pos) < K0 + NL + 1:
        return None
    return [(pos[K0 + l], pos[K0 + l + 1]) for l in range(NL)]


def even(pos):
    """True if every INNER key (all but the two end keys) is within TOL of the median key width.
    The end keys are left out: the picture edge can cut them off (piano1) or they can be genuinely
    wider (piano2's rightmost key is about 1.3x the others), and neither means a boundary is wrong.
    A missing boundary makes an inner key about 2x wide; an extra one makes two keys about 0.5x."""
    if len(pos) < K0 + NL + 1:
        return False
    d = np.diff(pos)[1:-1]
    m = np.median(d)
    return bool(np.all(np.abs(d - m) <= TOL * m))


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--thr", type=int, help="profile threshold (default: the middle of the working range)")
    ap.add_argument("--min-gap", type=int, default=12, help="minimum boundary spacing in columns (default 12)")
    ap.add_argument("--no-plot", action="store_true", help="do not write images/profiles.png")
    args = ap.parse_args()

    profiles = {}
    for name in PICTURES:
        p = load_hex(name)
        profiles[(name, "1-D")] = profile(edges_1d(p))
        profiles[(name, "Sobel")] = profile(edges_sobel(p))
    combos = [(n, d) for n in PICTURES for d in DETECTORS]

    print(f"rows {Y0}..{Y1} ({Y1 - Y0 + 1} rows), min_gap {args.min_gap}, K0 {K0}")
    for c in combos:
        print(f"  {c[0]:7s} {c[1]:5s}  profile max {int(profiles[c].max()):6d}")

    # ---- threshold scan: where does every combination give evenly spaced boundaries? ----
    top = int(max(P.max() for P in profiles.values()))
    step = 64
    good = [t for t in range(0, top, step)
            if all(even(pick(profiles[c], t, args.min_gap)) for c in combos)]
    ranges = []
    for t in good:
        if ranges and t == ranges[-1][1] + step:
            ranges[-1][1] = t
        else:
            ranges.append([t, t])
    if ranges:
        print("thresholds where all four give evenly spaced boundaries and valid lanes:")
        for a, b in ranges:
            print(f"  {a} .. {b}")
        widest = max(ranges, key=lambda r: r[1] - r[0])
        suggested = (widest[0] + widest[1]) // 2
        print(f"suggested thr = {suggested} (middle of the widest range)")
    else:
        suggested = None
        print("no single threshold gives evenly spaced boundaries for all four: tune rows or min_gap, "
              "or accept per-picture behaviour (R-V3 normalisation fixes this)")

    thr = args.thr if args.thr is not None else suggested
    if thr is None:
        thr = top // 4
        print(f"falling back to thr = {thr} (a quarter of the largest profile value)")

    # ---- results at the chosen threshold ----
    print(f"\nat thr = {thr} (0x{thr:05X}), min_gap = {args.min_gap}:")
    results = {}
    for c in combos:
        pos = pick(profiles[c], thr, args.min_gap)
        results[c] = pos
        L = lanes(pos)
        flag = "ok" if even(pos) else "CHECK: uneven spacing (missing or extra boundary?)"
        print(f"  {c[0]:7s} {c[1]:5s} {len(pos):2d} boundaries: {pos}   [{flag}]")
        print(f"                   lanes: {L if L else 'NOT VALID (too few boundaries)'}")

    # ---- expected values for tb_key_finder_pictures ----
    out = os.path.join(IMAGES, "key_expected.hex")
    with open(out, "w") as fh:
        fh.write(f"{thr:05X}\n{args.min_gap:05X}\n")
        for c in combos:
            pos = results[c]
            fh.write(f"{len(pos):05X}\n")
            for i in range(NMAX):
                fh.write(f"{pos[i] if i < len(pos) else 0:05X}\n")
    print(f"\nwrote {out} (thr, min_gap and the boundaries the hardware must find)")
    print(f"key_finder constants for the top level: thr = 20'd{thr}, min_gap = 9'd{args.min_gap}")

    # ---- the report figure ----
    if not args.no_plot:
        try:
            import matplotlib
            matplotlib.use("Agg")
            import matplotlib.pyplot as plt
        except ImportError:
            print("matplotlib not installed: skipped images/profiles.png")
            return
        fig, axes = plt.subplots(len(PICTURES), len(DETECTORS), figsize=(12, 6.5), sharex=True)
        x = np.arange(W)
        for i, name in enumerate(PICTURES):
            for j, det in enumerate(DETECTORS):
                ax = axes[i][j]
                P = profiles[(name, det)]
                pos = results[(name, det)]
                L = lanes(pos)
                if L:
                    for l, (a, b) in enumerate(L):
                        ax.axvspan(a, b, color="tab:blue", alpha=0.10 if l % 2 else 0.18, lw=0)
                ax.plot(x, P, color="0.25", lw=1)
                ax.axhline(thr, color="tab:red", lw=1, label=f"thr = {thr}")
                ax.plot(pos, P[pos], "o", ms=4, color="tab:green", label=f"{len(pos)} boundaries")
                ax.set_title(f"{name}, {det}", fontsize=10)
                ax.set_xlim(0, W - 1)
                ax.legend(fontsize=8, loc="upper right")
                if i == len(PICTURES) - 1:
                    ax.set_xlabel("picture column x")
                if j == 0:
                    ax.set_ylabel(f"edge sum, rows {Y0}-{Y1}")
        fig.suptitle("Column profiles, threshold and boundaries found (lanes shaded)", fontsize=11)
        fig.tight_layout()
        png = os.path.join(IMAGES, "profiles.png")
        fig.savefig(png, dpi=150)
        print(f"wrote {png}")


if __name__ == "__main__":
    main()
