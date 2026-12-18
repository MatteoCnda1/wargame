#!/usr/bin/env python3 -I
"""Converts the PNG renders of tests/ui/backdrop_render.tscn into the JPG backdrops
and vignettes used by the menus (assets/ui/backdrops/).

Usage: python3 -I tools/make_menu_backdrops.py <render_dir>
Render first: RESOLUTION=1920x1080 flock /tmp/wargame-gpu.lock tools/render_offscreen.sh \
  run res://tests/ui/backdrop_render.tscn 9000 -- --out <render_dir>
"""
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "ui" / "backdrops"
BACKDROPS = {"title": (1920, 1080), "menus": (1920, 1080), "loading": (1920, 1080)}
VIGNETTES = {"battle_01": (1280, 720), "training_ground": (1280, 720)}


def save(src: Path, dst: Path, size: tuple[int, int], quality: int) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    img = Image.open(src).convert("RGB")
    if img.size != size:
        img = img.resize(size, Image.LANCZOS)
    img.save(dst, "JPEG", quality=quality, optimize=True, progressive=True)
    print(f"{dst.relative_to(ROOT)} {size} {dst.stat().st_size // 1024} KiB")


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    src = Path(sys.argv[1])
    for name, size in BACKDROPS.items():
        save(src / f"{name}.png", OUT / f"{name}.jpg", size, 90)
    for name, size in VIGNETTES.items():
        save(src / f"vignette_{name}.png", OUT / "vignettes" / f"{name}.jpg", size, 88)
    return 0


if __name__ == "__main__":
    sys.exit(main())
