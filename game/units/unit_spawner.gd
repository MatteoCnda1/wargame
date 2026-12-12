class_name UnitSpawner
extends RefCounted
## Creates units from the common scene. Used by scenes, tests and benches.

const UNIT_SCENE: PackedScene = preload("res://game/units/unit.tscn")


## Instantiates a unit, places it and adds it to `parent`. `yaw` is the initial facing (0 = -Z).
static func spawn(parent: Node, position: Vector3, yaw: float, unit_id: int, army_id: int = 0,
		controller: UnitController = null, player_id: int = 0, auto_tick: bool = true,
		stats: UnitStats = null) -> Unit:
	var unit := UNIT_SCENE.instantiate() as Unit
	if stats != null:
		unit.stats = stats
	unit.unit_id = unit_id
	unit.army_id = army_id
	unit.player_id = player_id
	unit.auto_tick = auto_tick
	unit.position = position
	unit.rotation.y = yaw
	parent.add_child(unit)
	if controller != null:
		unit.set_controller(controller)
	return unit
