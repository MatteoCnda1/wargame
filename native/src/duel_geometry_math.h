#pragma once

#include <cmath>

// Pure scalar maths of the duel AI's geometry reading (game/ai/duel/duel_perception.gd), kept apart
// from Godot types so that the simulation core can reuse it and a plain C++ test could call it.
//
// Bit-for-bit identity with GDScript (docs/TECH.md 2.1 and 2.7): a GDScript `float` is a double, a
// Vector3 / Vector2 component is a float (real_t, single precision build). Each operation below
// therefore runs in the precision GDScript runs it in, in the same order, with no fused
// multiply-add and no fast-math (see the SConstruct flags).
//
// Transcendental functions (atan2, sin, cos, pow, ...) are NOT called from the C library here: the
// libm of the DLL / .so and the one the engine was built with differ on Windows (one unit in the
// last place on about 1 atan2 in 1000, measured), so the result would not be the engine's. They
// come from a `MathFns` policy, EngineMath (engine_math.h), which calls the very function GDScript
// runs. The exact operations (+ - * /, sqrt, floor, fabs) stay plain C++: IEEE 754 fixes their result.

namespace wargame {

constexpr double kPi = 3.1415926535897932384626433833; // GDScript PI (Math_PI).
constexpr double kCmpEpsilon = 0.00001;				   // Godot's CMP_EPSILON.

// Copies of Math::is_zero_approx / is_equal_approx / wrapf (double overloads) of Godot 4.7
// (core/math/math_funcs.h). tests/unit/test_cpp_duel_geometry.gd checks them against GDScript's wrapf
// on random and boundary inputs: if a Godot update changes them, that test fails.
inline bool is_zero_approx(double p_value) {
	return std::fabs(p_value) < kCmpEpsilon;
}

inline bool is_equal_approx(double p_a, double p_b) {
	if (p_a == p_b) {
		return true;
	}
	double tolerance = kCmpEpsilon * std::fabs(p_a);
	if (tolerance < kCmpEpsilon) {
		tolerance = kCmpEpsilon;
	}
	return std::fabs(p_a - p_b) < tolerance;
}

inline double wrapf(double p_value, double p_min, double p_max) {
	const double range = p_max - p_min;
	const double result = is_zero_approx(range) ? p_min : p_value - (range * std::floor((p_value - p_min) / range));
	if (is_equal_approx(result, p_max)) {
		return p_min;
	}
	return result;
}

struct DuelGeometry {
	double distance = 99.0;	   // Horizontal distance to the opponent (m).
	double bearing = 0.0;	   // Signed angle from my facing to the opponent (positive = on the left).
	double facing_error = 0.0; // Angle between the opponent's facing and the line to me (0 = looks at me).
};

// Positions are the float components of two Vector3 (only x and z are read), yaws are doubles.
// Mirrors DuelPerception.update's "real-time geometry" block, line for line. `MathFns` supplies
// `static double atan2(double y, double x)` (see the note at the top of this file).
template<typename MathFns>
inline DuelGeometry read_duel_geometry(float p_self_x, float p_self_z, double p_self_yaw, float p_other_x, float p_other_z, double p_other_yaw) {
	DuelGeometry out;
	const float off_x = p_other_x - p_self_x; // Vector3 - Vector3: float.
	const float off_z = p_other_z - p_self_z;
	const float flat_length = std::sqrt((off_x * off_x) + (off_z * off_z)); // Vector2::length(): float.
	out.distance = static_cast<double>(flat_length);
	if (out.distance > 0.001) {
		const double to_opponent_yaw = MathFns::atan2(-static_cast<double>(off_x), -static_cast<double>(off_z));
		out.bearing = wrapf(to_opponent_yaw - p_self_yaw, -kPi, kPi);
		out.facing_error = std::fabs(wrapf(p_other_yaw - (to_opponent_yaw + kPi), -kPi, kPi));
	} else {
		out.bearing = 0.0;
		out.facing_error = 0.0;
	}
	return out;
}

} // namespace wargame
