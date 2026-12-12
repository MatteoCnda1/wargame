class_name StandaloneHitbox
extends Area3D
## Stand-in for the simulation's `Hitbox` (game/combat/hitbox.gd, branch phase 2 simulation) so the
## visual can be built and tested before the two branches meet. Same members the weapon traces
## use: layer 4 `hitboxes`, no mask, `unit`, `zone` (Unit.Zone value) and `set_active()`.
## HumanoidHitZones picks the global class `Hitbox` as soon as the project has one; once the
## simulation is merged this file is no longer used and can be deleted.

const LAYER_VALUE: int = 8

var unit: Object
var zone: int = 0


func _init() -> void:
	collision_layer = LAYER_VALUE
	collision_mask = 0
	monitoring = false
	monitorable = true


func set_active(active: bool) -> void:
	collision_layer = LAYER_VALUE if active else 0
