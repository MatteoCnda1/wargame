extends SceneTree
## Micro-bench of the unit simulation (not a blocking test; to keep for the phase 3 "150 soldiers" bench).
##   godot --headless --path . --script res://tests/bench/units_bench.gd -- greybox|mannequin [scenario ...]
## 150 units (greybox or mannequin: the first argument says which, and the output repeats it), seven scenarios: standing, walking, a tight formation, two blocks that run into
## each other, fighting (75 pairs, swords traced against hitboxes) and corpses.
## Reports the CPU time of Unit.simulate_tick (all units, per 60 Hz tick) and the engine's own
## physics-process monitor. Headless: no rendering cost, no animation, no physics-server step time.
## With scenario names after `--` only those run (`standing`, `walking`, `formation`, `blocks`,
## `fighting`, `corpses`, `mixed`, `volley`, `stuck`).
## `volley`: 50 archers loose two volleys at 100 men 52 m away (100 ticks of draw, about 100 ticks of flight); the cost of the
## projectile system is reported per round in which something flies. `stuck`: 300 arrows stuck in the ground, 60 more in flight,
## and the cost of drawing them (ProjectileView, per frame). `ai_volley`: 50 archers driven by RangedAIController (hard) at 100
## men 52 m away; `ai_volley_every_tick` is the same with the firing solution worked out every tick instead of every 6 (what the
## stagger saves). `dense`: 149 men of the duel AI packed 0.75 m apart under a rain of arrows that keeps the air at the
## limit of `max_in_flight` (the cost of the sweep, of the grid and of the arrow reflex of every swordsman).
## The combat resolver (end-of-tick hit resolution) runs inside the physics frame but outside
## Unit.simulate_tick: its cost is reported apart when it exists ("resolver" column).

const UNIT_COUNT: int = 150
const WARMUP_TICKS: int = 60
const MEASURED_TICKS: int = 300
const ALL_SCENARIOS: Array[String] = ["standing", "walking", "formation", "blocks", "fighting", "corpses", "mixed", "volley", "stuck", "ai_volley", "ai_volley_every_tick", "dense"]

var _root: Node3D
## `greybox` (simulation cost only) or `mannequin` (the real unit scene), from the command line.
var _scene: PackedScene


func _initialize() -> void:
	await process_frame
	var wanted: Array[String] = []
	_scene = BenchUnitKind.scene_from_args(OS.get_cmdline_user_args())
	if _scene == null:
		quit(2)
		return
	for arg: String in OS.get_cmdline_user_args():
		if ALL_SCENARIOS.has(arg):
			wanted.append(arg)
	if wanted.is_empty():
		wanted = ALL_SCENARIOS
	print("Units bench: %d %s units, %d measured ticks per scenario" % [UNIT_COUNT, BenchUnitKind.name_of(_scene), MEASURED_TICKS])
	for scenario: String in wanted:
		await _run_scenario(scenario)
	quit()


