extends SceneTree
## Cost of the ambience (docs/TECH.md 5.12) with 150 soldiers fighting on the map. Not a blocking test.
##   godot --headless --audio-driver Dummy --path . --script res://tests/bench/ambience_bench.gd -- [--pairs 75] [--ticks 600]
## 75 AI duels (150 real units, their sound, the duel AI) on the central plain of battle_01, with the ambience director
## of the map stepped by hand once per 60 Hz tick (so a measure is the cost at 60 fps whatever the speed of the bench).
## Two runs of the same fight: the ambience off (director silent, no occlusion on the combat sounds, no noise hook) and on
## (wind, river, leaves, birds, occlusion of the ambience and of the combat sounds, noise memory).
## The difference of Unit.simulate_tick is what the ambience costs the simulation (it must be nothing: the ambience only
## listens); the director's own time is advance(); the rays are counted by the occlusion service. Headless, Dummy audio
## driver: nothing is audible and the mixing thread is not measured (the voice caps of AudioBudget bound it).

const WARMUP_TICKS: int = 120
const CENTRE := Vector2(-20.0, 80.0)
const COLUMNS: int = 15
const SPACING := Vector2(5.2, 6.4)
const GAP: float = 1.7

var _map: Node3D
var _terrain: Terrain3D
var _director: AmbienceDirector
var _hub: CombatAudio
var _units: Array[Unit] = []
var _pairs: Array[Dictionary] = []


func _initialize() -> void:
	await process_frame
	CombatResolver.new_game()
	var pair_count := int(_arg("--pairs", "75"))
	var ticks := int(_arg("--ticks", "600"))
	_map = (load("res://maps/battle_01/battle_01.tscn") as PackedScene).instantiate()
	root.add_child(_map)
	_terrain = _map.find_children("*", "Terrain3D", true, false).front() as Terrain3D
	_director = _map.get_node("Ambience") as AmbienceDirector
	_director.set_process(false)
	_hub = CombatAudio.of(self)
	for i in 30:
		await physics_frame
	var ground := _ground(Vector3(CENTRE.x, 0.0, CENTRE.y))
	# The listener stands at the edge of the melee, where the fight is loud and many sounds are in range.
	_hub.listener_override = ground + Vector3(0.0, 1.7, 55.0)
	_hub.refresh_listener()
	_spawn_duels(pair_count)
	print("Ambience bench: %d units (%d duels) on battle_01, %d measured ticks per run, audio driver %s" % [pair_count * 2, pair_count, ticks, AudioServer.get_driver_name()])
	Unit.profiling = true
	var off: Dictionary = await _run(false, ticks)
	var on: Dictionary = await _run(true, ticks)
	Unit.profiling = false
	print("  simulation: %.3f ms/tick without the ambience, %.3f ms/tick with (%+.3f ms)" % [off["sim_ms"], on["sim_ms"], on["sim_ms"] - off["sim_ms"]])
	print("  combat sounds: %.1f requests/tick, hub.request %.3f ms/tick without, %.3f ms/tick with (%+.3f ms: the occlusion of the combat sounds)" % [on["requests"], off["request_ms"], on["request_ms"], on["request_ms"] - off["request_ms"]])
	print("  director advance(): %.1f us per 60 Hz frame (%.3f ms), worst %.0f us" % [on["advance_us"], on["advance_us"] / 1000.0, on["advance_worst_us"]])
	print("  occlusion: %.1f rays/s (%d measures: %d ambience, %d combat, %d from cache, %d refused), %.1f us per tick, %d combat sounds dulled" % [
		on["rays_per_s"], on["measures"], on["measures"] - on["combat_measures"], on["combat_measures"], on["cache_hits"], on["denied"], on["occlusion_us"], on["occluded"]])
	print("  voices: ambience at most %d (cap %d), birds at most %d (cap %d), combat at most %d | noises remembered: %d, bird calls: %d" % [
		on["peak_ambience"], _hub.budget.max_ambience_voices, on["peak_birds"], _hub.budget.max_bird_voices, on["peak_combat"], on["noises"], on["calls"]])
	physics_frame.disconnect(_revive)
	_hub.stop_all()
	_director.chorus.stop_all()
	_map.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	quit()


