extends SceneTree
## Micro-bench of the duel AI: 150 DuelAIController in 75 duels (not the phase 3 soldier, an order
## of magnitude). Headless: no rendering. The kind of unit is an argument, and it is written in the output.
##   godot --headless --path . --script res://tests/bench/duel_ai_bench.gd -- greybox|mannequin [lods] [swords]
## `swords` takes the shield away from every fighter: the swords parry and bind each other (docs/TECH.md 5.11).
## `lods` spreads the animation levels of detail over the units as a battle seen from a distance does:
## 30 at LOD 0, 70 at LOD 1, 50 at LOD 2 (mannequin only). `mannequin lods` is the reference configuration
## of the phase 3 "150 soldiers" bench: real unit scene, duel AI, mixed LODs, fighting.
## Reports, per 60 Hz tick and for all 150 units: the cost of the AI controllers alone
## (DuelAIController.produce) and the whole Unit.simulate_tick (AI included).

const PAIRS: int = 75
const WARMUP_TICKS: int = 120
const MEASURED_TICKS: int = 600

var _root: Node3D
var _scene: PackedScene
var _mixed_lods: bool = false
var _swords: bool = false


func _initialize() -> void:
	await process_frame
	_scene = BenchUnitKind.scene_from_args(OS.get_cmdline_user_args())
	if _scene == null:
		quit(2)
		return
	_mixed_lods = OS.get_cmdline_user_args().has("lods")
	_swords = OS.get_cmdline_user_args().has("swords")
	print("Duel AI bench: %d %s units in %d duels (%d AI controllers)%s, %d measured ticks per scenario" % [
		PAIRS * 2, BenchUnitKind.name_of(_scene), PAIRS, PAIRS * 2, ", animation LODs 30/70/50" if _mixed_lods else "", MEASURED_TICKS])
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
			var unit := UnitSpawner.spawn(_root, position, 0.0 if side == 0 else PI, 1000 + i * 2 + side, side, controller, 0, true, tough, _scene)
			if _mixed_lods and unit.visual is UnitVisual:
				# Pairs 0-14 near (LOD 0, 30 units), 15-49 mid (LOD 1, 70), 50-74 far (LOD 2, 50).
				(unit.visual as UnitVisual).set_animation_lod(0 if i < 15 else (1 if i < 50 else 2))
			if _swords:
				unit.equipment.shield = null
			units.append(unit)
	for i: int in WARMUP_TICKS:
		await physics_frame
	var hits: Array[int] = [0]
	for unit: Unit in units:
		unit.hit_landed.connect(func(_info: HitInfo) -> void: hits[0] += 1)
	Unit.profiling = true
	Unit.profile_usec = 0
	Unit.profile_ticks = 0
	DuelAIController.profile_usec = 0
	MeleeSweep.profile_usec = 0
	MeleeSweep.targets_tested = 0
	MeleeSweep.swept_total = 0
	var resolver_script := load("res://game/combat/combat_resolver.gd") as GDScript
	resolver_script.set("profile_usec", 0)
	for i: int in MEASURED_TICKS:
		await physics_frame
	Unit.profiling = false
	var total_ms := float(Unit.profile_usec) / 1000.0 / float(MEASURED_TICKS)
	var ai_ms := float(DuelAIController.profile_usec) / 1000.0 / float(MEASURED_TICKS)
	# The end-of-tick resolver (queued hits; since the collision work, also the contact solver UnitContacts).
	var resolver_ms := float(resolver_script.get("profile_usec")) / 1000.0 / float(MEASURED_TICKS)
	# The sweep of the baked blades (MeleeSweep, inside the resolver): time per tick, blades swept and targets tested per tick.
	var sweep_ms := float(MeleeSweep.profile_usec) / 1000.0 / float(MEASURED_TICKS)
	print("  %-7s AI controllers: %.3f ms per tick for %d units (%.1f us per AI) | whole simulate_tick: %.3f ms | end-of-tick resolver %.3f ms (melee sweep %.3f ms: %.1f blades, %.1f targets tested per tick) | %d hits landed" % [
		preset, ai_ms, units.size(), ai_ms * 1000.0 / float(units.size()), total_ms, resolver_ms, sweep_ms,
		float(MeleeSweep.swept_total) / float(MEASURED_TICKS), float(MeleeSweep.targets_tested) / float(MEASURED_TICKS), hits[0]])
	_root.queue_free()
	await process_frame
