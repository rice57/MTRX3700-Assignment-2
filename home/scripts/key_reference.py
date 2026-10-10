#!/usr/bin/env python3
"""key_reference.py -- a bit-exact Python model of key_finder (R-V3), used to tune it and to check it.

For each picture (images/<name>.hex, 320x240 8-bit grey) and each edge detector it computes exactly
what the hardware computes:

  1-D       e(x,y) = 4*|p(x,y) - p(x-1,y)|                     columns 1..W-2 (key_finder drops W-1)
  Sobel     e(x,y) = |Gx| over the 3x3 window centred on (x,y)  columns 1..W-2, rows 1..H-2
  profile   P(x)   = sum of e(x,y) over rows Y0..Y1             (columns never written read 0)
  normalise R = floor(2^24 / max P)  (0 if max P < 256);  n(x) = min(255, P(x)*R >> 16)   [profile_norm]
  picker    a run is consecutive columns with n > thr_lo; a run whose largest n is > thr_hi gives one
            boundary at its largest column (the first, on a plateau); a boundary closer than min_gap to
            the previous one replaces it only if larger; at most NMAX are kept           [peak_hyst]
  lanes     lane l = (b[K0+l], b[K0+l+1]), valid if there are at least K0+NL+1 boundaries

Then it
  * checks the default thresholds, and scans each threshold with the other held at its default to
    report the range where every picture/detector still gives the same lanes with evenly spaced
    boundaries (no missing or extra boundary),
  * prints the boundaries, lanes and margins (weakest boundary kept, strongest bump dropped),
  * saves images/profiles_norm.png (the report figure: normalised profiles, both thresholds,
    boundaries, lanes),
  * writes images/key_expected.hex for tb_key_finder_pictures and tb_video_side, which check that the
    hardware finds exactly these boundaries. Layout, one hex value per line:
        thr_lo, thr_hi, min_gap, then for piano1/1-D, piano1/Sobel, piano2/1-D, piano2/Sobel:
        count, NMAX positions

Usage (from home/):
    python3 scripts/key_reference.py                         # defaults 24 / 104, min_gap 12
    python3 scripts/key_reference.py --lo 30 --hi 90         # try other thresholds
    python3 scripts/key_reference.py --no-plot

The R-V1/R-V2 version (single absolute threshold) is kept in not_for_submission/key_reference_rv1.py.
"""
import argparse
import os
import sys

import numpy as np

W, H = 320, 240
Y0, Y1 = 155, 205          # key_finder defaults: the band below the black keys
NMAX, NL, K0 = 32, 4, 1
DEF_LO, DEF_HI, DEF_GAP = 24, 104, 12      # thr_control / video_side defaults
RSH, NW, MIN_MAX = 24, 8, 256              # profile_norm
PICTURES = ["piano1", "piano2"]
DETECTORS = ["1-D", "Sobel"]
TOL = 0.25                 # an inner key may be 25 % wider or narrower than the median key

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


def normalise(P):
    """profile_norm, bit for bit."""
    m = int(P.max())
    r = 0 if m < MIN_MAX else (1 << RSH) // m
    n = (P.astype(np.int64) * r) >> (RSH - NW)
    return np.minimum(n, (1 << NW) - 1), m, r


def runs(n, lo):
    """Every run of columns with n > lo: (start, end, largest value, first column of it)."""
    out, start = [], None
    for c in range(W + 1):
        above = c < W and n[c] > lo
        if above and start is None:
            start = c
        if not above and start is not None:
            seg = n[start:c]
            out.append((start, c - 1, int(seg.max()), start + int(np.argmax(seg))))
            start = None
    return out


def pick(n, lo, hi, gap):
    """peak_hyst, bit for bit."""
    pos, val = [], []
    for (_, _, rmax, rpos) in runs(n, lo):
        if rmax <= hi:
            continue
        if pos and (rpos - pos[-1]) < gap:
            if rmax > val[-1]:
                pos[-1], val[-1] = rpos, rmax
        elif len(pos) < NMAX:
            pos.append(rpos)
            val.append(rmax)
    return pos


