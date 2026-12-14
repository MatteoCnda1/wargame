#!/usr/bin/env bash
# Builds the C++ GDExtension (native/, docs/TECH.md "Construire le C++").
#   tools/build_native.sh [linux|windows|all] [debug|release|all] [--asan] [extra scons args]
# Defaults: all all. The libraries land in game/native/bin/ (committed, Git LFS).
# --asan: Linux debug library instrumented with AddressSanitizer + UBSan, written next to the others
#         as *.asan.so (never committed); run the tests with tools/test_native_asan.sh.
# Needs scons (pipx install scons); Windows needs llvm-mingw in ~/.local/opt/llvm-mingw
# (or MINGW_PREFIX). No window is ever opened. Each library is then checked by tools/check_native_imports.sh.
set -euo pipefail
cd "$(dirname "$0")/../native"

platform=all
config=all
asan=no
extra=()
positional=0
for arg in "$@"; do
	case "$arg" in
		--asan) asan=yes ;;
		linux|windows|all|debug|release)
			if [ "$positional" -eq 0 ]; then platform=$arg; else config=$arg; fi
			positional=$((positional + 1)) ;;
		*) extra+=("$arg") ;;
	esac
done
# "tools/build_native.sh debug" means every platform, debug only.
if [ "$platform" = debug ] || [ "$platform" = release ]; then config=$platform; platform=all; fi

if [ ! -f godot-cpp/SConstruct ]; then
	echo "godot-cpp is missing: git submodule update --init native/godot-cpp" >&2
	exit 1
fi
export PATH="$HOME/.local/bin:$PATH"
mingw_prefix="${MINGW_PREFIX:-$HOME/.local/opt/llvm-mingw}"
jobs="${NATIVE_JOBS:-$(( ($(nproc) + 1) / 2 ))}"

targets=()
case "$config" in
	debug) targets=(template_debug) ;;
	release) targets=(template_release) ;;
	all) targets=(template_debug template_release) ;;
esac

platforms=()
case "$platform" in
	linux) platforms=(linux) ;;
	windows) platforms=(windows) ;;
	all) platforms=(linux windows) ;;
esac

if [ "$asan" = yes ]; then
	platforms=(linux)
	targets=(template_debug)
fi

for p in "${platforms[@]}"; do
	for t in "${targets[@]}"; do
		args=(platform="$p" target="$t" arch=x86_64 -j"$jobs")
		if [ "$p" = windows ]; then
			if [ ! -x "$mingw_prefix/bin/x86_64-w64-mingw32-clang++" ]; then
				echo "llvm-mingw not found in $mingw_prefix (see docs/TECH.md)" >&2
				exit 1
			fi
			args+=(use_mingw=yes use_llvm=yes mingw_prefix="$mingw_prefix")
		fi
		[ "$asan" = yes ] && args+=(asan=yes)
		echo "== scons ${args[*]} ${extra[*]:-}"
		scons "${args[@]}" "${extra[@]}"
		# The library must not import C math functions beyond the allow-list (calculation rule, docs/TECH.md 2.1).
		if [ "$asan" != yes ]; then
			case "$p" in linux) ext=so ;; *) ext=dll ;; esac
			../tools/check_native_imports.sh "$PWD/../game/native/bin/libwargame_sim.$p.$t.x86_64.$ext"
		fi
	done
done
