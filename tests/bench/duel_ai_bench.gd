extends SceneTree
## Micro-bench of the duel AI: 150 DuelAIController in 75 duels (not the phase 3 soldier, an order
## of magnitude). Headless: no rendering, no animation.
##   godot --headless --path . --script res://tests/bench/duel_ai_bench.gd
## Reports, per 60 Hz tick and for all 150 units: the cost of the AI controllers alone
## (DuelAIController.produce) and the whole Unit.simulate_tick (AI included).

const PAIRS: int = 75
const WARMUP_TICKS: int = 120
const MEASURED_TICKS: int = 600

var _root: Node3D


func _initialize() -> void:
	await process_frame
	print("Duel AI bench: %d duels (%d AI controllers), %d measured ticks per scenario" % [PAIRS, PAIRS * 2, MEASURED_TICKS])
	for preset: String in ["easy", "normal", "hard"]:
		await _run(preset)
	quit()


func _run(preset: String) -> void:
	_root = Node3D.new()
	root.add_child(_root)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1000.0, 1.0, 1000.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	_root.add_child(floor_body)
	var tough := UnitStats.new()
	tough.max_health = 1.0e9
	var difficulty := load("res://game/data/ai/duel_ai_%s.tres" % preset) as DuelAIDifficulty
	var units: Array[Unit] = []
	for i: int in PAIRS:
		var origin := Vector3(float(i % 10) * 30.0 - 135.0, 0.0, float(i / 10) * 30.0 - 100.0)
		for side: int in 2:
			var controller := DuelAIController.new()
			controller.difficulty = difficulty
			var position := origin + Vector3(0.0, 0.0, 4.0 if side == 0 else -4.0)
			units.append(UnitSpawner.spawn(_root, position, 0.0 if side == 0 else PI, 1000 + i * 2 + side, side, controller, 0, true, tough))
	for i: int in WARMUP_TICKS:
		await physics_frame
	var hits: Array[int] = [0]
	for unit: Unit in units:
		unit.hit_landed.connect(func(_info: HitInfo) -> void: hits[0] += 1)
	Unit.profiling = true
	Unit.profile_usec = 0
	Unit.profile_ticks = 0
	DuelAIController.profile_usec = 0
	for i: int in MEASURED_TICKS:
		await physics_frame
	Unit.profiling = false
	var total_ms := float(Unit.profile_usec) / 1000.0 / float(MEASURED_TICKS)
	var ai_ms := float(DuelAIController.profile_usec) / 1000.0 / float(MEASURED_TICKS)
	print("  %-7s AI controllers: %.3f ms per tick for %d units (%.1f us per AI) | whole simulate_tick: %.3f ms | %d hits landed" % [
		preset, ai_ms, units.size(), ai_ms * 1000.0 / float(units.size()), total_ms, hits[0]])
	_root.queue_free()
	await process_frame
