#!/usr/bin/env bash
# Coordinate search of the guard of the sword alone (tools/measure_parry_ward.gd), one pass per process (the engine aborts after about 5 500 units
# created and freed in one process: lot `unit-churn-crash`). Usage: tools/search_parry_ward.sh [gx gy gz ax ay az]  (default: the pose of the .tres)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
pose=("$@")
for step in 0.2 0.12 0.06; do
	for pass in 1 2 3 4 5 6; do
		extra=()
		if [[ ${#pose[@]} -eq 6 ]]; then extra=(pose "${pose[@]}"); fi
		line=$(godot --headless --audio-driver Dummy --path . --script res://tools/measure_parry_ward.gd -- search step "$step" "${extra[@]}" 2>&1 | grep '^BEST')
		echo "step $step: $line"
		read -r _ gx gy gz ax ay az score body moved <<<"$line"
		pose=("$gx" "$gy" "$gz" "$ax" "$ay" "$az")
		if [[ "$moved" == "same" ]]; then break; fi
	done
done
echo "FINAL ${pose[*]}"
