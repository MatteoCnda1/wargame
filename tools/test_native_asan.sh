#!/usr/bin/env bash
# Runs the GDScript tests with the C++ extension built with AddressSanitizer + UBSan.
#   tools/test_native_asan.sh [--no-build] [test-name-filter ...]
# Examples:  tools/test_native_asan.sh cpp_duel phase2_duel_ai
#            tools/test_native_asan.sh            (the whole suite, slow)
#            tools/test_native_asan.sh --run --fixed-fps 60 --script res://tools/determinism_trace.gd -- out.txt 3600 7
#              (--run: everything after it goes to godot as is; give absolute paths for outputs)
#
# The Godot executable itself is not instrumented, so libasan must be loaded first: LD_PRELOAD.
# The extension is swapped for the *.asan.so build without touching the committed libraries: the tests
# run from an overlay project (build_asan/, symlinks to the real tree) whose only own file is a
# wargame_sim.gdextension pointing to the sanitizer library. tools/native/no_deepbind.c is a one-function
# LD_PRELOAD shim: Godot loads extensions with RTLD_DEEPBIND, which the sanitizer runtime rejects. Leak detection is off (the engine
# leaks at exit by design); any other ASan or UBSan report aborts the run with a non-zero exit code.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD

if [ "${1:-}" = "--no-build" ]; then shift; else tools/build_native.sh --asan; fi

asan_lib=$(gcc -print-file-name=libasan.so)
[ -f "$asan_lib" ] || { echo "libasan.so not found (gcc)" >&2; exit 2; }
[ -f game/native/bin/libwargame_sim.linux.template_debug.x86_64.asan.so ] || { echo "run tools/build_native.sh --asan first" >&2; exit 2; }

overlay=$root/build_asan
rm -rf "$overlay"
mkdir -p "$overlay/game/native"
for entry in "$root"/* "$root"/.godot; do
	name=$(basename "$entry")
	case "$name" in game|build_asan|native) continue ;; esac
	[ -e "$entry" ] && ln -s "$entry" "$overlay/$name"
done
for entry in "$root"/game/*; do
	name=$(basename "$entry")
	[ "$name" = native ] && continue
	ln -s "$entry" "$overlay/game/$name"
done
ln -s "$root/game/native/bin" "$overlay/game/native/bin"
cat > "$overlay/game/native/wargame_sim.gdextension" <<'GDEXT'
[configuration]

entry_symbol = "wargame_sim_init"
compatibility_minimum = "4.7"
reloadable = false

[libraries]

linux.debug.x86_64 = "res://game/native/bin/libwargame_sim.linux.template_debug.x86_64.asan.so"
linux.release.x86_64 = "res://game/native/bin/libwargame_sim.linux.template_debug.x86_64.asan.so"
GDEXT

# Godot dlopens extensions with RTLD_DEEPBIND, which ASan refuses: the shim (loaded first) drops it.
gcc -shared -fPIC -O1 -o "$overlay/no_deepbind.so" tools/native/no_deepbind.c -ldl
export LD_PRELOAD="$overlay/no_deepbind.so:$asan_lib"
export ASAN_OPTIONS="verify_asan_link_order=0:detect_leaks=0:abort_on_error=0:halt_on_error=1:strict_string_checks=1:detect_stack_use_after_return=1"
export UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1"
cd "$overlay"
set +e
if [ "${1:-}" = "--run" ]; then
	shift
	godot --headless --path . "$@"
else
	godot --headless --path . --script res://tests/run_tests.gd ${1:+--} "$@"
fi
code=$?
set -e
cd "$root"
rm -rf "$overlay"
exit "$code"
