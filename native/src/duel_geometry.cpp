#include "duel_geometry.h"

#include "engine_math.h"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

void DuelGeometry::update(const Vector3 &p_self_position, double p_self_yaw, const Vector3 &p_other_position, double p_other_yaw) {
	result = wargame::read_duel_geometry<wargame::EngineMath>(p_self_position.x, p_self_position.z, p_self_yaw, p_other_position.x, p_other_position.z, p_other_yaw);
}

void DuelGeometry::_bind_methods() {
	ClassDB::bind_method(D_METHOD("update", "self_position", "self_yaw", "other_position", "other_yaw"), &DuelGeometry::update);
	ClassDB::bind_method(D_METHOD("get_distance"), &DuelGeometry::get_distance);
	ClassDB::bind_method(D_METHOD("get_bearing"), &DuelGeometry::get_bearing);
	ClassDB::bind_method(D_METHOD("get_facing_error"), &DuelGeometry::get_facing_error);
}
