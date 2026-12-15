class_name UnitSpawner
extends RefCounted
## Creates units from the common scene. Used by scenes, tests and benches.

## The unit with the humanoid mannequin (UnitVisual): the default for the game, the duel and the
## tests that look at what a fighter does.
const UNIT_SCENE: PackedScene = preload("res://game/units/unit.tscn")
## The same unit with the light GreyboxVisual: for tests and benches that only measure the
## simulation (no skeleton, no animation, almost free).
const GREYBOX_SCENE: PackedScene = preload("res://game/units/unit_greybox.tscn")


## Instantiates a unit, places it and adds it to `parent`. `yaw` is the initial facing (0 = -Z).
static func spawn(parent: Node, position: Vector3, yaw: float, unit_id: int, army_id: int = 0,
		controller: UnitController = null, player_id: int = 0, auto_tick: bool = true,
		stats: UnitStats = null, scene: PackedScene = UNIT_SCENE) -> Unit:
	var unit := scene.instantiate() as Unit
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


## A unit with no visual at all (a server, a bench of the simulation, the proof that a blow does not depend on the animation): the
## `Visual` node of the scene is freed before the unit enters the tree, so it has no skeleton, no AnimationTree and no Hitbox area.
static func spawn_without_visual(parent: Node, position: Vector3, yaw: float, unit_id: int, army_id: int = 0,
		controller: UnitController = null, player_id: int = 0, auto_tick: bool = true, stats: UnitStats = null) -> Unit:
	var unit := UNIT_SCENE.instantiate() as Unit
	var visual := unit.get_node_or_null("Visual")
	if visual != null:
		unit.remove_child(visual)
		visual.free()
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
