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
    opponent = (b > 0.5) & (g < 0.25)
    own = (g > 0.5) & (b < 0.25)
    return opponent, own, to_linear(r) * 2.0


def color_masks(image):
    r, g, b = image[..., 0], image[..., 1], image[..., 2]
    return (r > 0.5) & (g < 0.25) & (b < 0.25), (g > 0.5) & (r < 0.25) & (b < 0.25)


def frames(path):
    return sorted(glob.glob(os.path.join(path, "frame*.png")))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory")
    parser.add_argument("--near", type=float, default=0.2)
    parser.add_argument("--csv")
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
    rows = []
    for i in range(count):
        b_opp, b_own, b_d = distance_masks(load(before[i]))
        a_opp, a_own, a_d = distance_masks(load(after[i]))
        total = float(b_opp.size)
        bc_opp, bc_own = color_masks(load(before_c[i]))
        ac_opp, ac_own = color_masks(load(after_c[i]))
        near_b = float(np.count_nonzero(b_opp & (b_d < args.near))) / total
        near_a = float(np.count_nonzero(a_opp & (a_d < args.near))) / total
        rows.append({
            "frame": i,
            "opp_nearest_m_before": float(b_d[b_opp].min()) if b_opp.any() else float("nan"),
            "opp_nearest_m_after": float(a_d[a_opp].min()) if a_opp.any() else float("nan"),
            "opp_under_near_before_%": near_b * 100.0,
            "opp_under_near_after_%": near_a * 100.0,
            "opp_cover_before_%": float(np.count_nonzero(bc_opp)) / total * 100.0,
            "opp_cover_after_%": float(np.count_nonzero(ac_opp)) / total * 100.0,
            "own_cover_before_%": float(np.count_nonzero(bc_own)) / total * 100.0,
            "own_cover_after_%": float(np.count_nonzero(ac_own)) / total * 100.0,
        })
    if args.csv:
        with open(args.csv, "w", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=list(rows[0].keys()))
            writer.writeheader()
            writer.writerows(rows)

    def column(name):
        return np.array([row[name] for row in rows], dtype=np.float64)

    print("frames: %d   (near = %.2f m)" % (count, args.near))
    for name in ("opp_under_near_before_%", "opp_under_near_after_%", "opp_cover_before_%", "opp_cover_after_%", "own_cover_before_%", "own_cover_after_%"):
        data = column(name)
        print("%-26s max %6.2f   mean %6.2f   frames over 5%%: %d" % (name, np.nanmax(data), np.nanmean(data), int(np.count_nonzero(data > 5.0))))
    nearest = column("opp_nearest_m_before")
    print("nearest opponent pixel without fade: %.3f m (frame %d)" % (np.nanmin(nearest), int(np.nanargmin(nearest))))
    ok = column("opp_under_near_after_%").max() == 0.0
    print("RESULT: opponent pixels nearer than %.2f m with the fade: %s" % (args.near, "none" if ok else "SOME"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
