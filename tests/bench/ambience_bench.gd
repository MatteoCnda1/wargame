extends SceneTree
## Cost of the ambience (docs/TECH.md 5.12) with 150 soldiers fighting on the map. Not a blocking test.
##   godot --headless --audio-driver Dummy --path . --script res://tests/bench/ambience_bench.gd -- [--pairs 75] [--ticks 600]
## 75 AI duels (150 real units, their sound, the duel AI) on the central plain of battle_01, with the ambience director
## of the map stepped by hand once per 60 Hz tick (so a measure is the cost at 60 fps whatever the speed of the bench).
## The same fight is REPLAYED for each pass (the units are freed and spawned again with the same seeds: the digest of the
## end of the pass proves the fights identical), and the passes ALTERNATE: ambience off, on, off, on. The machine drifts
## (thermal, other jobs): an off pass and an on pass minutes apart do not measure the ambience, two interleaved ones do.
## Off: director silent, no occlusion on the combat sounds, no hook of the hub. On: wind, river, leaves, birds, crows,
## horses, troops, occlusion of the ambience and of the combat sounds, noise memory.
## Two listeners: at the edge of the melee (loud, many combat sounds in range), and in a place of the map near the river
## and at a forest edge (where the occlusion of the river and the leaves and the birds work). The difference of
## Unit.simulate_tick is what the ambience costs the simulation (it must be nothing: the ambience only listens, and the
## digests prove it); the director's own time is advance(); the rays are counted by the occlusion service. Headless, Dummy
## audio driver: nothing is audible and the mixing thread is not measured (the voice caps of AudioBudget bound it).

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
var _pair_count: int = 75
var _revive_connected: bool = false


func _initialize() -> void:
	await process_frame
	_pair_count = int(_arg("--pairs", "75"))
	var ticks := int(_arg("--ticks", "600"))
	var rounds := int(_arg("--rounds", "2"))
	_map = (load("res://maps/battle_01/battle_01.tscn") as PackedScene).instantiate()
	root.add_child(_map)
	_terrain = _map.find_children("*", "Terrain3D", true, false).front() as Terrain3D
	_director = _map.get_node("Ambience") as AmbienceDirector
	_director.set_process(false)
	_hub = CombatAudio.of(self)
	for i in 30:
		await physics_frame
	var ground := _ground(Vector3(CENTRE.x, 0.0, CENTRE.y))
	var listeners := {
		# At the edge of the melee, where the fight is loud and many sounds are in range.
		"melee": ground + Vector3(0.0, 1.7, 55.0),
		# At a forest edge near the river: the occlusion of the river and the leaves, the birds and the troops' effect on them.
		"river_forest": _find_river_forest_spot(),
	}
	print("Ambience bench: %d units (%d duels) on battle_01, %d measured ticks per pass, %d rounds of off/on passes per listener, audio driver %s" % [
		_pair_count * 2, _pair_count, ticks, rounds, AudioServer.get_driver_name()])
	Unit.profiling = true
	for listener_name: String in listeners:
		_hub.listener_override = listeners[listener_name]
		_hub.refresh_listener()
		var off: Array[Dictionary] = []
		var on: Array[Dictionary] = []
		for round_index in rounds:
			off.append(await _pass(false, ticks))
			on.append(await _pass(true, ticks))
		_report(listener_name, listeners[listener_name], off, on)
	Unit.profiling = false
	await _measure_crows(listeners["river_forest"])
	if _revive_connected:
		physics_frame.disconnect(_revive)
	_hub.stop_all()
	_director.chorus.stop_all()
	_map.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	quit()


## A spot of the map within 45 m of the river and at a forest edge, found by scanning the central half of the map.
func _find_river_forest_spot() -> Vector3:
	var best := Vector2(240.0, 70.0)
	var best_score := INF
	var field := _director.field
	for ix in range(-300, 420, 10):
		for iz in range(-300, 300, 10):
			var p := Vector2(float(ix), float(iz))
			if field.river == null or not field.river.is_valid():
				continue
			var river: float = field.river.nearest(p).distance
			var forest := field.forest_density(p)
			var score := absf(river - 30.0) + absf(forest - 0.35) * 120.0
			if score < best_score:
				best_score = score
				best = p
	return _ground(Vector3(best.x, 0.0, best.y)) + Vector3(0.0, 1.7, 0.0)


