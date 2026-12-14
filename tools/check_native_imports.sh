#!/usr/bin/env bash
# Checks the libraries' imports of C math functions against an allow-list: the real guard of the calculation
# rule of docs/TECH.md 2.1 ("Règle de calcul du cœur C++"). Source code can reach the C library by many
# doors (std::, godot::Math::, trigonometric methods of godot-cpp's Vector3, Basis, Quaternion...), the lint
# cannot know them all; the binary cannot hide: whatever it imports from the C math library is listed here.
#   tools/check_native_imports.sh [library ...]      default: the four committed libraries
# Allowed imports: the exact functions (see `allowed`) and log10 (pulled in by godot-cpp's number formatting, not by our code).
# Anything else (sinf, cosf, atan2f, pow, ...) fails with code 1. Needs llvm-objdump (llvm-mingw) for DLLs, nm for .so.
set -euo pipefail
cd "$(dirname "$0")/.."
# Exact by IEEE 754 or by definition (sqrt, floor, ceil, trunc, round, fmod, fabs and their float forms), plus log10.
allowed=" floor floorf ceil ceilf trunc truncf round roundf fmod fmodf sqrt sqrtf fabs fabsf log10 "
mingw_prefix="${MINGW_PREFIX:-$HOME/.local/opt/llvm-mingw}"

libs=("$@")
if [ ${#libs[@]} -eq 0 ]; then
	libs=(game/native/bin/libwargame_sim.*.x86_64.so game/native/bin/libwargame_sim.*.x86_64.dll)
	# Sanitizer builds are never committed and import the sanitizer runtime's own wrappers.
	libs=("${libs[@]/*.asan.so/}")
fi

status=0
for lib in "${libs[@]}"; do
	[ -n "$lib" ] || continue
	[ -f "$lib" ] || { echo "check_native_imports: $lib not found" >&2; exit 2; }
	case "$lib" in
		*.dll)
			objdump="$mingw_prefix/bin/llvm-objdump"
			[ -x "$objdump" ] || { echo "llvm-objdump not found in $mingw_prefix" >&2; exit 2; }
			# Every import of the C runtime's math DLL, whatever its name: the CRT may be reached through
			# api-ms-win-crt-math-*, ucrtbase or msvcrt.
			imported=$("$objdump" -p "$lib" | awk '/DLL Name:/ { math = ($3 ~ /^(api-ms-win-crt-math|ucrtbase|msvcrt|libm)/) } math && /^ +[0-9]+ +[A-Za-z_]/ { print $2 }' || true)
			;;
		*.so)
			# Undefined symbols that the C math library (libm) defines.
			libm=$(gcc -print-file-name=libm.so.6)
			[ -f "$libm" ] || { echo "libm.so.6 not found (gcc)" >&2; exit 2; }
			exported=$(nm -D --defined-only "$libm" | awk '{ sub(/@.*/, "", $3); print $3 }' | sort -u)
			undefined=$(nm -D --undefined-only "$lib" | awk '{ sub(/@.*/, "", $2); print $2 }' | sort -u)
			imported=$(comm -12 <(echo "$exported") <(echo "$undefined") || true)
			;;
		*) echo "check_native_imports: unknown library type: $lib" >&2; exit 2 ;;
	esac
	bad=""
	for symbol in $imported; do
		case "$allowed" in *" $symbol "*) ;; *) bad+=" $symbol" ;; esac
	done
	if [ -n "$bad" ]; then
		echo "FAIL $lib imports C math functions that are not allowed:$bad (use wargame::EngineMath, docs/TECH.md 2.1)" >&2
		status=1
	else
		echo "ok   $lib (math imports:$(echo $imported | sed 's/^/ /;s/ $//'))"
	fi
done
exit "$status"
