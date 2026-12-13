#!/usr/bin/env bash
# Rebuilds the modelled weapons (phase 2b) from the scripts: Blender -> import -> Godot scenes -> import.
# Usage: tools/build_weapons.sh [name,name]   (no argument: every weapon). See docs/ASSET_PIPELINE.md 3.7.
# The Blender bake runs on the CPU (ray casting against the weapon itself); the Godot steps run headless.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ONLY="${1:-}"
if [[ -n "$ONLY" ]]; then
	blender -b --factory-startup --python-exit-code 1 --python tools/blender/build_weapons.py -- --only "$ONLY"
else
	blender -b --factory-startup --python-exit-code 1 --python tools/blender/build_weapons.py
fi
godot --headless --path . --import
if [[ -n "$ONLY" ]]; then
	godot --headless --path . --script res://tools/build_weapon_scenes.gd -- "$ONLY"
else
	godot --headless --path . --script res://tools/build_weapon_scenes.gd
fi
godot --headless --path . --import
