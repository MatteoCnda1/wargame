#!/usr/bin/env python3
"""Copy normalized vegetation texture maps from ignored Poly Haven downloads."""
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "scratchpad/raw_assets/models"
OUT = ROOT / "assets/models/vegetation/textures"
ASSETS = {
    "fern_02": ("diff",),
    "shrub_02": ("diff", "nor_gl", "arm"),
    "dry_branches_medium_01": ("diff", "nor_gl", "arm"),
    "dead_quiver_branch_01": ("diff", "nor_gl", "arm"),
    "tree_stump_01": ("diff", "nor_gl", "arm"),
}
SUFFIXES = {"diff": "albedo", "nor_gl": "normal", "arm": "orm"}


def main() -> int:
    for asset, maps in ASSETS.items():
        source = RAW / asset / "textures"
        for source_map in maps:
            matches = sorted(source.glob(f"*_{source_map}_1k.jpg"))
            if len(matches) != 1:
                raise RuntimeError(f"Expected one {source_map} texture for {asset}, got {matches}")
            target = OUT / f"{asset}_{SUFFIXES[source_map]}.jpg"
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(matches[0], target)
            print(f"{matches[0].relative_to(ROOT)} -> {target.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