func _run(ambience_on: bool, ticks: int) -> Dictionary:
	_hub.occlusion = _director.occlusion if ambience_on else null
	if ambience_on and not _hub.noise_made.is_connected(_director._on_noise):
		_hub.noise_made.connect(_director._on_noise)
	if not ambience_on and _hub.noise_made.is_connected(_director._on_noise):
		_hub.noise_made.disconnect(_director._on_noise)
	_hub.stop_all()
	for i in WARMUP_TICKS:
		await physics_frame
		if ambience_on:
			_director.advance(1.0 / 60.0)
	for counters: Dictionary in _hub.stats:
		for key: String in counters:
			counters[key] = 0
	_hub.request_usec = 0
	_hub.request_count = 0
	_hub.occluded_count = 0
	Unit.profile_usec = 0
	Unit.profile_ticks = 0
	CombatResolver.profile_usec = 0
	var occ := _director.occlusion
	occ.rays_total = 0
	occ.measures = 0
	occ.combat_measures = 0
	occ.cache_hits = 0
	occ.denied = 0
	occ.usec = 0
	_director.advance_usec = 0
	_director.advance_calls = 0
	var worst := 0.0
	var peak_ambience := 0
	var peak_birds := 0
	var peak_combat := 0
	for i in ticks:
		await physics_frame
		if ambience_on:
			var before := Time.get_ticks_usec()
			_director.advance(1.0 / 60.0)
			worst = maxf(worst, float(Time.get_ticks_usec() - before))
			var birds := _director.chorus.playing_count()
			var total := birds
			for name: StringName in _director.layer_names():
				total += 1 if _director.layer(name).is_playing() else 0
			peak_birds = maxi(peak_birds, birds)
			peak_ambience = maxi(peak_ambience, total)
		peak_combat = maxi(peak_combat, _hub.total_players())
	var seconds := float(ticks) / 60.0
	var requests := 0
	for counters: Dictionary in _hub.stats:
		requests += int(counters["requests"])
	return {
		"sim_ms": float(Unit.profile_usec + CombatResolver.profile_usec) / 1000.0 / float(ticks),
		"requests": float(requests) / float(ticks),
		"request_ms": float(_hub.request_usec) / 1000.0 / float(ticks),
		"advance_us": float(_director.advance_usec) / float(maxi(_director.advance_calls, 1)),
		"advance_worst_us": worst,
		"rays_per_s": float(occ.rays_total) / seconds,
		"measures": occ.measures,
		"combat_measures": occ.combat_measures,
		"cache_hits": occ.cache_hits,
		"denied": occ.denied,
		"occlusion_us": float(occ.usec) / float(ticks),
		"occluded": _hub.occluded_count,
		"peak_ambience": peak_ambience,
		"peak_birds": peak_birds,
		"peak_combat": peak_combat,
		"noises": _director.noise.events.size(),
		"calls": _director.chorus.calls.size(),
	}


func _spawn_duels(count: int) -> void:
	var rows := ceili(float(count) / COLUMNS)
	for i in count:
		var column := i % COLUMNS
		var row := i / COLUMNS
		var offset := Vector3((float(column) - float(COLUMNS - 1) * 0.5) * SPACING.x, 0.0, (float(row) - float(rows - 1) * 0.5) * SPACING.y)
		var pair := {"units": [], "controllers": [], "at": []}
		for side in 2:
			var controller := DuelAIController.new()
			var level: String = ["hard", "normal"][(side + i) % 2]
			controller.difficulty = load("res://game/data/ai/duel_ai_%s.tres" % level) as DuelAIDifficulty
			controller.rng_seed = 31000 + i * 2 + side
			var at := _ground(Vector3(CENTRE.x, 0.0, CENTRE.y) + offset + Vector3(0.0, 0.0, GAP if side == 0 else -GAP))
			var stats := UnitStats.new()
			stats.max_health = 100.0
			var unit := UnitSpawner.spawn(_map, at, 0.0 if side == 0 else PI, 10 + i * 2 + side, side, controller, 0, true, stats)
			pair["units"].append(unit)
			pair["controllers"].append(controller)
			pair["at"].append(at)
			_units.append(unit)
		for side in 2:
			(pair["controllers"][side] as DuelAIController).set_target(pair["units"][1 - side])
		_pairs.append(pair)
	# A duel that ended gets up again, so the melee lasts through the whole measure.
	physics_frame.connect(_revive)


func _revive() -> void:
	for i in _pairs.size():
		var units: Array = _pairs[i]["units"]
		if (units[0] as Unit).is_dead or (units[1] as Unit).is_dead:
			_pairs[i]["dead"] = int(_pairs[i].get("dead", 0)) + 1
			if int(_pairs[i]["dead"]) >= 90:
				_pairs[i]["dead"] = 0
				for side in 2:
					(units[side] as Unit).respawn(Transform3D(Basis(Vector3.UP, 0.0 if side == 0 else PI), _pairs[i]["at"][side]))


func _ground(at: Vector3) -> Vector3:
	var height: float = _terrain.data.get_height(Vector3(at.x, 0.0, at.z)) if _terrain != null else 0.0
	if is_nan(height):
		height = 0.0
	return Vector3(at.x, height + 0.05, at.z)


func _arg(flag: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback
