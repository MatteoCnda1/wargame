class_name Hitbox
extends Area3D
## A damage zone on a unit (collision layer 4 `hitboxes`). Weapon traces only see this layer.

const LAYER_VALUE: int = 8  ## Physics layer 4.

var unit: Unit
## Unit.Zone value.
var zone: int = 0


func _init() -> void:
	collision_layer = LAYER_VALUE
	collision_mask = 0
	monitoring = false
	monitorable = true


func set_active(active: bool) -> void:
	collision_layer = LAYER_VALUE if active else 0
