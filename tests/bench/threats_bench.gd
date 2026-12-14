extends SceneTree
## Micro-bench of UnitThreats.any_near (the question every unit asks every tick: is a blade coming at me?)
## against the plain loop over every attacker (any_near_linear, the old UnitVisual._threat_near).
##   godot --headless --path . --script res://tests/bench/threats_bench.gd -- [150 300 600]
## One argument per crowd size; 150 by default. The crowd is 150 / 2 duels of the duel AI (greybox units, the
## simulation only) packed as in the fight bench (5.2 x 6.4 m between duels), ticked by hand. After every
## round each unit asks both methods about its own position; the time of each is summed over the units and
## averaged over the ticks. The two answers are compared on the way: any difference stops the bench.

const WARMUP_TICKS: int = 120
const MEASURED_TICKS: int = 300
const COLUMNS: int = 15

var _root: Node3D


func _initialize() -> void:
	await process_frame
	var sizes: Array[int] = []
	for arg: String in OS.get_cmdline_user_args():
		if arg.is_valid_int():
			sizes.append(arg.to_int())
	if sizes.is_empty():
		sizes.append(150)
	print("Threats bench: UnitThreats.any_near (grid) against the loop over all attackers, %d measured ticks" % MEASURED_TICKS)
	for size: int in sizes:
		await _run(size)
	quit()


func _run(count: int) -> void:
	CombatResolver.new_game()
	_root = Node3D.new()
	root.add_child(_root)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000.0, 1.0, 4000.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	_root.add_child(floor_body)
	var tuning := load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning
	var tough := load("res://game/data/units/infantry_stats.tres").duplicate() as UnitStats
	tough.max_health = 1.0e9
	var difficulty := load("res://game/data/ai/duel_ai_hard.tres") as DuelAIDifficulty
	var units: Array[Unit] = []
	for i: int in count / 2:
		var origin := Vector3(float(i % COLUMNS) * 5.2 - 36.0, 0.0, float(i / COLUMNS) * 6.4 - 40.0)
		for side: int in 2:
			var ai := DuelAIController.new()
			ai.difficulty = difficulty
			var at := origin + Vector3(0.0, 0.0, 1.7 if side == 0 else -1.7)
			units.append(UnitSpawner.spawn(_root, at, 0.0 if side == 0 else PI, 5000 + i * 2 + side, side, ai, 0, false, tough, UnitSpawner.GREYBOX_SCENE))
	await physics_frame
	await physics_frame
	var grid_usec: int = 0
	var loop_usec: int = 0
	var attackers_sum: int = 0
	var near_sum: int = 0
	var differences: int = 0
	for tick: int in WARMUP_TICKS + MEASURED_TICKS:
		for unit: Unit in units:
			unit.simulate_tick()
		CombatResolver.end_tick()
		for unit: Unit in units:
			unit.hitboxes.flush_transforms()
		if tick < WARMUP_TICKS:
			continue
		var positions := PackedVector3Array()
		for unit: Unit in units:
			positions.append(unit.global_position)
		var grid_answers := PackedByteArray()
		grid_answers.resize(units.size())
		var started := Time.get_ticks_usec()
		for i: int in units.size():
			grid_answers[i] = 1 if UnitThreats.any_near(units[i], positions[i], tuning.hit_zone_arm_reach, tuning.hit_zone_default_reach,
					tuning.hit_zone_alert_margin, tuning.hit_zone_threat_drift) else 0
		grid_usec += Time.get_ticks_usec() - started
		var loop_answers := PackedByteArray()
		loop_answers.resize(units.size())
		started = Time.get_ticks_usec()
		for i: int in units.size():
			loop_answers[i] = 1 if UnitThreats.any_near_linear(units[i], positions[i], tuning.hit_zone_arm_reach, tuning.hit_zone_default_reach,
					tuning.hit_zone_alert_margin) else 0
		loop_usec += Time.get_ticks_usec() - started
		if grid_answers != loop_answers:
			differences += 1
		attackers_sum += UnitThreats.attackers.size()
		for answer: int in loop_answers:
			near_sum += answer
	var ticks := float(MEASURED_TICKS)
	print("  %4d units: grid %.3f ms per tick (%.2f us per unit) | loop %.3f ms per tick (%.2f us per unit) | %.1f attackers on average, %.0f units near | %d ticks with different answers" % [
			count, float(grid_usec) / 1000.0 / ticks, float(grid_usec) / ticks / float(count), float(loop_usec) / 1000.0 / ticks,
			float(loop_usec) / ticks / float(count), float(attackers_sum) / ticks, float(near_sum) / ticks, differences])
	for unit: Unit in units:
		unit.free()
	_root.queue_free()
	await process_frame
	UnitThreats.attackers.clear()
	UnitThreats.invalidate()
	CombatResolver.reset()
