extends SceneTree
## Where the shield is, in the frame of its unit (x right, y up, z forward), in every combat state, as the
## animation (third person) and the first person view place it. Used to fill game/data/combat/shield_stance.tres.
##   godot --headless --path . --script res://tools/measure_shield_poses.gd -- [fp] [stats=res://game/data/units/infantry_scutcheon_stats.tres]
## Prints for each scenario tick: state, progress, centre of the shield face, direction its face looks along
## (yaw 0 = straight ahead, + = to the left; pitch + = up) and the extent of its horizontal projection.

var _root: Node3D
var _first_person: bool = false


func _initialize() -> void:
	_first_person = OS.get_cmdline_user_args().has("fp")
	_root = Node3D.new()
	root.add_child(_root)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100.0, 1.0, 100.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	_root.add_child(floor_body)
	await physics_frame
	await physics_frame
	var script := ScriptedController.new() \
		.look(0, 0.0, 0.0).stop(0) \
		.block(60, true).block(110, false) \
		.attack(140) \
		.dodge(230, Vector2(-1.0, 0.0)) \
		.move(300, Vector2(0.0, 1.0)).stop(360) \
		.crouch(400, true).block(470, true).block(520, false).crouch(560, false)
	var stats: UnitStats = null
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("stats="):
			stats = load(argument.trim_prefix("stats=")) as UnitStats # a kind of soldier with another shield (infantry_scutcheon_stats.tres)
	var unit := UnitSpawner.spawn(_root, Vector3.ZERO, 0.0, 1, 0, script, 0, false, stats)
	var visual := unit.visual as UnitVisual
	if _first_person:
		visual.set_first_person(true)
	for i: int in 620:
		unit.simulate_tick()
		CombatResolver.end_tick()
		if i % 4 == 0 or unit.combat_state == Unit.CombatState.BLOCK_IMPACT:
			_print(unit, visual, i)
	quit()


func _print(unit: Unit, visual: UnitVisual, tick: int) -> void:
	var node := visual.get("_shield_node") as Node3D
	var to_unit := unit.global_transform.affine_inverse()
	var local := to_unit * node.global_transform
	var centre := local.origin
	var normal := local.basis * Vector3(0.0, 0.0, 1.0)
	var yaw := rad_to_deg(atan2(-normal.x, -normal.z)) # facing forward = 0, + to the left
	var pitch := rad_to_deg(asin(clampf(normal.y, -1.0, 1.0)))
	var right := local.basis * Vector3(1.0, 0.0, 0.0)
	var up := local.basis * Vector3(0.0, 1.0, 0.0)
	print("%3d %-12s %.2f  centre x=%+.2f y=%.2f fwd=%+.2f | normal yaw=%+6.1f pitch=%+6.1f | right.y=%+.2f up.y=%+.2f scale=%s" % [
		tick, Unit.CombatState.keys()[unit.combat_state], unit.state_progress, centre.x, centre.y, -centre.z, yaw, pitch, right.y, up.y, node.scale])
