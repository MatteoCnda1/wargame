#!/usr/bin/env bash
# Format and static analysis of the C++ sources (native/src): clang-format against the Godot-style
# .clang-format, then clang-tidy (bugprone, performance, clang-analyzer, a few readability checks)
# on the compile database scons writes. Exit code 1 on any difference or warning.
#   tools/lint_native.sh          check only
#   tools/lint_native.sh --fix    rewrite the files with clang-format first (clang-tidy still checks)
# Tools without sudo: pipx install clang-format clang-tidy scons
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"

for tool in clang-format clang-tidy scons; do
	command -v "$tool" >/dev/null || { echo "$tool not found (pipx install $tool)" >&2; exit 2; }
done
if [ ! -f native/godot-cpp/SConstruct ]; then
	echo "godot-cpp is missing: git submodule update --init native/godot-cpp" >&2
	exit 2
fi

files=(native/src/*.cpp native/src/*.h)
if [ "${1:-}" = "--fix" ]; then
	clang-format -i --style=file "${files[@]}"
fi

status=0
# The simulation core never calls the C library's transcendental functions: they are not the engine's
# (docs/TECH.md 2.1, "Règle de calcul"); engine_math.h is the way in. Only comment lines are skipped.
echo "== libm calls"
libm_names='a?sin|a?cos|a?tan|atan2|sinh|cosh|tanh|asinh|acosh|atanh|pow|exp|exp2|expm1|log|log2|log10|log1p|cbrt|hypot|sincos|fma'
libm_re="(^|[^A-Za-z0-9_:.>])((std)?::)?($libm_names)(f|l)?[[:space:]]*\\("
if grep -nE "$libm_re" native/src/*.cpp native/src/*.h | grep -vE '^native/src/engine_math\.h:' | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; then
	echo "libm call in native/src: use wargame::EngineMath (native/src/engine_math.h)" >&2
	status=1
fi

echo "== clang-format"
clang-format --dry-run --Werror --style=file "${files[@]}" || status=1

echo "== compile database"
(cd native && scons platform=linux target=template_debug arch=x86_64 compiledb=yes compile_commands.json >/dev/null)

echo "== clang-tidy"
clang-tidy --quiet -p native native/src/*.cpp || status=1

if [ "$status" -eq 0 ]; then echo "lint OK"; else echo "lint FAILED" >&2; fi
exit "$status"
