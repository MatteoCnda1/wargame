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

mapfile -t files < <(find native/src \( -name "*.cpp" -o -name "*.h" \) | sort)
mapfile -t sources < <(find native/src -name "*.cpp" | sort)
if [ "${1:-}" = "--fix" ]; then
	clang-format -i --style=file "${files[@]}"
fi

status=0
# The simulation core never calls the C library's transcendental functions, nor godot-cpp's (godot::Math::*,
# trigonometric methods of its types): they are not the engine's (docs/TECH.md 2.1, "Règle de calcul");
# wargame::EngineMath is the way in. This text search catches the obvious doors; the real guard is the
# binary: tools/check_native_imports.sh (run below on the committed libraries and after every build).
# Only comment lines and the UtilityFunctions calls of EngineMath are skipped.
echo "== libm calls"
libm_names='a?sin|a?cos|a?tan|atan2|sinh|cosh|tanh|asinh|acosh|atanh|pow|exp|exp2|expm1|log|log2|log10|log1p|cbrt|hypot|sincos|fma|lgamma|tgamma|erf|erfc|lerp|fmin|fmax'
method_names='rotated|angle|angle_to|angle_between|from_angle|slerp|get_euler|from_euler|get_rotation|set_rotation|spherical_interpolate|looking_at|rotate|bezier_interpolate|cubic_interpolate'
patterns=(
	# a call: sin(, std::sin(, ::sin(, sinf (, __builtin_sin(
	"(^|[^A-Za-z0-9_:.>])((std)?::|__builtin_)?($libm_names)(f|l)?[[:space:]]*\\("
	# a name taken without calling it: = std::atan2;  (std::sin)(x)
	"std::($libm_names)(f|l)?([^A-Za-z0-9_(]|$)"
	"__builtin_($libm_names)(f|l)?[^A-Za-z0-9_]"
	# godot-cpp's own maths
	"(godot::)?\\bMath::($libm_names)(f|l)?[^A-Za-z0-9_]"
	# trigonometric methods of godot-cpp types (Vector2::angle, Basis(axis, angle), Quaternion::slerp...)
	"(\\.|->|::)($method_names)[[:space:]]*\\("
)
for pattern in "${patterns[@]}"; do
	if grep -rnE "$pattern" native/src --include='*.cpp' --include='*.h' | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' | grep -vE 'godot::UtilityFunctions::'; then
		echo "libm / godot::Math call in native/src: use wargame::EngineMath (native/src/engine_math.h)" >&2
		status=1
	fi
done
echo "== library imports"
tools/check_native_imports.sh || status=1

echo "== clang-format"
clang-format --dry-run --Werror --style=file "${files[@]}" || status=1

echo "== compile database"
(cd native && scons platform=linux target=template_debug arch=x86_64 compiledb=yes compile_commands.json >/dev/null)

echo "== clang-tidy"
clang-tidy --quiet -p native "${sources[@]}" || status=1

if [ "$status" -eq 0 ]; then echo "lint OK"; else echo "lint FAILED" >&2; fi
exit "$status"
