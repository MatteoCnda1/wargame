#!/usr/bin/env bash
# Rebuilds the modelled weapons (phase 2b) from the scripts: Blender -> import -> Godot scenes -> import.
# Usage: tools/build_weapons.sh [name,name]   (no argument: every weapon). See docs/ASSET_PIPELINE.md 3.7.
# BLENDER=<command> picks the Blender (default: `blender`, the system 4.3, which reproduces the committed .glb byte for byte;
# `blender5` is the 5.2 LTS of ~/.local/opt, see docs/ASSET_PIPELINE.md 3.4 before regenerating with it).
# The Blender bake runs on the CPU (ray casting against the weapon itself); the Godot steps run headless.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ONLY="${1:-}"
BLENDER="${BLENDER:-blender}"
if [[ -n "$ONLY" ]]; then
	"$BLENDER" -b --factory-startup --python-exit-code 1 --python tools/blender/build_weapons.py -- --only "$ONLY"
else
	"$BLENDER" -b --factory-startup --python-exit-code 1 --python tools/blender/build_weapons.py
fi
godot --headless --path . --import
if [[ -n "$ONLY" ]]; then
	godot --headless --path . --script res://tools/build_weapon_scenes.gd -- "$ONLY"
else
	godot --headless --path . --script res://tools/build_weapon_scenes.gd
fi
godot --headless --path . --import
