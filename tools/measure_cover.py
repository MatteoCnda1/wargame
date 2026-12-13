#!/usr/bin/env python3
"""How much of the screen the bodies cover in first person (docs/TECH.md §5.2).

Reads the frames of tests/duel/first_person_contact.tscn rendered with FP_MEASURE=<mode>:
  <dir>/before_distance, after_distance : the red channel carries the distance to the camera
                                          (2 m = 1.0), blue = the opponent, green = the player's own body
  <dir>/before_colors, after_colors     : flat red (opponent) and green (own body), real materials
"before" has no fade, "after" has the proximity fade of the production tuning.

Usage: tools/measure_cover.py <dir> [--near 0.2] [--csv out.csv]
Prints the shares of the screen (percent of the pixels) and exits with 1 when, in the "after"
frames, any pixel of the opponent is nearer than --near metres to the camera.
"""
import argparse
import csv
import glob
import os
import sys

import numpy as np
from PIL import Image


def load(path):
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.float32) / 255.0


def to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def distance_masks(image):
    r, g, b = image[..., 0], image[..., 1], image[..., 2]
    # Only pixels of a pure tint count: on a silhouette the edge is a mix with the black background
    # (it darkens the distance channel and would read as "nearer").
    opponent = (b > 0.97) & (g < 0.03)
    own = (g > 0.97) & (b < 0.03)
    gear = (g > 0.97) & (b > 0.45) & (b < 0.55)
    return opponent, own, gear, to_linear(r) * 2.0


def color_masks(image):
    r, g, b = image[..., 0], image[..., 1], image[..., 2]
    return ((r > 0.97) & (g < 0.03) & (b < 0.03), (g > 0.97) & (r < 0.03) & (b < 0.03),
            (g > 0.97) & (r > 0.97) & (b < 0.03))


def frames(path):
    return sorted(glob.glob(os.path.join(path, "frame*.png")))


def blow_frames(path, count):
    """Frames (movie frame = 2 ticks) in which the player's blow is under way (WINDUP, ACTIVE, RECOVERY)."""
    frames_in_blow = set()
    if not path or not os.path.exists(path):
        return frames_in_blow
    for line in open(path):
        tick, player, _ = (int(v) for v in line.strip().split(","))
        if player in (1, 2, 3):
            frames_in_blow.add(min(count - 1, tick // 2))
    return frames_in_blow


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory")
    parser.add_argument("--near", type=float, default=0.2)
    parser.add_argument("--csv")
    parser.add_argument("--log", help="FP_LOG file of the scene (tick,player state,opponent state)")
    args = parser.parse_args()
    base = args.directory
    before = frames(os.path.join(base, "before_distance"))
    after = frames(os.path.join(base, "after_distance"))
    before_c = frames(os.path.join(base, "before_colors"))
    after_c = frames(os.path.join(base, "after_colors"))
    count = min(len(before), len(after), len(before_c), len(after_c))
    if count == 0:
        print("no frames", file=sys.stderr)
        return 2
    in_blow = blow_frames(args.log, count)
    rows = []
    for i in range(count):
        b_opp, b_own, b_gear, b_d = distance_masks(load(before[i]))
        a_opp, a_own, a_gear, a_d = distance_masks(load(after[i]))
        total = float(b_opp.size)
        bc_opp, bc_own, bc_gear = color_masks(load(before_c[i]))
        ac_opp, ac_own, ac_gear = color_masks(load(after_c[i]))
        rows.append({
            "frame": i,
            "blow": int(i in in_blow),
            "opp_nearest_m_before": float(b_d[b_opp].min()) if b_opp.any() else float("nan"),
            "opp_nearest_m_after": float(a_d[a_opp].min()) if a_opp.any() else float("nan"),
            "opp_under_near_before_%": float(np.count_nonzero(b_opp & (b_d < args.near))) / total * 100.0,
            "opp_under_near_after_%": float(np.count_nonzero(a_opp & (a_d < args.near))) / total * 100.0,
            "opp_cover_before_%": float(np.count_nonzero(bc_opp)) / total * 100.0,
            "opp_cover_after_%": float(np.count_nonzero(ac_opp)) / total * 100.0,
            "own_body_before_%": float(np.count_nonzero(bc_own)) / total * 100.0,
            "own_body_after_%": float(np.count_nonzero(ac_own)) / total * 100.0,
            "own_gear_before_%": float(np.count_nonzero(bc_gear)) / total * 100.0,
            "own_gear_after_%": float(np.count_nonzero(ac_gear)) / total * 100.0,
        })
    if args.csv:
        with open(args.csv, "w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=list(rows[0].keys()))
            writer.writeheader()
            writer.writerows(rows)

    def column(name, only_blow=False):
        return np.array([row[name] for row in rows if (not only_blow or row["blow"])], dtype=np.float64)

    print("frames: %d, of which in a blow: %d   (near = %.2f m)" % (count, len(in_blow), args.near))
    print("%-26s %20s %20s" % ("share of the screen, %", "before (max / mean)", "after (max / mean)"))
    for label, b, a, blow in (
        ("opponent nearer than %.2f m" % args.near, "opp_under_near_before_%", "opp_under_near_after_%", False),
        ("opponent (all)", "opp_cover_before_%", "opp_cover_after_%", False),
        ("own body, whole duel", "own_body_before_%", "own_body_after_%", False),
        ("own body, during blows", "own_body_before_%", "own_body_after_%", True),
        ("own sword+shield, blows", "own_gear_before_%", "own_gear_after_%", True),
    ):
        cb, ca = column(b, blow), column(a, blow)
        if cb.size:
            print("%-26s %9.2f / %6.2f %9.2f / %6.2f" % (label, np.nanmax(cb), np.nanmean(cb), np.nanmax(ca), np.nanmean(ca)))
    nearest = column("opp_nearest_m_before")
    nearest_after = column("opp_nearest_m_after")
    print("nearest opponent pixel: %.3f m without the fade, %.3f m with it" % (np.nanmin(nearest), np.nanmin(nearest_after)))
    ok = column("opp_under_near_after_%").max() == 0.0
    print("RESULT: opponent pixels nearer than %.2f m with the fade: %s" % (args.near, "none" if ok else "SOME"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
