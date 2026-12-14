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
// variants, or the C versions) from the simulation: tools/lint_native.sh refuses them. To add one,
// wrap the matching godot::UtilityFunctions function here, and add a bit-for-bit test of the port
// that uses it (tests/unit/test_cpp_*.gd).
namespace wargame {

struct EngineMath {
	static double atan2(double p_y, double p_x) { return godot::UtilityFunctions::atan2(p_y, p_x); }
};

} // namespace wargame
