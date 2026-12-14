#pragma once

#include <godot_cpp/variant/utility_functions.hpp>

// The only door to the transcendental functions for the simulation core (docs/TECH.md 2.1, "Règle de
// calcul"). Each one calls the engine's own implementation, the exact function GDScript's `atan2`,
// `sin`, ... runs (a Variant utility function), so that the C++ port returns the very bits the GDScript
// original returns, on every platform: Linux (glibc in both) and Windows, where the engine is built
// with MinGW-w64 (its own x87 based libm) and our DLL with llvm-mingw against the UCRT, two libms
// that do not agree on the last bit of atan2.
//
// Never call std::sin / cos / tan / asin / acos / atan / atan2 / pow / exp / log (or their `f`
// variants, or the C versions), nor godot::Math::* or the trigonometric methods of godot-cpp's types
// (Vector2::rotated, Vector3::angle_to, Basis(axis, angle), Quaternion::slerp...: they are compiled
// into this library and call its own C runtime): tools/lint_native.sh refuses the obvious ones and
// tools/check_native_imports.sh refuses a library that imports any other C math function. To add one,
// wrap the matching engine function here (godot::UtilityFunctions, or a builtin method through
// variant_get_ptr_builtin_method), when a port needs it, with a bit-for-bit test of that port
// (tests/unit/test_cpp_*.gd) run on Windows too.
namespace wargame {

struct EngineMath {
	static double atan2(double p_y, double p_x) { return godot::UtilityFunctions::atan2(p_y, p_x); }
};

} // namespace wargame
