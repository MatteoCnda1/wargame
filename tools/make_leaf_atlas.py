#!/usr/bin/env python3
"""Compose foliage card textures from ambientCG leaf scans (CC0).

Usage: python3 -I tools/make_leaf_atlas.py <raw_dir>

Writes assets/textures/foliage/:
  oak_cluster.png   2048x1024 RGBA, two leafy twig clusters side by side
  conifer_sprays.png 1024x1024 RGBA, LeafSet019 sprays, darkened

Deterministic: the same seed gives the same images.
"""
import math
import os
import random
import sys

from PIL import Image, ImageEnhance

SEED = 1234
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures", "foliage")


def load_rgba(folder: str, name: str) -> Image.Image:
    color = Image.open(os.path.join(folder, f"{name}_1K-PNG_Color.png")).convert("RGB")
    alpha = Image.open(os.path.join(folder, f"{name}_1K-PNG_Opacity.png")).convert("L")
    color.putalpha(alpha)
    return color


def split_leaves(sheet: Image.Image, cols: int, rows: int) -> list[Image.Image]:
    w, h = sheet.size
    leaves = []
    for r in range(rows):
        for c in range(cols):
            cell = sheet.crop((c * w // cols, r * h // rows, (c + 1) * w // cols, (r + 1) * h // rows))
            box = cell.getchannel("A").getbbox()
            if box:
                leaves.append(cell.crop(box))
    return leaves


def tint(leaf: Image.Image, rng: random.Random) -> Image.Image:
    """Darker, varied greens: scanned leaves are lit flat and look pale on a tree."""
    rgb = leaf.convert("RGB")
    rgb = ImageEnhance.Brightness(rgb).enhance(rng.uniform(0.42, 0.62))
    rgb = ImageEnhance.Color(rgb).enhance(rng.uniform(1.0, 1.25))
    r, g, b = rgb.split()
    # Slight hue variation toward yellow or blue-green.
    shift = rng.uniform(-0.06, 0.06)
    r = r.point(lambda v: max(0, min(255, int(v * (1.0 + shift)))))
    b = b.point(lambda v: max(0, min(255, int(v * (1.0 - shift)))))
    out = Image.merge("RGB", (r, g, b))
    out.putalpha(leaf.getchannel("A"))
    return out


def draw_twig(canvas: Image.Image, leaves: list[Image.Image], rng: random.Random, origin: tuple, angle: float, length: float, count: int) -> None:
    """Leaves alternating along a twig that starts at `origin` (pixels) with `angle` (radians, 0 = up)."""
    for i in range(count):
        t = (i + 0.5) / count
        x = origin[0] + math.sin(angle) * length * t
        y = origin[1] - math.cos(angle) * length * t
        side = 1 if i % 2 == 0 else -1
        leaf = tint(rng.choice(leaves), rng)
        size = rng.uniform(95, 140) * (1.15 - 0.35 * t)
        scale = size / max(leaf.size)
        leaf = leaf.resize((max(1, int(leaf.width * scale)), max(1, int(leaf.height * scale))), Image.LANCZOS)
        # Leaf points away from the twig, tilted toward its tip.
        rot = -math.degrees(angle) - side * rng.uniform(35, 70)
        leaf = leaf.rotate(rot, resample=Image.BICUBIC, expand=True)
        px = int(x - leaf.width / 2 + side * math.cos(angle) * size * 0.35)
        py = int(y - leaf.height / 2 + side * math.sin(angle) * size * 0.35)
        canvas.alpha_composite(leaf, (max(px, 0), max(py, 0)))


def make_cluster(leaves: list[Image.Image], rng: random.Random, size: int) -> Image.Image:
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    for _ in range(11):
        base = (size * rng.uniform(0.35, 0.65), size * rng.uniform(0.8, 0.98))
        angle = rng.uniform(-0.9, 0.9)
        length = rng.uniform(0.5, 0.8) * size
        draw_twig(canvas, leaves, rng, base, angle, length, rng.randint(9, 12))
    return canvas


def bleed_edges(img: Image.Image) -> Image.Image:
    """Fill transparent pixels with the average leaf color so mipmaps do not get dark halos."""
    rgb = img.convert("RGB")
    alpha = img.getchannel("A")
    avg = rgb.resize((1, 1), Image.BOX, reducing_gap=None).getpixel((0, 0))
    opaque_avg = Image.new("RGB", img.size, avg)
    out = Image.composite(rgb, opaque_avg, alpha)
    out.putalpha(alpha)
    return out


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    leaves_dir = os.path.join(sys.argv[1], "leaves")
    rng = random.Random(SEED)
    os.makedirs(OUT_DIR, exist_ok=True)

    oak_sheet = load_rgba(os.path.join(leaves_dir, "LeafSet016_1K-PNG"), "LeafSet016")
    oak_leaves = split_leaves(oak_sheet, 3, 2)
    atlas = Image.new("RGBA", (2048, 1024), (0, 0, 0, 0))
    for k in range(2):
        atlas.alpha_composite(make_cluster(oak_leaves, rng, 1024), (k * 1024, 0))
    bleed_edges(atlas).save(os.path.join(OUT_DIR, "oak_cluster.png"))

    sprays = load_rgba(os.path.join(leaves_dir, "LeafSet019_1K-PNG"), "LeafSet019")
    rgb = ImageEnhance.Brightness(sprays.convert("RGB")).enhance(0.6)
    rgb.putalpha(sprays.getchannel("A"))
    bleed_edges(rgb).save(os.path.join(OUT_DIR, "conifer_sprays.png"))
    print("written to", os.path.normpath(OUT_DIR))
    return 0


if __name__ == "__main__":
    sys.exit(main())