def lanes(pos):
    if len(pos) < K0 + NL + 1:
        return None
    return [(pos[K0 + l], pos[K0 + l + 1]) for l in range(NL)]


def even(pos):
    """True if every INNER key (all but the two end keys) is within TOL of the median key width.
    End keys are left out: the picture edge can cut them off (piano1) or they can be genuinely wider
    (piano2's rightmost key), and neither means a boundary is wrong. A missing boundary makes an inner
    key about 2x wide; an extra one makes two keys about 0.5x."""
    if len(pos) < K0 + NL + 1:
        return False
    d = np.diff(pos)[1:-1]
    m = np.median(d)
    return bool(np.all(np.abs(d - m) <= TOL * m))


def ranges(values):
    out = []
    for v in values:
        if out and v == out[-1][1] + 1:
            out[-1][1] = v
        else:
            out.append([v, v])
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--lo", type=int, default=DEF_LO, help=f"low threshold, 0..255 (default {DEF_LO})")
    ap.add_argument("--hi", type=int, default=DEF_HI, help=f"high threshold, 0..255 (default {DEF_HI})")
    ap.add_argument("--min-gap", type=int, default=DEF_GAP, help=f"minimum boundary spacing (default {DEF_GAP})")
    ap.add_argument("--no-plot", action="store_true", help="do not write images/profiles_norm.png")
    args = ap.parse_args()
    lo, hi, gap = args.lo, args.hi, args.min_gap
    if not (0 <= lo <= hi <= 255):
        sys.exit("need 0 <= lo <= hi <= 255 (thr_control keeps thr_lo <= thr_hi)")

    combos = [(name, det) for name in PICTURES for det in DETECTORS]
    raw, norm = {}, {}
    print(f"rows {Y0}..{Y1} ({Y1 - Y0 + 1} rows), thr_lo {lo} ({lo / 255:.2f}), thr_hi {hi} ({hi / 255:.2f}), "
          f"min_gap {gap}, K0 {K0}")
    for name in PICTURES:
        p = load_hex(name)
        for det, fn in (("1-D", edges_1d), ("Sobel", edges_sobel)):
            P = profile(fn(p))
            n, m, r = normalise(P)
            raw[(name, det)], norm[(name, det)] = P, n
            print(f"  {name:7s} {det:5s}  profile max {m:6d}  R = {r:6d}")

    # ---- results at the chosen thresholds ----
    results = {c: pick(norm[c], lo, hi, gap) for c in combos}
    print(f"\nat thr_lo = {lo}, thr_hi = {hi}, min_gap = {gap}:")
    all_ok = True
    for c in combos:
        pos = results[c]
        L = lanes(pos)
        ok = even(pos) and L is not None
        all_ok &= ok
        rs = runs(norm[c], lo)
        kept = [r[2] for r in rs if r[2] > hi]
        dropped = [r[2] for r in rs if r[2] <= hi]
        print(f"  {c[0]:7s} {c[1]:5s} {len(pos):2d} boundaries: {pos}   [{'ok' if ok else 'CHECK'}]")
        print(f"                  lanes: {L if L else 'NOT VALID (too few boundaries)'}")
        print(f"                  weakest run kept {min(kept) if kept else '-'}, "
              f"strongest run dropped {max(dropped) if dropped else '-'} (of 255)")

    # ---- how far can each threshold move before the lanes change? ----
    ref = {c: lanes(results[c]) for c in combos}

    def good(l, h):
        for c in combos:
            pos = pick(norm[c], l, h, gap)
            if not even(pos) or lanes(pos) != ref[c]:
                return False
        return True

    if all_ok:
        hi_ok = [h for h in range(lo, 256) if good(lo, h)]
        lo_ok = [l for l in range(0, hi + 1) if good(l, hi)]
        print(f"\nwith thr_lo = {lo}, these thr_hi give the same lanes in all four: "
              + ", ".join(f"{a}..{b}" for a, b in ranges(hi_ok)))
        print(f"with thr_hi = {hi}, these thr_lo give the same lanes in all four: "
              + ", ".join(f"{a}..{b}" for a, b in ranges(lo_ok)))
        print("one setting reads both pictures with both detectors: YES")
    else:
        print("\nthese thresholds do NOT read every picture/detector: try other --lo/--hi")

    # ---- expected values for the testbenches ----
    out = os.path.join(IMAGES, "key_expected.hex")
    with open(out, "w") as fh:
        fh.write(f"{lo:05X}\n{hi:05X}\n{gap:05X}\n")
        for c in combos:
            pos = results[c]
            fh.write(f"{len(pos):05X}\n")
            for i in range(NMAX):
                fh.write(f"{pos[i] if i < len(pos) else 0:05X}\n")
    print(f"\nwrote {out} (thresholds, min_gap and the boundaries the hardware must find)")
    if (lo, hi) != (DEF_LO, DEF_HI):
        print(f"NOTE: tb_video_side expects the defaults {DEF_LO}/{DEF_HI}; change DEF_LO/DEF_HI in "
              f"thr_control/video_side too if you adopt these")

    # ---- the report figure ----
    if not args.no_plot:
        try:
            import matplotlib
            matplotlib.use("Agg")
            import matplotlib.pyplot as plt
        except ImportError:
            print("matplotlib not installed: skipped images/profiles_norm.png")
            return
        # sized for HALF the report's text width (about 3.5 in), so it can sit beside the audio figure
        # and its fonts print at their real size (7 pt)
        plt.rcParams.update({"font.size": 7, "axes.titlesize": 7, "axes.labelsize": 7,
                             "xtick.labelsize": 6, "ytick.labelsize": 6, "legend.fontsize": 5.5,
                             "axes.linewidth": 0.6, "xtick.major.width": 0.6, "ytick.major.width": 0.6})
        fig, axes = plt.subplots(len(PICTURES), len(DETECTORS), figsize=(3.5, 2.8), sharex=True, sharey=True)
        x = np.arange(W)
        for i, name in enumerate(PICTURES):
            for j, det in enumerate(DETECTORS):
                ax = axes[i][j]
                n = norm[(name, det)]
                pos = results[(name, det)]
                L = lanes(pos)
                if L:
                    for l, (a, b) in enumerate(L):
                        ax.axvspan(a, b, color="tab:blue", alpha=0.10 if l % 2 else 0.20, lw=0)
                ax.plot(x, n, color="0.25", lw=0.5)
                ax.axhline(hi, color="tab:red", lw=0.7, label=f"thr_hi = {hi}")
                ax.axhline(lo, color="tab:orange", lw=0.7, label=f"thr_lo = {lo}")
                ax.plot(pos, n[pos], "o", ms=2, color="tab:green", label=f"{len(pos)} boundaries", zorder=6)
                ax.set_title(f"{name}, {det}", pad=2)
                ax.set_xlim(0, W - 1)
                ax.set_ylim(0, 300)
                ax.set_xticks([0, 100, 200, 300])
                ax.tick_params(labelbottom=True)       # column numbers on both rows (sharex hides the top row's)
                ax.set_yticks([0, 100, 200])
                # each panel keeps its own legend, drawn under the data and semi-transparent so it never
                # hides a boundary dot
                leg = ax.legend(loc="upper right", framealpha=0.75, borderpad=0.25, labelspacing=0.15,
                                handlelength=1.2, handletextpad=0.4, borderaxespad=0.2)
                leg.set_zorder(2)
                if i == len(PICTURES) - 1:
                    ax.set_xlabel("picture column x", labelpad=1)
                if j == 0:
                    ax.set_ylabel("profile / max", labelpad=1)
        fig.tight_layout(pad=0.3, h_pad=0.4, w_pad=0.4)
        png = os.path.join(IMAGES, "profiles_norm.png")
        fig.savefig(png, dpi=300)
        fig.savefig(os.path.join(IMAGES, "profiles_norm.pdf"))      # vector copy for LaTeX
        print(f"wrote {png} and profiles_norm.pdf")


if __name__ == "__main__":
    main()