func _run_scenario(scenario: String) -> void:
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
	tough.max_stamina = 1.0e9
	var units: Array[Unit] = _spawn(scenario, tough)
	for i: int in WARMUP_TICKS:
		await physics_frame
	Unit.profiling = true
	Unit.profile_usec = 0
	Unit.profile_ticks = 0
	_reset_resolver_profile()
	ProjectileSystem.reset()
	ProjectileSystem.profile_usec = 0
	ProjectileSystem.profile_rounds = 0
	var view: ProjectileView = null
	var view_usec: int = 0
	var launched: Array[int] = [0]
	var count_launches := Callable()
	var projectile_scenario := ["volley", "stuck", "ai_volley", "ai_volley_every_tick", "dense"].has(scenario)
	if projectile_scenario:
		view = ProjectileView.new()
		_root.add_child(view)
		count_launches = func(_shot: ProjectileSystem.Shot) -> void: launched[0] += 1
		ProjectileSystem.events.launched.connect(count_launches)
	var peak_flying: int = 0
	var peak_stuck: int = 0
	var monitor_sum := 0.0
	var monitor_max := 0.0
	var hits: Array[int] = [0]
	for unit: Unit in units:
		unit.hit_landed.connect(func(_info: HitInfo) -> void: hits[0] += 1)
	for i: int in MEASURED_TICKS:
		await physics_frame
		if scenario == "stuck":
			_feed_stuck(units, i)
		elif scenario == "dense":
			_feed_rain(units, i)
		elif scenario == "volley" and i == 60:
			for unit: Unit in units:
				if unit.equipment.slot == Unit.WeaponSlot.BOW:
					unit.ranged.set_nocked(true) # the second volley starts with an arrow on the string (a nocking takes 90 ticks)
		if view != null:
			var started := Time.get_ticks_usec()
			view._process(0.0166)
			view_usec += Time.get_ticks_usec() - started
			peak_flying = maxi(peak_flying, ProjectileSystem.flying.size())
			peak_stuck = maxi(peak_stuck, ProjectileSystem.stuck.size())
		var value := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		monitor_sum += value
		monitor_max = maxf(monitor_max, value)
	Unit.profiling = false
	var per_tick_ms := float(Unit.profile_usec) / 1000.0 / float(MEASURED_TICKS)
	var resolver_ms := _resolver_ms()
	print("  %-9s simulate_tick: %.3f ms per tick for %d units (%.1f us per unit)%s | engine physics_process monitor: avg %.3f ms, max %.3f ms%s" % [
		scenario, per_tick_ms, units.size(), per_tick_ms * 1000.0 / float(units.size()),
		(" | resolver %.3f ms" % resolver_ms) if resolver_ms >= 0.0 else "",
		monitor_sum / float(MEASURED_TICKS), monitor_max,
		(" | %d hits landed" % hits[0]) if scenario == "fighting" or scenario == "mixed" else ""])
	if projectile_scenario:
		var rounds: int = maxi(ProjectileSystem.profile_rounds, 1)
		print("            projectiles: %d launched, peak %d in flight and %d stuck | ProjectileSystem.end_round: %.3f ms per round with projectiles (%d rounds, %.3f ms averaged over all %d ticks) | ProjectileView._process: %.3f ms per frame (%d projectiles drawn at the end)" % [
			launched[0], peak_flying, peak_stuck, float(ProjectileSystem.profile_usec) / 1000.0 / float(rounds), ProjectileSystem.profile_rounds,
			float(ProjectileSystem.profile_usec) / 1000.0 / float(MEASURED_TICKS), MEASURED_TICKS, float(view_usec) / 1000.0 / float(MEASURED_TICKS),
			view.drawn()[0] + view.drawn()[1]])
	if count_launches.is_valid():
		# A lambda left on the static signal takes the engine down at exit.
		ProjectileSystem.events.launched.disconnect(count_launches)
	ProjectileSystem.reset()
	_root.queue_free()
	await process_frame


## `stuck`: sixty arrows loosed into the ground at the start (and later re-loosed) so that 300 are stuck while others fly.
func _feed_stuck(units: Array[Unit], tick_index: int) -> void:
	if tick_index % 6 != 0 or tick_index > 270:
		return
	var data := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	for k: int in 10:
		var unit: Unit = units[(tick_index / 6 * 10 + k) % units.size()]
		var origin := unit.global_position + Vector3(0.0, 1.5, -1.0 - 0.3 * k)
		ProjectileSystem.launch(unit, data, origin, Vector3(0.0, -30.0, -12.0), tick_index * 10 + k, 1.0)


## `dense`: six arrows every other tick, from a shooter 40 m behind the crowd, each at another man (the air stays full).
func _feed_rain(units: Array[Unit], tick_index: int) -> void:
	if tick_index % 2 != 0 or tick_index > 270:
		return
	var data := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	var shooter: Unit = units[0]
	for k: int in 6:
		var target: Unit = units[1 + (tick_index * 7 + k * 13) % (units.size() - 1)]
		var from := shooter.global_position + Vector3(0.0, 1.6, 0.0)
		var aim := target.global_position + Vector3(0.0, 1.2, 0.0)
		var flat := Vector2(aim.x - from.x, aim.z - from.z)
		var pitch := 0.1 + 0.00035 * flat.length() # about right for 50 m/s over 40 to 60 m
		var direction := Vector3(flat.x, 0.0, flat.y).normalized() * cos(pitch) + Vector3(0.0, sin(pitch), 0.0)
		ProjectileSystem.launch(shooter, data, from, direction * 50.0, tick_index * 10 + k, 1.0)


