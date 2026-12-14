class_name DuelGeometryReference
extends RefCounted
## The GDScript original of the real-time geometry block of DuelPerception.update, kept as the
## reference the C++ port (DuelGeometry, native/src/duel_geometry_math.h) is checked against bit for
## bit (test_cpp_duel_geometry.gd) and measured against (tests/bench/duel_geometry_bench.gd).
## Same interface as the native class. Do not "improve" it: it must stay the code that shipped.

var distance: float = 99.0
var bearing: float = 0.0
var facing_error: float = 0.0


func update(self_position: Vector3, self_yaw: float, other_position: Vector3, other_yaw: float) -> void:
	var off := other_position - self_position
	var flat := Vector2(off.x, off.z)
	distance = flat.length()
	if distance > 0.001:
		var to_opp_yaw := atan2(-off.x, -off.z)
		bearing = wrapf(to_opp_yaw - self_yaw, -PI, PI)
		facing_error = absf(wrapf(other_yaw - (to_opp_yaw + PI), -PI, PI))
	else:
		bearing = 0.0
		facing_error = 0.0
