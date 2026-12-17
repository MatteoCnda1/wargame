#!/usr/bin/env python3
"""Builds the soldier body assets of the game (lot `mpfb2-body`, docs/ASSET_PIPELINE.md 3.1):

    python3 -I tools/build_soldier_body.py [--skip-blender] [--skip-skins]

1. `blender5 ... tools/blender/mpfb_soldier.py` writes `assets/models/characters/mpfb/soldier_body.glb` (the armature, three levels of detail of
   the skin, of the clothes and of the face parts), `face_atlas.png` and `soldier_body_report.json` (the measurements the tests read);
2. the skins (CC0: MPFB's `makehuman_system_assets` and the pack `skins02`, installed in the data folder of the MPFB extension) are copied as JPEG
   (quality 92, 2048 x 2048) into `assets/models/characters/mpfb/skins/` and a `StandardMaterial3D` is written next to each;
3. the face material (atlas, alpha scissor) and the cloth material (linen, tinted per army by `ArmyTint`).

Then (Godot): `godot --headless --path . --script res://tools/setup_mannequin_import.gd` and `godot --headless --path . --import`.
Nothing here is random: the same Blender and the same packs give the same files.
"""
import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "models" / "characters" / "mpfb"
MPFB_DATA = Path.home() / ".config/blender/5.2/extensions/.user/user_default/mpfb/data/skins"

# name of the material file -> (folder of the skin in MPFB's data, diffuse texture, pack, weight in the draw)
# 14th-15th century armies of Western Europe: mostly light skins, a few darker ones (decision of 16/12/2026, GDD 14: varied skins).
SKINS = (
	("young_caucasian_male", "young_lightskinned_male_diffuse.png", "makehuman_system_assets", 3.0),
	("young_caucasian_male2", "young_lightskinned_male_diffuse2.png", "makehuman_system_assets", 3.0),
	("middleage_caucasian_male", "middleage_lightskinned_male_diffuse.png", "makehuman_system_assets", 3.0),
	("old_caucasian_male", "old_lightskinned_male_diffuse.png", "makehuman_system_assets", 1.0),
	("toigo_light_skin_male_bronze", "young_lightskinned_male_diffuse_Bronze.png", "skins02", 2.0),
	("toigo_light_skin_male_freckles", "young_lightskinned_male_diffuse_Freckles.png", "skins02", 1.0),
	("toigo_light_skin_male_ginger", "young_lightskinned_male_diffuse_Ginger.png", "skins02", 1.0),
	("mindfront_aksel_skin", "Aksel_Skin_diffuse.png", "skins02", 1.0),
	("onlytheghosts_old_eurasian_male", "old_eurasian_male_diffuse.png", "skins02", 1.0),
	("young_african_male", "young_darkskinned_male_diffuse.png", "makehuman_system_assets", 0.6),
	("middleage_asian_male", "middleage_lightskinned_male_diffuse2.png", "makehuman_system_assets", 0.6),
)

SKIN_MATERIAL = """[gd_resource type="StandardMaterial3D" load_steps=2 format=3]

[ext_resource type="Texture2D" path="res://assets/models/characters/mpfb/skins/{name}.jpg" id="1_skin"]

[resource]
resource_name = "{name}"
albedo_texture = ExtResource("1_skin")
roughness = 0.64
metallic_specular = 0.4
"""

FACE_MATERIAL = """[gd_resource type="StandardMaterial3D" load_steps=2 format=3]

[ext_resource type="Texture2D" path="res://assets/models/characters/mpfb/face_atlas.png" id="1_atlas"]

[resource]
resource_name = "Face"
transparency = 2
alpha_scissor_threshold = 0.5
albedo_texture = ExtResource("1_atlas")
roughness = 0.5
"""

CLOTH_MATERIAL = """[gd_resource type="StandardMaterial3D" load_steps=1 format=3]

[resource]
resource_name = "Cloth"
albedo_color = Color(0.82, 0.78, 0.68, 1)
roughness = 0.92
"""


def run_blender() -> None:
	OUT.mkdir(parents=True, exist_ok=True)
	command = ["blender5", "-b", "--factory-startup", "--python-exit-code", "1", "--python", str(ROOT / "tools/blender/mpfb_soldier.py"), "--",
			"--out", str(OUT / "soldier_body.glb"), "--atlas", str(OUT / "face_atlas.png"), "--report", str(OUT / "soldier_body_report.json")]
	subprocess.run(command, check=True, cwd=ROOT)


def build_skins() -> None:
	(OUT / "skins").mkdir(parents=True, exist_ok=True)
	for name, texture, pack, _weight in SKINS:
		source = MPFB_DATA / name / texture
		if not source.is_file():
			sys.exit(f"skin not found: {source} (is the pack '{pack}' installed? docs/ASSET_PIPELINE.md 3.1)")
		image = Image.open(source).convert("RGB")
		if image.size != (2048, 2048):
			sys.exit(f"{source}: {image.size}, expected 2048 x 2048")
		image.save(OUT / "skins" / f"{name}.jpg", quality=92, subsampling=0, optimize=True)
		(OUT / "skins" / f"{name}.tres").write_text(SKIN_MATERIAL.format(name=name), encoding="utf-8")
	(OUT / "face.tres").write_text(FACE_MATERIAL, encoding="utf-8")
	(OUT / "cloth.tres").write_text(CLOTH_MATERIAL, encoding="utf-8")
	manifest = [{"name": name, "pack": pack, "weight": weight} for name, _texture, pack, weight in SKINS]
	(OUT / "skins" / "skins.json").write_text(json.dumps(manifest, indent=1) + "\n", encoding="utf-8")


def main() -> None:
	parser = argparse.ArgumentParser()
	parser.add_argument("--skip-blender", action="store_true")
	parser.add_argument("--skip-skins", action="store_true")
	args = parser.parse_args()
	if not args.skip_blender:
		run_blender()
	if not args.skip_skins:
		build_skins()


if __name__ == "__main__":
	main()
