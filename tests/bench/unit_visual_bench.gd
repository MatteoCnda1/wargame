extends SceneTree
## Bench of UnitVisual: 150 mannequins ticked like the simulation does (FakeUnit.simulate_tick()
## ends with visual.advance_pose()), headless, fixed 60 fps. Prints wall-clock ms per tick (the
## engine's physics monitor is unreliable headless). Targets (R7): LOD mix with hit zones <= 4 ms,
## LOD 0 running <= 5 ms.
##   godot --headless --path . --fixed-fps 60 --script res://tests/bench/unit_visual_bench.gd -- <config>
## Configs:
##   idle       150 at LOD 0, standing
##   run        150 at LOD 0, running at 4 m/s
##   run_all_hb as `run`, with every hit zone switched on and moved every tick (the worst case)
##   frozen     150 at LOD 2: the cost of the frame itself (150 nodes, nothing evaluated)
##   mix        30 LOD 0 + 70 LOD 1 + 50 LOD 2, all running
##   mix_fight  `mix`, with 30 of the LOD 0 units swinging (zones up around them)
const VISUAL: PackedScene = preload("res://game/units/visual/unit_visual.tscn")
const N := 150
var world: Node3D
var units: Array = []


func _init() -> void:
	await process_frame
	var config: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "run"
	world = Node3D.new()
	root.add_child(world)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 2, 400)
	shape.shape = box
	shape.position = Vector3(0, -1, 0)
	floor_body.add_child(shape)
	world.add_child(floor_body)
	for i in N:
		var unit := FakeUnit.new()
		unit.unit_id = i + 1
		unit.army_id = i % 2
		unit.stats = FakeStats.new()
		unit.equipment = FakeEquipment.new()
		world.add_child(unit)
		unit.position = Vector3((i % 15) * 2.0 - 15.0, 0.0, (i / 15) * 2.0 - 10.0)
		var visual: UnitVisual = VISUAL.instantiate()
		visual.name = "Visual"
		unit.add_child(visual)
		visual.bind_unit(unit)
		units.append([unit, visual])
	var running: bool = config != "idle" and config != "frozen"
	for i in N:
		var unit: FakeUnit = units[i][0]
		var visual: UnitVisual = units[i][1]
		if config == "frozen":
			visual.set_animation_lod(2)
		if config.begins_with("mix"):
			visual.set_animation_lod(0 if i < 30 else (1 if i < 100 else 2))
		if config == "run_all_hb":
			visual.tuning = visual.tuning.duplicate()
			visual.tuning.hit_zone_alert_margin = 1.0e6 # every zone tracks any threat
		if running:
			unit.velocity = Vector3(0, 0, -4.0)
	if config == "run_all_hb":
		(units[0][0] as FakeUnit).set_combat_state(FakeUnit.CombatState.WINDUP, 0, 0)
	if config == "mix_fight":
		for i in 30:
			var unit: FakeUnit = units[i][0]
			unit.set_combat_state(FakeUnit.CombatState.ACTIVE, 0, i % 3)
			unit.state_progress = 0.5
			unit.velocity = Vector3.ZERO
	# Units stay in place (FakeUnit moves itself from velocity): undo it each frame.
	var origin: Array = []
	for pair: Array in units:
		origin.append((pair[0] as Node3D).position)
	for i in 90:
		await physics_frame
		_reset_positions(origin)
	var wall: Array[float] = []
	var frames := 300
	var last := Time.get_ticks_usec()
	for i in frames:
		await physics_frame
		var now := Time.get_ticks_usec()
		wall.append(float(now - last) / 1000.0)
		last = now
		_reset_positions(origin)
	wall.sort()
	var mean := 0.0
	for w in wall:
		mean += w
	mean /= wall.size()
	print("PERF %-10s wall mean=%.2f p95=%.2f max=%.2f ms per tick" % [config, mean, wall[int(wall.size() * 0.95)], wall[-1]])
	quit()


func _reset_positions(origin: Array) -> void:
	for i in units.size():
		(units[i][0] as Node3D).position = origin[i]