## The cost of the crows on the dead (they come 75 s after a fight, longer than a pass): twelve bodies near the listener, no men,
## the arrival delay cut to a few seconds, then 40 s of ticks timed.
func _measure_crows(at: Vector3) -> void:
	for unit in _units:
		if is_instance_valid(unit):
			unit.queue_free()
	_units.clear()
	if _revive_connected:
		physics_frame.disconnect(_revive)
		_revive_connected = false
	await physics_frame
	_reset_ambience()
	_set_ambience(true)
	var settings := _director.settings
	var saved := [settings.carrion_delay, settings.carrion_arrival_interval]
	settings.carrion_delay = 3.0
	settings.carrion_arrival_interval = 2.0
	_hub.listener_override = at
	_hub.refresh_listener()
	for i in 12:
		_hub.report_body(7000 + i, at + Vector3(25.0 + float(i % 4) * 2.0, 0.0, float(i / 4) * 2.0 - 2.0), true)
	var total := 0.0
	var worst := 0.0
	var frames := 0
	var peak := 0
	var calls_before := _director.chorus.calls.size()
	for i in 2400:
		var before := Time.get_ticks_usec()
		_director.advance(1.0 / 60.0)
		var spent := float(Time.get_ticks_usec() - before)
		total += spent
		worst = maxf(worst, spent)
		frames += 1
		peak = maxi(peak, _director.chorus.scavenger_playing_count())
	print("\n== crows on twelve bodies 25 m away (arrival delay cut to 3 s): %d crows landed, %d calls, voices at most %d (cap %d), advance() %.0f us per frame, worst %.0f us" % [
		_director.carrion.bird_count(), _director.chorus.calls.size() - calls_before, peak, _director.chorus.reserved_cap, total / float(maxi(frames, 1)), worst])
	settings.carrion_delay = saved[0]
	settings.carrion_arrival_interval = saved[1]
	_reset_ambience()


func _report(listener_name: String, at: Vector3, off: Array[Dictionary], on: Array[Dictionary]) -> void:
	var river: float = _director.field.river.nearest(Vector2(at.x, at.z)).distance
	print("\n== listener %s at (%.0f, %.0f): river %.0f m, forest density %.2f" % [listener_name, at.x, at.z, river, _director.field.forest_density(Vector2(at.x, at.z))])
	var identical := true
	for pass_result: Dictionary in off + on:
		identical = identical and pass_result["digest"] == off[0]["digest"]
	print("  the replayed fight is identical in all %d passes (digest of every unit's place and health): %s" % [off.size() + on.size(), "yes" if identical else "NO: the passes are not comparable"])
	print("  simulation ms/tick: off %s, on %s -> %+.3f ms (the ambience only listens)" % [_series(off, "sim_ms"), _series(on, "sim_ms"), _mean(on, "sim_ms") - _mean(off, "sim_ms")])
	print("  combat sounds: %.1f requests/tick, hub.request ms/tick: off %s, on %s -> %+.3f ms (the occlusion of the combat sounds)" % [
		_mean(on, "requests"), _series(off, "request_ms"), _series(on, "request_ms"), _mean(on, "request_ms") - _mean(off, "request_ms")])
	print("  director advance(): %s us per 60 Hz frame (%.3f ms), worst %.0f us" % [_series(on, "advance_us"), _mean(on, "advance_us") / 1000.0, _max(on, "advance_worst_us")])
	print("  occlusion: %.1f rays/s (%.0f measures: %.0f ambience, %.0f combat, %.0f from cache, %.0f refused), %.1f us per tick, %.0f combat sounds dulled" % [
		_mean(on, "rays_per_s"), _mean(on, "measures"), _mean(on, "measures") - _mean(on, "combat_measures"), _mean(on, "combat_measures"), _mean(on, "cache_hits"), _mean(on, "denied"), _mean(on, "occlusion_us"), _mean(on, "occluded")])
	print("  of which for the ambience's own sources: %.0f measures in %.0f s (river, leaves, birds)  | bird calls %.0f, troop clusters seen %.0f, crows %.0f, horse sounds %.0f" % [
		_mean(on, "measures") - _mean(on, "combat_measures"), float(on[0]["ticks"]) / 60.0, _mean(on, "calls"), _mean(on, "troop_clusters"), _mean(on, "carrion_events"), _mean(on, "horse_events")])
	print("  voices: ambience at most %.0f (cap %d), birds at most %.0f (cap %d), crows at most %.0f (cap %d), combat at most %.0f | noises remembered: %.0f" % [
		_max(on, "peak_ambience"), _hub.budget.max_ambience_voices, _max(on, "peak_birds"), _hub.budget.max_bird_voices, _max(on, "peak_crows"), _director.chorus.reserved_cap, _max(on, "peak_combat"), _mean(on, "noises")])


