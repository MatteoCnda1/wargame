#!/usr/bin/env bash
# Run a Godot scene on an invisible virtual X display (Xvnc) with the real GPU.
# Nothing appears on the developer's screen.
#
# Usage:
#   tools/render_offscreen.sh capture <res://scene.tscn> <out_dir> [frames=60] [fps=30]
#       Writes <out_dir>/frameNNNNNNNN.png (Godot Movie Maker, fixed timestep).
#   tools/render_offscreen.sh run <res://scene.tscn> [frames=300] [extra godot args...]
#       Smoke run in real time; check the log for SCRIPT ERROR / ERROR lines.
#       Extra args are passed to Godot, e.g. `-- --out /tmp/shots` for user args.
#
# FPS on the virtual display is capped by the copy to Xvnc (~20 FPS on the RTX 2050):
# never use it as a performance measurement. Performance is measured in-engine
# (GPU/CPU frame times) by the benchmark scenes.
#
# Requires: godot (4.7.2) in PATH, Xvnc (tigervnc-standalone-server).
# Audio always goes to the Dummy driver: nothing may play on the user's speakers.
set -euo pipefail

MODE="${1:?mode: capture|run}"
SCENE="${2:?scene path (res://...)}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOLUTION="${RESOLUTION:-1600x900}"

# Pick a free X display number.
DISPLAY_NUM=""
for n in $(seq 90 120); do
	if [[ ! -e "/tmp/.X11-unix/X${n}" && ! -e "/tmp/.X${n}-lock" ]]; then
		DISPLAY_NUM="$n"
		break
	fi
done
[[ -n "$DISPLAY_NUM" ]] || { echo "No free X display number" >&2; exit 1; }

# Use the NVIDIA render node for DRI3 when present (vendor 0x10de); the default node
# (integrated GPU) crashes Xvnc when Vulkan renders on the NVIDIA GPU.
RENDER_ARGS=()
for node in /sys/class/drm/renderD*; do
	if [[ "$(cat "$node/device/vendor" 2>/dev/null)" == "0x10de" ]]; then
		RENDER_ARGS=(-rendernode "/dev/dri/$(basename "$node")")
		break
	fi
done

SOCK_DIR="$(mktemp -d /tmp/wargame-vnc.XXXX)"
chmod 700 "$SOCK_DIR"
XVNC_LOG="$SOCK_DIR/xvnc.log"

# No TCP listener; VNC only on a private unix socket nobody uses.
Xvnc ":${DISPLAY_NUM}" -geometry "$RESOLUTION" -depth 24 -rfbport -1 \
	-rfbunixpath "$SOCK_DIR/s" -rfbunixmode 0600 -SecurityTypes None \
	"${RENDER_ARGS[@]}" >"$XVNC_LOG" 2>&1 &
XVNC_PID=$!

cleanup() {
	kill "$XVNC_PID" 2>/dev/null || true
	wait "$XVNC_PID" 2>/dev/null || true
	rm -rf "$SOCK_DIR"
}
trap cleanup EXIT

for _ in $(seq 1 40); do
	[[ -e "/tmp/.X11-unix/X${DISPLAY_NUM}" ]] && break
	sleep 0.25
done
[[ -e "/tmp/.X11-unix/X${DISPLAY_NUM}" ]] || { echo "Xvnc did not start:" >&2; cat "$XVNC_LOG" >&2; exit 1; }

export DISPLAY=":${DISPLAY_NUM}"
case "$MODE" in
	capture)
		OUT_DIR="${3:?output directory}"
		FRAMES="${4:-60}"
		FPS="${5:-30}"
		mkdir -p "$OUT_DIR"
		godot --path "$PROJECT_DIR" --resolution "$RESOLUTION" --audio-driver Dummy \
			--write-movie "$OUT_DIR/frame.png" --fixed-fps "$FPS" --quit-after "$FRAMES" "$SCENE"
		;;
	run)
		FRAMES="${3:-300}"
		shift $(( $# < 3 ? $# : 3 ))
		# Xvnc emulates V-Sync at ~1 Hz: without --disable-vsync each frame takes a second.
		godot --path "$PROJECT_DIR" --resolution "$RESOLUTION" --audio-driver Dummy --disable-vsync --quit-after "$FRAMES" "$SCENE" "$@"
		;;
	*)
		echo "Unknown mode: $MODE (capture|run)" >&2
		exit 1
		;;
esac
