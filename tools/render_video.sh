#!/usr/bin/env bash
# Films a scene off screen and encodes an MP4 plus a contact sheet (JPG, 1600 px wide).
# Godot Movie Maker writes the mix of the audio buses next to the frames (frame.wav, Dummy driver:
# nothing is played); it is muxed into the MP4 as AAC unless NO_AUDIO=1.
#
# Usage: tools/render_video.sh <res://scene.tscn> <frames> <out_dir> <name> [fps=30] [sheet_rows=4]
#   -> <out_dir>/<name>.mp4 and <out_dir>/<name>_sheet.jpg
# The render holds the GPU lock (/tmp/wargame-gpu.lock): other sessions share the same GPU.
# Nothing is shown on the developer's screen (see tools/render_offscreen.sh) and nothing is played.
set -euo pipefail

SCENE="${1:?scene (res://...)}"
FRAMES="${2:?frame count}"
OUT_DIR="${3:?output directory}"
NAME="${4:?output name}"
FPS="${5:-30}"
ROWS="${6:-4}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FRAME_DIR="$(mktemp -d "${TMPDIR:-/tmp}/wargame-frames.XXXX")"
trap 'rm -rf "$FRAME_DIR"' EXIT
mkdir -p "$OUT_DIR"

flock /tmp/wargame-gpu.lock env RESOLUTION="${RESOLUTION:-1280x720}" \
	"$PROJECT_DIR/tools/render_offscreen.sh" capture "$SCENE" "$FRAME_DIR" "$FRAMES" "$FPS" > "$FRAME_DIR.log" 2>&1
if grep -q "SCRIPT ERROR" "$FRAME_DIR.log"; then
	echo "SCRIPT ERROR in the render of $SCENE (see $FRAME_DIR.log)" >&2
	exit 1
fi
AUDIO_ARGS=()
if [[ "${NO_AUDIO:-0}" != "1" && -s "$FRAME_DIR/frame.wav" ]]; then
	AUDIO_ARGS=(-i "$FRAME_DIR/frame.wav" -c:a aac -b:a 160k -shortest)
fi
ffmpeg -loglevel error -y -framerate "$FPS" -i "$FRAME_DIR/frame%08d.png" "${AUDIO_ARGS[@]}" -vf scale=1280:-2 \
	-c:v libx264 -pix_fmt yuv420p -crf 23 -movflags +faststart "$OUT_DIR/$NAME.mp4"
# Contact sheet: 4 columns of 400 px, one frame every `step` frames so that the rows are filled.
COUNT="$(ls "$FRAME_DIR" | grep -c '^frame.*\.png$')"
STEP=$(( COUNT / (4 * ROWS) ))
[[ "$STEP" -ge 1 ]] || STEP=1
ffmpeg -loglevel error -y -framerate "$FPS" -i "$FRAME_DIR/frame%08d.png" \
	-vf "select='not(mod(n\,$STEP))',scale=400:-2,tile=4x${ROWS}" -frames:v 1 -q:v 3 "$OUT_DIR/${NAME}_sheet.jpg"
rm -f "$FRAME_DIR.log"
echo "$OUT_DIR/$NAME.mp4 ($COUNT frames)"