func _mean(results: Array[Dictionary], key: String) -> float:
	var total := 0.0
	for r in results:
		total += float(r[key])
	return total / float(maxi(results.size(), 1))


func _max(results: Array[Dictionary], key: String) -> float:
	var best := 0.0
	for r in results:
		best = maxf(best, float(r[key]))
	return best


## "mean (min..max)" of a measure over the passes of one mode.
func _series(results: Array[Dictionary], key: String) -> String:
	var low := INF
	var high := -INF
	for r in results:
		low = minf(low, float(r[key]))
		high = maxf(high, float(r[key]))
	return "%.3f (%.3f..%.3f)" % [_mean(results, key), low, high]


## One pass: the same fight from the start (the units are spawned again with the same seeds), measured for `ticks` ticks.
func _pass(ambience_on: bool, ticks: int) -> Dictionary:
	await _replay_fight()
	_reset_ambience()
	_set_ambience(ambience_on)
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
	var peak_crows := 0
	var peak_combat := 0
	var troop_clusters := 0
	for i in ticks:
		await physics_frame
		if ambience_on:
			var before := Time.get_ticks_usec()
			_director.advance(1.0 / 60.0)
			worst = maxf(worst, float(Time.get_ticks_usec() - before))
			var birds := _director.chorus.playing_count()
			var crows := _director.chorus.scavenger_playing_count()
			var total := birds + crows
			for name: StringName in _director.layer_names():
				total += 1 if _director.layer(name).is_playing() else 0
			peak_birds = maxi(peak_birds, birds)
			peak_crows = maxi(peak_crows, crows)
			peak_ambience = maxi(peak_ambience, total)
			if i % 60 == 0:
				troop_clusters += _director.troops.clusters(_director.clock).size()
		peak_combat = maxi(peak_combat, _hub.total_players())
	var seconds := float(ticks) / 60.0
	var requests := 0
	for counters: Dictionary in _hub.stats:
		requests += int(counters["requests"])
	return {
		"ticks": ticks,
		"digest": _digest(),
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
		"peak_crows": peak_crows,
		"peak_combat": peak_combat,
		"noises": _director.noise.events.size(),
		"calls": _director.chorus.calls.size(),
		"troop_clusters": troop_clusters,
		"carrion_events": _director.carrion.log.size(),
		"horse_events": _director.horses.events.size() if _director.horses != null else 0,
	}


## Switches the whole ambience on or off: its hooks into the hub (noises, steps, bodies, the ray service).
func _set_ambience(on: bool) -> void:
	_hub.occlusion = _director.occlusion if on else null
	var hooks: Array = [[_hub.noise_made, _director._on_noise], [_hub.footstep_made, _director._on_step], [_hub.body_changed, _director._on_body]]
	for hook: Array in hooks:
		var hook_signal: Signal = hook[0]
		var handler: Callable = hook[1]
		if on and not hook_signal.is_connected(handler):
			hook_signal.connect(handler)
		if not on and hook_signal.is_connected(handler):
			hook_signal.disconnect(handler)


func _reset_ambience() -> void:
	_director.noise.events.clear()
	_director.troop_memory.events.clear()
	_director.troops._cells.clear()
	_director.carrion.sites.clear()
	_director.carrion._body_site.clear()
	_director.carrion.log.clear()
	_director.chorus.stop_all()
	_director.chorus.calls.clear()
	_director._battle = 0.0
	if _director.horses != null:
		_director.horses.events.clear()
		for line in _director.horses.lines:
			line.agitation = 0.0


## What the fight came to: the place and health of every unit (the ambience must not change it).
func _digest() -> int:
	var h := 17
	for unit in _units:
		h = (h * 31 + hash(Vector3i((unit.global_position * 1000.0).round()))) & 0x7fffffff
		h = (h * 31 + int(unit.health.value * 100.0)) & 0x7fffffff
	return h


## Frees the units of the last pass and spawns the same ones again with the same seeds.
func _replay_fight() -> void:
	if _revive_connected:
		physics_frame.disconnect(_revive)
		_revive_connected = false
	for unit in _units:
		if is_instance_valid(unit):
			unit.queue_free()
	_units.clear()
	_pairs.clear()
	for i in 4:
		await physics_frame
	CombatResolver.new_game()
	_spawn_duels(_pair_count)
	for i in 4:
		await physics_frame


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
	_revive_connected = true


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
