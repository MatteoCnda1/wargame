#pragma once

#include "duel_geometry_math.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace godot {

// GDScript-facing wrapper of wargame::read_duel_geometry. One instance per perception object: it
// keeps the three results so that nothing is allocated per call (a Variant return would allocate).
//   var geometry := DuelGeometry.new()
//   geometry.update(me.global_position, me.look_yaw, seen.position, seen.yaw)
//   var d := geometry.get_distance()
// The results are read with get_*() methods and are deliberately not exposed as properties: from
// GDScript a method call on a native class costs about 13 ns, a property read about 70 ns.
class DuelGeometry : public RefCounted {
	GDCLASS(DuelGeometry, RefCounted)

	wargame::DuelGeometry result;

protected:
	static void _bind_methods();

public:
	void update(const Vector3 &p_self_position, double p_self_yaw, const Vector3 &p_other_position, double p_other_yaw);
	double get_distance() const { return result.distance; }
	double get_bearing() const { return result.bearing; }
	double get_facing_error() const { return result.facing_error; }
};

} // namespace godot
