#!/usr/bin/env python3
"""Pack the weapon textures into the project (phase 2b, step 2 of docs/ASSET_PIPELINE.md section 3.7).

Reads the sets fetched by tools/fetch_weapon_textures.py and writes, in assets/textures/weapons/:
  <material>_albedo.jpg   colour (sRGB)
  <material>_normal.jpg   OpenGL normal map (Y+), the Godot convention
  <material>_orm.jpg      R = 1 (the ambient occlusion is baked per vertex by Blender), G = roughness, B = metalness
plus two textures drawn by this script (project property, no third party): blazon_atlas.png (the shield
charges as white masks, 4 x 2 cells) and feather.png (a fletching, alpha cut). Godot import settings are
written next to each file so that the first `godot --headless --path . --import` imports them correctly.

Every wood is turned so that its grain runs along V: the Blender scripts map V along the length of a
shaft, a stave or a blade. The normal map turns with it (a rotation of the XY components).

Usage: python3 -I tools/prepare_weapon_textures.py [raw_dir]   (default: scratchpad/raw_assets)
"""
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/textures/weapons"
SIZE = 1024

# material id -> (ambientCG set, quarter turns CCW to put the grain along V, albedo grade).
# The grade is (gain RGB, saturation) applied to the albedo; None keeps the photograph.
MATERIALS = {
	"yew": ("Wood081", 0, ((1.0, 0.92, 0.85), 1.0)),
	"walnut": ("Wood063", 1, ((0.85, 0.80, 0.78), 1.0)),
	"ash": ("Wood090A", 1, ((1.0, 0.96, 0.9), 1.0)),
	"oak": ("Wood049", 1, ((0.95, 0.9, 0.85), 1.0)),
	"paint_base": ("Wood094", 1, ((1.0, 0.98, 0.95), 0.25)),
	"horn": ("Wood090A", 1, ((1.05, 1.0, 0.86), 0.45)),
	"steel": ("Metal054A", 0, None),
	"iron": ("Metal038", 0, None),
	"leather_dark": ("Leather028", 0, None),
	"leather_tan": ("Leather029", 0, None),
	"linen": ("Fabric032", 0, ((1.0, 0.95, 0.84), 0.8)),
}