func _spawn_unit(parent: Node, position: Vector3, yaw: float, unit_id: int, army_id: int, controller: UnitController, player_id: int, auto_tick: bool, stats: UnitStats) -> Unit:
	return UnitSpawner.spawn(parent, position, yaw, unit_id, army_id, controller, player_id, auto_tick, stats, _scene)


func _spawn(scenario: String, tough: UnitStats) -> Array[Unit]:
	var units: Array[Unit] = []
	match scenario:
		"fighting", "mixed":
			for i: int in UNIT_COUNT / 2:
				var origin := Vector3(float(i % 10) * 6.0 - 30.0, 0.0, float(i / 10) * 8.0)
				var script := ScriptedController.new()
				for swing: int in 12:
					script.attack(10 + swing * 40)
				units.append(_spawn_unit(_root, origin, 0.0, 1000 + i * 2, 0, script, 0, true, tough))
				units.append(_spawn_unit(_root, origin + Vector3(0.0, 0.0, -1.4), PI, 1001 + i * 2, 1, ScriptedController.new().block(0, true), 0, true, tough))
		"volley":
			# 50 archers in a row of 50 loose at 100 men standing 52 m away, two volleys.
			var block_centre := Vector3(0.0, 0.0, -52.0)
			for i: int in 50:
				var from := Vector3(float(i) * 1.5 - 36.75, 0.0, 0.0)
				var to := block_centre + Vector3((float(i) - 24.5) * 0.7, 0.0, 0.0)
				var yaw := atan2(-(to.x - from.x), -(to.z - from.z))
				var script := ScriptedController.new().look(0, yaw, 0.0).block(1, true)
				script.attack(5 + i % 7, 100)
				script.attack(190 + i % 5, 100)
				var archer := _spawn_unit(_root, from, 0.0, 1000 + i, 0, script, 0, true, tough)
				archer.equipment.slot = Unit.WeaponSlot.BOW
				archer.ranged.reset()
				archer.ranged.set_nocked(true)
				archer.solid.reset()
				units.append(archer)
			for i: int in 100:
				var at := block_centre + Vector3(float(i % 25) * 1.2 - 14.4, 0.0, -float(i / 25) * 1.2)
				units.append(_spawn_unit(_root, at, PI, 2000 + i, 1, DummyController.new(), 0, true, tough))
		"ai_volley", "ai_volley_every_tick":
			var block_centre := Vector3(0.0, 0.0, -52.0)
			var difficulty := (load("res://game/data/ai/ranged_ai_hard.tres") as RangedAIDifficulty).duplicate() as RangedAIDifficulty
			difficulty.preferred_distance = 52.0
			difficulty.min_distance = 20.0
			difficulty.max_distance = 80.0
			difficulty.sight_range = 120.0
			difficulty.solution_interval_ticks = 6 if scenario == "ai_volley" else 1
			for i: int in 50:
				var ai := RangedAIController.new()
				ai.difficulty = difficulty
				ai.rng_seed = 100 + i
				var archer := _spawn_unit(_root, Vector3(float(i) * 1.5 - 36.75, 0.0, 0.0), 0.0, 1000 + i, 0, ai, 0, true, tough)
				archer.equipment.slot = Unit.WeaponSlot.BOW
				archer.ranged.reset()
				archer.ranged.set_nocked(true)
				archer.solid.reset()
				units.append(archer)
			for i: int in 100:
				var at := block_centre + Vector3(float(i % 25) * 1.2 - 14.4, 0.0, -float(i / 25) * 1.2)
				units.append(_spawn_unit(_root, at, PI, 2000 + i, 1, DummyController.new(), 0, true, tough))
		"dense":
			var shooter := _spawn_unit(_root, Vector3(0.0, 0.0, 40.0), 0.0, 1000, 0, ScriptedController.new(), 0, true, tough)
			units.append(shooter)
			for i: int in UNIT_COUNT - 1:
				var at := Vector3(float(i % 15) * 0.75 - 5.0, 0.0, float(i / 15) * 0.75 - 6.0)
				var ai := DuelAIController.new()
				ai.rng_seed = 5 + i
				units.append(_spawn_unit(_root, at, 0.0, 2000 + i, 1, ai, 0, true, tough))
		"stuck":
			for i: int in UNIT_COUNT:
				var origin := Vector3(float(i % 15) * 3.0 - 21.0, 0.0, float(i / 15) * 3.0)
				units.append(_spawn_unit(_root, origin, 0.0, 1000 + i, i % 2, ScriptedController.new(), 0, true, tough))
		"formation":
			# Touching capsules (0.75 m apart), all walking the same way: the physics pushes constantly.
			for i: int in UNIT_COUNT:
				var origin := Vector3(float(i % 15) * 0.75 - 5.0, 0.0, float(i / 15) * 0.75)
				units.append(_spawn_unit(_root, origin, 0.0, 1000 + i, 0, ScriptedController.new().move(0, Vector2(0.0, 1.0)), 0, true, null))
		"blocks":
			# Two blocks of 75 walking into each other (they meet around the 60th tick and then shove).
			for i: int in UNIT_COUNT:
				var block := i % 2
				var index := i / 2
				var column := float(index % 15) * 0.75 - 5.0
				var row := float(index / 15) * 0.75
				var origin := Vector3(column, 0.0, -10.0 - row if block == 0 else 10.0 + row)
				var yaw := 0.0 if block == 0 else PI
				var direction := Vector2(0.0, 1.0)
				units.append(_spawn_unit(_root, origin, yaw, 1000 + i, block, ScriptedController.new().move(0, direction), 0, true, null))
		"corpses":
			for i: int in UNIT_COUNT:
				var origin := Vector3(float(i % 15) * 3.0 - 21.0, 0.0, float(i / 15) * 3.0)
				units.append(_spawn_unit(_root, origin, 0.0, 1000 + i, i % 2, ScriptedController.new(), 0, true, null))
			for unit: Unit in units:
				unit.combat.kill()
		_:
			for i: int in UNIT_COUNT:
				var origin := Vector3(float(i % 15) * 3.0 - 21.0, 0.0, float(i / 15) * 3.0)
				var script := ScriptedController.new()
				if scenario == "walking":
					script.move(0, Vector2(0.0, 1.0))
				units.append(_spawn_unit(_root, origin, 0.0, 1000 + i, i % 2, script, 0, true, null))
	if scenario == "mixed":
		# The "150 soldiers" mix of the mannequin: 30 units evaluated every tick (LOD 0), 70 every few ticks
		# (LOD 1), 50 frozen (LOD 2); the fights go on around them.
		for i: int in units.size():
			var visual: Node = units[i].visual
			if visual.has_method(&"set_animation_lod"):
				visual.call(&"set_animation_lod", 0 if i < 30 else (1 if i < 100 else 2))
	return units


## Time spent by the end-of-tick hit resolver in the measured window (ms per tick), or -1 when the
## build has no resolver.
func _resolver_ms() -> float:
	var script := load("res://game/combat/combat_resolver.gd") as GDScript if ResourceLoader.exists("res://game/combat/combat_resolver.gd") else null
	if script == null:
		return -1.0
	return float(script.get("profile_usec")) / 1000.0 / float(MEASURED_TICKS)


func _reset_resolver_profile() -> void:
	if ResourceLoader.exists("res://game/combat/combat_resolver.gd"):
		(load("res://game/combat/combat_resolver.gd") as GDScript).set("profile_usec", 0)
