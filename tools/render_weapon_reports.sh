#!/usr/bin/env bash
# Renders the weapon sheets of phase 2b off screen (tools/render_offscreen.sh: virtual X display, nothing on the developer's screen,
# nothing played) with the studio of tools/preview/weapon_stage.gd, one GPU lock per render (/tmp/wargame-gpu.lock).
#
# Usage: tools/render_weapon_reports.sh <out_dir> [step ...]
#   steps: sheets   one turnaround sheet per weapon (<id>_sheet.jpg, 8 views)
#          row      every weapon in a row beside the mannequin (row.jpg)
#          close    close-ups of the materials and the details (close_*.jpg)
#          shields  heater and round shield side by side in two army colours (shields_two_armies.jpg)
#          bow      bow braced and drawn (bow_rest_drawn.jpg)
#          crossbow crossbow relaxed and spanned (crossbow_relaxed_spanned.jpg)
#          video    the tour of the row (weapons_tour.mp4)
# No step: all of them.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
OUT="${1:?output directory}"
shift || true
STEPS=("$@")
[[ ${#STEPS[@]} -gt 0 ]] || STEPS=(sheets row close shields bow crossbow video)
mkdir -p "$OUT"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/weapon-reports.XXXX")"
trap 'rm -rf "$WORK"' EXIT
STAGE=res://tools/preview/weapon_stage.tscn
HOLD=6
WARMUP=6

# capture <name> <views> -> frames in $WORK/<name>; environment variables (WEAPON_*) come from the caller
capture() {
	local name="$1" views="$2" frames=$(( WARMUP + $2 * HOLD + 1 ))
	rm -rf "$WORK/$name"
	flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture "$STAGE" "$WORK/$name" "$frames" 30 > "$WORK/$name.log" 2>&1
	if grep -q "SCRIPT ERROR" "$WORK/$name.log"; then
		echo "SCRIPT ERROR while rendering $name" >&2
		grep -B1 -A3 "SCRIPT ERROR" "$WORK/$name.log" | head -20 >&2
		return 1
	fi
}
sheet() { python3 -I tools/preview/make_sheet.py "$@" > /dev/null; }

has() { local s; for s in "${STEPS[@]}"; do [[ "$s" == "$1" ]] && return 0; done; return 1; }

IDS=(arming_sword longsword shield_heater shield_round pavise longbow crossbow cranequin arrow_bodkin arrow_barbed bolt arrow_bag mace axe spear halberd)

if has sheets; then
	for id in "${IDS[@]}"; do
		title="$(python3 -I -c "import json;print(json.load(open('assets/models/weapons/weapons_catalog.json'))['weapons']['$id']['title'])")"
		WEAPON_MODE=turn WEAPON_IDS="$id" WEAPON_ASPECT=0.78 capture "t_$id" 8
		sheet "$WORK/t_$id" "$OUT/${id}_sheet.jpg" --views 8 --cols 4 --title "$title" --width 2400 --crop-aspect 0.78
		echo "sheet $id"
	done
fi
if has row; then
	WEAPON_MODE=row capture row 2
	sheet "$WORK/row" "$OUT/row.jpg" --views 2 --cols 1 --width 2600 --title "Toutes les armes à côté du mannequin (en haut : mannequin, épées, masse, hache, boucliers ; en bas : arc, arbalète, munitions, hastes)"
	echo "row"
fi
if has close; then
	# id:Marker:distance:yaw:pitch
	WEAPON_MODE=close WEAPON_FOCUS="arming_sword:TraceGuard:0.45:20:12;arming_sword:Grip:0.30:30:20;pavise:ShieldCentre:1.1:15:10;shield_heater:ShieldCentre:0.9:25:12;crossbow:Nut:0.55:150:28;longbow:Grip:0.60:60:15;halberd:TraceGuard:0.9:20:10;arrow_barbed:Tip:0.28:35:15" capture close 8
	sheet "$WORK/close" "$OUT/close_materials.jpg" --views 8 --cols 4 --width 2400 --title "Matériaux et usure de près (acier, cuir, bois, peinture, corne)" \
		--labels "épée: garde et entailles,épée: poignée cuir,pavois: nervure,écu: bord cuir et rivets,arbalète: noix et rail,arc: poignée,hallebarde: douille,flèche: pointe à barbelures"
	echo "close"
fi
if has shields; then
	WEAPON_MODE=shields capture shields 3
	sheet "$WORK/shields" "$OUT/shields_two_armies.jpg" --views 3 --cols 3 --width 2600 --title "Écu et rondache, deux armées (bleue, rouge), blasons différents" --labels "face,3/4,dos"
	echo "shields"
fi
if has bow; then
	WEAPON_MODE=bow capture bow 4
	sheet "$WORK/bow" "$OUT/bow_rest_drawn.jpg" --views 4 --cols 2 --width 2400 --title "Arc long : au repos (corde tendue, sans flèche) et bandé à 71 cm avec une flèche bodkin" --labels "profil,3/4,3/4 opposé,main et empennage"
	echo "bow"
fi
if has crossbow; then
	WEAPON_MODE=crossbow capture crossbow 4
	sheet "$WORK/crossbow" "$OUT/crossbow_relaxed_spanned.jpg" --views 4 --cols 2 --width 2400 --title "Arbalète : corde au repos (sans carreau) et armée à la noix avec un carreau" --labels "arrière,dessus,3/4,noix et carreau"
	echo "crossbow"
fi
if has video; then
	NO_AUDIO=1 WEAPON_MODE=dolly tools/render_video.sh "$STAGE" 600 "$OUT" weapons_tour 30 3
	echo "video"
fi
ls -la "$OUT"