IMPORT_TEMPLATE = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.75
compress/hdr_compression=1
compress/normal_map={normal_map}
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
"""


def write_import(path: Path, normal_map: int, compress_mode: int = 2) -> None:
	import_file = path.with_name(path.name + ".import")
	if not import_file.exists():
		import_file.write_text(IMPORT_TEMPLATE.format(normal_map=normal_map).replace("compress/mode=2", f"compress/mode={compress_mode}"))


def load(path: Path) -> np.ndarray:
	image = Image.open(path).convert("RGB")
	if image.size != (SIZE, SIZE):
		image = image.resize((SIZE, SIZE), Image.LANCZOS)
	return np.asarray(image, dtype=np.float32) / 255.0


def save_jpg(array: np.ndarray, path: Path, quality: int) -> None:
	Image.fromarray(np.clip(array * 255.0 + 0.5, 0, 255).astype(np.uint8), "RGB").save(path, quality=quality, subsampling=0)


def grade(albedo: np.ndarray, gain: tuple, saturation: float) -> np.ndarray:
	luma = (albedo * np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)).sum(axis=2, keepdims=True)
	graded = luma + (albedo - luma) * saturation
	return np.clip(graded * np.array(gain, dtype=np.float32), 0.0, 1.0)


def turn_normal(normal: np.ndarray, quarter_turns: int) -> np.ndarray:
	"""Rotates an OpenGL normal map by quarter turns CCW: the pixels turn, and so do the XY components."""
	rotated = np.rot90(normal, quarter_turns, axes=(0, 1)).copy()
	for _ in range(quarter_turns % 4):
		x = rotated[..., 0] - 0.5
		y = rotated[..., 1] - 0.5
		rotated[..., 0] = 0.5 - y
		rotated[..., 1] = 0.5 + x
	return rotated


def prepare_materials(raw: Path) -> None:
	for material, (source, turns, grading) in MATERIALS.items():
		folder = raw / "weapons" / source
		maps = {kind: next(iter(sorted(folder.glob(f"*_{kind}.jpg"))), None) for kind in ("Color", "NormalGL", "Roughness", "Metalness")}
		if maps["Color"] is None or maps["NormalGL"] is None or maps["Roughness"] is None:
			raise RuntimeError(f"{source}: missing maps in {folder} (run tools/fetch_weapon_textures.py)")
		albedo = load(maps["Color"])
		normal = load(maps["NormalGL"])
		rough = load(maps["Roughness"])[..., 0]
		metal = load(maps["Metalness"])[..., 0] if maps["Metalness"] else np.zeros((SIZE, SIZE), np.float32)
		if grading is not None:
			albedo = grade(albedo, *grading)
		if turns:
			albedo = np.rot90(albedo, turns, axes=(0, 1)).copy()
			rough = np.rot90(rough, turns).copy()
			metal = np.rot90(metal, turns).copy()
			normal = turn_normal(normal, turns)
		orm = np.stack([np.ones_like(rough), rough, metal], axis=2)
		for name, array, quality, normal_flag in (("albedo", albedo, 90, 2), ("normal", normal, 95, 1), ("orm", orm, 92, 2)):
			target = OUT / f"{material}_{name}.jpg"
			save_jpg(array, target, quality)
			write_import(target, normal_flag)
		print(f"{material}: {source}, {turns} quarter turn(s)")


# --- The charges of the shields: white masks, 4 x 2 cells of 256 px -------------------------------------------------

def charge_polygons() -> list:
	"""The eight charges, as lists of polygons in a 0..1 cell (y down)."""
	def star(cx: float, cy: float, outer: float, inner: float, points: int, rotation: float = -90.0) -> list:
		out = []
		for i in range(points * 2):
			radius = outer if i % 2 == 0 else inner
			angle = math.radians(rotation + i * 180.0 / points)
			out.append((cx + radius * math.cos(angle), cy + radius * math.sin(angle)))
		return out
	return [
		# 0: Latin-less plain cross
		[[(0.40, 0.06), (0.60, 0.06), (0.60, 0.40), (0.94, 0.40), (0.94, 0.60), (0.60, 0.60), (0.60, 0.94), (0.40, 0.94), (0.40, 0.60), (0.06, 0.60), (0.06, 0.40), (0.40, 0.40)]],
		# 1: saltire
		[[(0.12, 0.04), (0.22, 0.04), (0.5, 0.34), (0.78, 0.04), (0.88, 0.04), (0.96, 0.12), (0.66, 0.5), (0.96, 0.88), (0.88, 0.96), (0.78, 0.96), (0.5, 0.66), (0.22, 0.96), (0.12, 0.96), (0.04, 0.88), (0.34, 0.5), (0.04, 0.12)]],
		# 2: chevron
		[[(0.04, 0.56), (0.5, 0.16), (0.96, 0.56), (0.96, 0.80), (0.5, 0.40), (0.04, 0.80)]],
		# 3: bend (diagonal band)
		[[(0.0, 0.14), (0.14, 0.0), (1.0, 0.86), (0.86, 1.0)]],
		# 4: fess (horizontal band)
		[[(0.0, 0.36), (1.0, 0.36), (1.0, 0.64), (0.0, 0.64)]],
		# 5: pale (vertical band)
		[[(0.36, 0.0), (0.64, 0.0), (0.64, 1.0), (0.36, 1.0)]],
		# 6: lozenge
		[[(0.5, 0.04), (0.84, 0.5), (0.5, 0.96), (0.16, 0.5)]],
		# 7: five-point mullet (star)
		[star(0.5, 0.54, 0.46, 0.19, 5)],
	]


def make_blazon_atlas() -> None:
	cell = 256
	supersample = 4
	atlas = Image.new("L", (cell * 4, cell * 2), 0)
	for index, polygons in enumerate(charge_polygons()):
		big = Image.new("L", (cell * supersample, cell * supersample), 0)
		draw = ImageDraw.Draw(big)
		for polygon in polygons:
			draw.polygon([(x * cell * supersample, y * cell * supersample) for x, y in polygon], fill=255)
		small = big.resize((cell, cell), Image.LANCZOS)
		atlas.paste(small, ((index % 4) * cell, (index // 4) * cell))
	target = OUT / "blazon_atlas.png"
	atlas.save(target)
	write_import(target, 2, compress_mode=0)  # lossless: the edge of a charge must stay clean
	print("blazon_atlas.png: 8 charges")


# --- The fletching: a goose feather, vane with barbs and a quill ---------------------------------------------------

def make_feather() -> None:
	width, height = 128, 512
	rng = np.random.default_rng(20261213)
	pixels = np.zeros((height, width, 4), np.uint8)
	spine_x = 12
	for y in range(height):
		t = y / (height - 1)  # 0 at the nock end of the feather (front), 1 at the tail
		# Profile of the vane: a quick rise, a long plateau, a soft tail.
		vane = (1.0 - (1.0 - min(t / 0.18, 1.0)) ** 2) * (1.0 - max(0.0, (t - 0.85) / 0.15) ** 1.6) * (width - spine_x - 4)
		for x in range(spine_x, spine_x + int(vane)):
			# Barbs lean towards the tail; their brightness varies along the feather.
			phase = (y * 0.9 + (x - spine_x) * 0.35)
			barb = 0.5 + 0.5 * math.sin(phase * 2.1)
			shade = 205 + int(40 * barb) - int(25 * ((x - spine_x) / max(vane, 1.0)))
			shade += int(rng.integers(-6, 7))
			pixels[y, x] = (shade, shade - 4, shade - 14, 255)
	for y in range(height):  # the quill, a little darker and thicker near the front
		for x in range(spine_x - 3, spine_x + 3):
			pixels[y, x] = (150, 140, 120, 255)
	image = Image.fromarray(pixels, "RGBA").filter(ImageFilter.GaussianBlur(0.4))
	target = OUT / "feather.png"
	image.save(target)
	write_import(target, 2, compress_mode=0)
	print("feather.png")


def main() -> int:
	raw = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT / "scratchpad/raw_assets"
	OUT.mkdir(parents=True, exist_ok=True)
	prepare_materials(raw)
	make_blazon_atlas()
	make_feather()
	return 0


if __name__ == "__main__":
	raise SystemExit(main())
