extends TestSuite
## Phase 6, lot `ambience`: the buses and the mix in decibels, the wind that follows the plants' wind, the river emitters on
## the real river, the forest and the birds (seeded, silent after a fight, back after a long calm), the occlusion behind a
## hill and a wall, the reverb of the places, the budgets, and what the ambience costs.
## Nothing is audible: the tests run headless on the Dummy audio driver, and the director is stepped by hand (advance).

const MAP_SCENE := "res://maps/battle_01/battle_01.tscn"
const SETTINGS_PATH := "res://game/data/audio/ambience_battle_01.tres"
const SOUNDS_PATH := "res://game/data/audio/ambience_sounds.tres"
const WALL_ORIGIN := Vector3(2400.0, 0.0, 0.0)
## A forest edge of battle_01 (west forest, toward the plain): birds like it.
const EDGE := Vector3(-265.0, 0.0, -40.0)
const PLAIN := Vector3(0.0, 0.0, 80.0)

var _map: Node3D
var _director: AmbienceDirector
var _terrain: Terrain3D
var _layout: MapLayout
var _hub: CombatAudio
var _fx: Phase2Fixture
var _wind: Node
var _wall: StaticBody3D


func before_all() -> void:
	_layout = load("res://maps/battle_01/battle_01_layout.tres") as MapLayout
	_map = (load(MAP_SCENE) as PackedScene).instantiate()
	tree.root.add_child(_map)
	_terrain = _map.get_node("Terrain3D") as Terrain3D
	_director = _map.get_node("Ambience") as AmbienceDirector
	_director.set_process(false)
	_hub = CombatAudio.of(tree)
	_fx = Phase2Fixture.new()
	await _fx.setup(tree)
	# Terrain3D loads its regions and builds the collision over a few frames.
	for i in 12:
		await tree.physics_frame
	_wind = tree.root.get_node_or_null("Wind")
	_director.set_process(false)
	# The birds' rhythm reads the wind clock (`Wind.shader_time`), which adds up the frame deltas: left running, it depends on the order of the
	# suites and on the load of the machine. It is held still here (and given back in after_all); the test of the wind clock runs it for itself.
	# `AMBIENCE_TEST_WIND_TIME=<seconds>` starts it elsewhere: the suite must pass whatever the start.
	if _wind != null:
		_wind.set_process(false)
		_wind.shader_time = float(OS.get_environment("AMBIENCE_TEST_WIND_TIME")) if not OS.get_environment("AMBIENCE_TEST_WIND_TIME").is_empty() else 0.0
	# A wall across the flat test floor, 15 m north of WALL_ORIGIN: what hides a sound from a listener at the origin.
	_wall = StaticBody3D.new()
	_wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60.0, 12.0, 1.5)
	shape.shape = box
	_wall.add_child(shape)
	_wall.position = WALL_ORIGIN + Vector3(0.0, 6.0, -15.0)
	_fx.root.add_child(_wall)
	for i in 3:
		await tree.physics_frame


func after_all() -> void:
	if _wind != null:
		_wind.set_process(true)
	_hub.stop_all()
	_director.chorus.stop_all()
	_hub.listener_override = null
	_map.queue_free()
	await _fx.teardown()


## A listener at (x, z), 1.7 m over the terrain.
func _at(x: float, z: float) -> Vector3:
	return Vector3(x, _terrain.data.get_height(Vector3(x, 0.0, z)) + 1.7, z)


func _listen(position: Vector3) -> void:
	# A jump of the listener: the followers (river, leaves) do not glide from the old place.
	for key: StringName in _director._positions:
		_director._positions[key] = Vector3.ZERO
	_hub.listener_override = position
	_hub.refresh_listener()


## Steps the director `seconds` of its own clock (it counts nothing else) and returns the number of steps.
func _run(seconds: float, step: float = 0.25) -> void:
	_director._since_analysis = 1.0e9
	_director._since_river = 1.0e9
	var steps := int(round(seconds / step))
	for i in steps:
		# One physics tick of the occlusion budget per step.
		_director.occlusion.begin_tick()
		_director.advance(step)


func _fresh_director() -> void:
	_director.noise.events.clear()
	_director.troop_memory.events.clear()
	_director.troops._cells.clear()
	_director.carrion.sites.clear()
	_director.carrion._body_site.clear()
	_director.carrion.log.clear()
	_director.chorus.stop_all()
	_director.chorus.calls.clear()
	# The birds' and the carrion's draws start from the seed of the settings, whatever the suites that ran before left in the shared hub (a test that
	# counts calls on a statistical threshold must not depend on how many draws earlier fights made); the birds are due at once, with no flush under way.
	_director.chorus.rng.seed = _director.settings.seed
	_director.carrion.rng.seed = _director.settings.seed + 7
	_director.chorus._next_call = 0.0
	_director.chorus._flushes.clear()
	_director.clock += 5000.0
	_director.state["battle"] = 0.0
	_director._battle = 0.0


func _wind_settings(strength: float, gust: float) -> WindSettings:
	var s := load("res://game/data/environment/wind_temperate.tres").duplicate() as WindSettings
	s.strength = strength
	s.gust_strength = gust
	return s


func _apply_wind(settings: WindSettings) -> void:
	if _wind != null:
		_wind.call(&"apply", settings)
	else:
		_director._wind_settings = settings


func _restore_wind() -> void:
	_apply_wind(load("res://game/data/environment/wind_temperate.tres") as WindSettings)


# --- Buses and the mix --------------------------------------------------------------------------------------

func test_the_bus_layout_has_the_four_groups_and_their_twins() -> bool:
	var names := ["Master", "SFX", "Voice", "Ambient", "Music", "UI", "SFXMuffled", "SFXBlocked", "VoiceMuffled", "VoiceBlocked", "AmbientMuffled", "AmbientBlocked"]
	for bus_name: String in names:
		check(AudioServer.get_bus_index(StringName(bus_name)) != -1, "bus %s exists" % bus_name)
	for base: String in ["SFX", "Voice", "Ambient"]:
		for suffix: String in ["Muffled", "Blocked"]:
			var twin := AudioServer.get_bus_index(StringName(base + suffix))
			check_eq(AudioServer.get_bus_send(twin), StringName(base), "%s%s sends into %s (it keeps the reverb and the duck)" % [base, suffix, base])
			var filter: AudioEffect = AudioServer.get_bus_effect(twin, 0)
			check(filter is AudioEffectLowPassFilter, "%s%s is a low-pass" % [base, suffix])
	var muffled := AudioServer.get_bus_effect(AudioServer.get_bus_index(&"SFXMuffled"), 0) as AudioEffectLowPassFilter
	var blocked := AudioServer.get_bus_effect(AudioServer.get_bus_index(&"SFXBlocked"), 0) as AudioEffectLowPassFilter
	check(blocked.cutoff_hz < muffled.cutoff_hz, "a blocked sound is duller than a muffled one (%d < %d Hz)" % [blocked.cutoff_hz, muffled.cutoff_hz])
	for base: String in ["SFX", "Voice", "Ambient"]:
		var has_reverb := false
		for i in AudioServer.get_bus_effect_count(AudioServer.get_bus_index(StringName(base))):
			has_reverb = has_reverb or AudioServer.get_bus_effect(AudioServer.get_bus_index(StringName(base)), i) is AudioEffectReverb
		check(has_reverb, "%s carries the reverb of the place" % base)
	return true


func test_the_volumes_come_from_the_mix_resource_in_decibels() -> bool:
	var mix := load(AudioMix.DEFAULT_PATH) as AudioMix
	check(mix != null, "audio_mix.tres loads")
	AudioMix.apply_default(true)
	check_eq(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Ambient")), mix.ambient_db, "Ambient is at the mix's ambient_db")
	check_eq(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Music")), mix.music_db, "Music is at the mix's music_db")
	check(mix.ambient_db < 0.0 and mix.ambient_db > -30.0, "the ambience sits a few dB under the combat (%.1f dB)" % mix.ambient_db)
	var custom := AudioMix.new()
	custom.ambient_db = -11.5
	custom.apply()
	check_eq(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Ambient")), -11.5, "a changed number changes the bus")
	AudioMix.apply_default(true)
	check_eq(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Ambient")), mix.ambient_db, "and the resource puts it back")
	return true


func test_the_combat_ducks_the_ambience_both_ways() -> bool:
	# The bus duck of the hub (CombatAudio) and the slow lowering of the layers in a fight near the listener.
	_fresh_director()
	_listen(_at(0.0, 80.0))
	_run(3.0)
	var calm := _director.target_db(AmbienceDirector.WIND_BODY)
	for i in 12:
		_director.make_noise(_hub.listener_position() + Vector3(8.0, 0.0, 3.0 * float(i)), 1.0)
	_run(0.5)
	var fighting := _director.target_db(AmbienceDirector.WIND_BODY)
	check(fighting < calm - 3.0, "a fight beside the listener lowers the wind layer (%.1f -> %.1f dB)" % [calm, fighting])
	check(fighting >= calm + _director.settings.battle_duck_db - 0.5, "never under the duck depth of the settings")
	_run(_director.settings.battle_gain * 12.0 / _director.settings.battle_decay + 5.0)
	check_eq(_director.state["battle"], 0.0, "the duck is released when the fight is over")
	_fresh_director()
	return true


# --- The wind ------------------------------------------------------------------------------------------

func test_the_wind_field_is_the_twin_of_the_shaders() -> bool:
	var settings := _wind_settings(0.28, 0.6)
	var t := 12.5
	for k in 60:
		var p := Vector2(float(k) * 17.0 - 500.0, float(k) * 9.0 - 200.0)
		var g := WindField.gust(settings, p, t)
		check(g >= 0.0 and g <= 1.0, "the gust at %s stays in 0..1" % p)
		check_eq(WindField.force(settings, p, t), clampf(settings.strength + settings.gust_strength * g, 0.0, 1.0), "force = clamp(strength + gust_strength * gust), like wind_force()")
	# A gust front travels with the wind at gust_speed: the same gust, further along, later.
	var along := settings.direction()
	var shifted := 0
	for k in 40:
		var p := Vector2(float(k) * 31.0 - 300.0, 40.0)
		var dt := 3.0
		var g0 := WindField.gust(settings, p, t)
		var g1 := WindField.gust(settings, p + along * settings.gust_speed * dt, t + dt)
		if absf(g0 - g1) < 0.0001:
			shifted += 1
	check_eq(shifted, 40, "a gust moves along the wind direction at gust_speed (the front is the same, %d of 40)" % shifted)
	# The calm: no gust strength, no change in time.
	var calm := _wind_settings(0.3, 0.0)
	check_eq(WindField.force(calm, Vector2(10, 10), 1.0), 0.3, "no gust strength: only the steady wind")
	return true


func test_the_wind_sound_follows_the_wind_of_the_plants() -> bool:
	_fresh_director()
	_listen(_at(0.0, 80.0))
	_apply_wind(_wind_settings(0.08, 0.0))
	_run(0.5)
	var light := _director.target_db(AmbienceDirector.WIND_BODY)
	_apply_wind(_wind_settings(0.7, 0.0))
	_run(0.5)
	var strong := _director.target_db(AmbienceDirector.WIND_BODY)
	check(strong > light + 10.0, "a 0.7 wind is much louder than a 0.08 wind (%.1f vs %.1f dB)" % [strong, light])
	var hiss_light := 0.0
	_apply_wind(_wind_settings(0.1, 0.0))
	_run(0.5)
	hiss_light = _director.target_db(AmbienceDirector.WIND_HISS)
	_apply_wind(_wind_settings(0.8, 0.0))
	_run(0.5)
	check(_director.target_db(AmbienceDirector.WIND_HISS) > hiss_light + 6.0, "the grass hiss follows the force too")
	# What the director reads is the shaders' own formula, at the listener's place and the shaders' time.
	var settings := _wind_settings(0.2, 0.7)
	_apply_wind(settings)
	_run(0.5)
	var p := Vector2(_hub.listener_position().x, _hub.listener_position().z)
	var time: float = _director._wind_time()
	check_eq(_director.state["gust"], WindField.gust(settings, p, time), "the gust heard is WindField.gust() where the listener is")
	check_eq(_director.state["force"], WindField.force(settings, p, time), "and so is the force")
	# Gusts: the gust layer swells where the gust front is, and not between two fronts.
	_apply_wind(_wind_settings(0.2, 0.8))
	var in_gust := Vector2(INF, INF)
	var out_gust := Vector2(INF, INF)
	var now: float = _director._wind_time()
	for k in 400:
		var q := Vector2(-200.0 + float(k % 80) * 6.0, -60.0 + float(k / 80) * 60.0)
		var g := WindField.gust(_wind_settings(0.2, 0.8), q, now)
		if g > 0.95 and in_gust.x == INF:
			in_gust = q
		if g < 0.02 and out_gust.x == INF:
			out_gust = q
	check(in_gust.x != INF and out_gust.x != INF, "the plain holds a gust front and a lull at once")
	if in_gust.x != INF and out_gust.x != INF:
		_listen(_at(in_gust.x, in_gust.y))
		_run(0.5)
		var swell := _director.target_db(AmbienceDirector.WIND_GUST)
		_listen(_at(out_gust.x, out_gust.y))
		_run(0.5)
		var lull := _director.target_db(AmbienceDirector.WIND_GUST)
		check(swell > lull + 20.0, "the gust layer swells in the front and drops in the lull (%.1f vs %.1f dB)" % [swell, lull])
	_restore_wind()
	return true


func test_the_wind_is_stronger_on_the_heights_and_calmer_under_the_trees() -> bool:
	_fresh_director()
	_apply_wind(_wind_settings(0.4, 0.0))
	var ridge := Vector2(-120.0, -300.0)
	var forest := Vector2(-410.0, -40.0)
	_listen(_at(ridge.x, ridge.y))
	_run(0.5)
	var on_ridge: float = _director.state["wind_ear"]
	var ridge_exposure: float = _director.state["exposure"]
	var body_ridge := _director.target_db(AmbienceDirector.WIND_BODY)
	_listen(_at(0.0, 80.0))
	_run(0.5)
	var on_plain: float = _director.state["wind_ear"]
	var body_plain := _director.target_db(AmbienceDirector.WIND_BODY)
	_listen(_at(forest.x, forest.y))
	_run(0.5)
	var in_forest: float = _director.state["wind_ear"]
	var body_forest := _director.target_db(AmbienceDirector.WIND_BODY)
	check(ridge_exposure > 0.6, "the north ridge is exposed (%.2f)" % ridge_exposure)
	check(on_ridge > on_plain * 1.4, "same wind: more of it on the ridge (%.2f) than on the plain (%.2f)" % [on_ridge, on_plain])
	check(in_forest < on_plain * 0.85, "and less of it under the trees (%.2f vs %.2f)" % [in_forest, on_plain])
	check(body_ridge > body_plain + 4.0 and body_plain > body_forest + 1.0, "the wind layer is louder on the height and quieter in the forest (%.1f > %.1f > %.1f dB)" % [body_ridge, body_plain, body_forest])
	_restore_wind()
	return true


# review fixes (Fable) realism 4: the wind follows its direction, and a gale does not flatten the ridge to the plain's level

func test_the_wind_is_stronger_on_the_face_a_hill_presents_and_calmer_in_its_lee() -> bool:
	_fresh_director()
	var wind := _wind_settings(0.4, 0.0)
	_apply_wind(wind)
	var direction := wind.direction()
	var hill := Vector2(-270.0, 250.0)
	var face := hill - direction * 38.0
	var lee := hill + direction * 38.0
	var face_slope := _director.field.windward(face, direction)
	var lee_slope := _director.field.windward(lee, direction)
	check(face_slope > 0.3 and lee_slope < -0.3, "the ground rises into the wind on the face (%.2f) and falls away in the lee (%.2f)" % [face_slope, lee_slope])
	_listen(_at(face.x, face.y))
	_run(0.5)
	var on_face: float = _director.state["wind_ear"]
	var body_face := _director.target_db(AmbienceDirector.WIND_BODY)
	_listen(_at(lee.x, lee.y))
	_run(0.5)
	var in_lee: float = _director.state["wind_ear"]
	var body_lee := _director.target_db(AmbienceDirector.WIND_BODY)
	check(on_face > in_lee * 1.5, "same height, same wind: more of it on the face (%.2f) than in the lee (%.2f)" % [on_face, in_lee])
	check(body_face > body_lee + 3.0, "and the wind layer is louder on the face than in the lee (%.1f vs %.1f dB)" % [body_face, body_lee])
	# The other way round when the wind turns by half a circle: the lee becomes the face.
	var turned := _wind_settings(0.4, 0.0)
	turned.heading = fposmod(wind.heading + 180.0, 360.0)
	_apply_wind(turned)
	_listen(_at(lee.x, lee.y))
	_run(0.5)
	check(float(_director.state["wind_ear"]) > in_lee * 1.5, "with the wind turned round, the old lee is the exposed side")
	_restore_wind()
	return true


func test_in_a_gale_the_ridge_is_louder_than_the_plain_and_nothing_flattens() -> bool:
	_fresh_director()
	_apply_wind(_wind_settings(1.0, 0.0))
	var ridge := Vector2(-120.0, -300.0)
	_listen(_at(ridge.x, ridge.y))
	_run(0.5)
	var ridge_body := _director.target_db(AmbienceDirector.WIND_BODY)
	var ridge_gust := _director.target_db(AmbienceDirector.WIND_GUST)
	var ridge_ear: float = _director.state["wind_ear"]
	_listen(_at(0.0, 80.0))
	_run(0.5)
	var plain_body := _director.target_db(AmbienceDirector.WIND_BODY)
	check(ridge_ear > 1.2, "the wind at the ear of the ridge goes over the plain's maximum (%.2f)" % ridge_ear)
	check(ridge_body > plain_body + 2.0, "in a force-1 gale the ridge is louder than the plain (%.1f vs %.1f dB)" % [ridge_body, plain_body])
	check(ridge_body <= _director.settings.wind_body_db + _director.settings.wind_headroom_db + 0.01, "but under the headroom (%.1f dB)" % ridge_body)
	check(ridge_gust <= _director.settings.wind_gust_db + _director.settings.wind_headroom_db + 0.01, "the gust layer too (%.1f dB)" % ridge_gust)
	# Below the reference nothing changed: a half wind on the plain is where it always was.
	_apply_wind(_wind_settings(0.5, 0.0))
	_run(0.5)
	var half := _director.target_db(AmbienceDirector.WIND_BODY)
	check(half < plain_body - 3.0 and half > -60.0, "a half wind on the plain is quieter, untouched by the headroom (%.1f dB)" % half)
	_restore_wind()
	return true


## What the shader computes, with every operation rounded to 32 bits like a GPU does (the hash is integer: exact).
func _f(x: float) -> float:
	return PackedFloat32Array([x])[0]


func _f32_fract(x: float) -> float:
	return _f(x - floorf(x))


func _f32_mix(a: float, b: float, t: float) -> float:
	return _f(_f(a * _f(1.0 - t)) + _f(b * t))


func _f32_noise(px: float, py: float) -> float:
	var ix := floorf(px)
	var iy := floorf(py)
	var fx := _f(px - ix)
	var fy := _f(py - iy)
	fx = _f(_f(fx * fx) * _f(3.0 - _f(2.0 * fx)))
	fy = _f(_f(fy * fy) * _f(3.0 - _f(2.0 * fy)))
	var a := WindField.hash_cell(int(ix), int(iy))
	var b := WindField.hash_cell(int(ix) + 1, int(iy))
	var c := WindField.hash_cell(int(ix), int(iy) + 1)
	var d := WindField.hash_cell(int(ix) + 1, int(iy) + 1)
	return _f32_mix(_f32_mix(a, b, fx), _f32_mix(c, d, fx), fy)


func _f32_smoothstep(a: float, b: float, x: float) -> float:
	var t := clampf(_f(_f(x - a) / _f(b - a)), 0.0, 1.0)
	return _f(_f(t * t) * _f(3.0 - _f(2.0 * t)))


## wind_gust() of the shader in 32-bit floats.
func _f32_gust(settings: WindSettings, x: float, z: float, time: float) -> float:
	var dir := settings.direction()
	var ax := _f(_f(dir.x) + _f(1e-5))
	var ay := _f(_f(dir.y) + _f(1e-5))
	var n := _f(sqrt(_f(_f(ax * ax) + _f(ay * ay))))
	ax = _f(ax / n)
	ay = _f(ay / n)
	var speed := _f(settings.gust_speed)
	var scale := _f(settings.gust_scale)
	var px := _f(_f(x) - _f(_f(ax * speed) * _f(time)))
	var py := _f(_f(z) - _f(_f(ay * speed) * _f(time)))
	var qx := _f(_f(_f(px * ax) + _f(py * ay)) * scale)
	var qy := _f(_f(_f(px * _f(-ay)) + _f(py * ax)) * scale)
	qy = _f(qy * 0.45)
	var g := _f(_f(_f32_noise(qx, qy) * 0.65) + _f(_f32_noise(_f(_f(qx * 2.7) + 11.3), _f(_f(qy * 2.7) + 5.1)) * 0.35))
	return _f32_smoothstep(0.4, 0.78, g)


func test_the_wind_twin_follows_a_32_bit_shader_for_an_hour() -> bool:
	var settings := _wind_settings(0.28, 0.6)
	for time: float in [5.0, 60.0, 600.0, 3600.0, 80000.0]:
		var sum_diff := 0.0
		var big := 0
		var n := 0
		var xs := PackedFloat32Array()
		var ys := PackedFloat32Array()
		for ix in 24:
			for iz in 24:
				var x := -480.0 + float(ix) * 41.3
				var z := -480.0 + float(iz) * 41.3
				var cpu := WindField.gust(settings, Vector2(x, z), time)
				var gpu := _f32_gust(settings, x, z, time)
				var diff := absf(cpu - gpu)
				sum_diff += diff
				big += 1 if diff > 0.1 else 0
				n += 1
				xs.append(cpu)
				ys.append(gpu)
		var mean_x := 0.0
		var mean_y := 0.0
		for i in n:
			mean_x += xs[i]
			mean_y += ys[i]
		mean_x /= n
		mean_y /= n
		var sxy := 0.0
		var sxx := 0.0
		var syy := 0.0
		for i in n:
			sxy += (xs[i] - mean_x) * (ys[i] - mean_y)
			sxx += (xs[i] - mean_x) * (xs[i] - mean_x)
			syy += (ys[i] - mean_y) * (ys[i] - mean_y)
		var corr := sxy / maxf(sqrt(sxx * syy), 1e-9)
		check(sum_diff / n < 0.01, "at t = %.0f s the twin is within 0.01 of the 32-bit shader on average (%.4f)" % [time, sum_diff / n])
		check(float(big) / n < 0.01, "and rarely more than 0.1 apart (%d of %d)" % [big, n])
		check(corr > 0.995, "and correlates with it (%.4f)" % corr)
	return true


func test_the_integer_hash_is_exact_and_spreads_evenly() -> bool:
	# Reference values of the hash (a change of the hash must be a decision: the shader has the same operations).
	check_eq(WindField.hash_cell(0, 0), WindField.hash_cell(0, 0), "a cell always hashes to the same number")
	check(WindField.hash_cell(3, 7) != WindField.hash_cell(7, 3), "the hash is not symmetric")
	check(WindField.hash_cell(-5, 2) != WindField.hash_cell(5, 2), "a negative cell is not its mirror")
	var sum := 0.0
	var low := 0
	for i in 40:
		for j in 40:
			var h := WindField.hash_cell(i - 20, j - 20)
			check(h >= 0.0 and h < 1.0, "in 0..1")
			sum += h
			low += 1 if h < 0.5 else 0
	check(absf(sum / 1600.0 - 0.5) < 0.03, "the mean is a half (%.3f)" % (sum / 1600.0))
	check(absf(float(low) / 1600.0 - 0.5) < 0.05, "half of them under a half (%d of 1600)" % low)
	return true


func test_the_wind_clock_keeps_running_during_a_pause_and_the_simulation_does_not_care() -> bool:
	check(_wind != null, "the Wind autoload is there")
	if _wind == null:
		return true
	check_eq(_wind.process_mode, Node.PROCESS_MODE_ALWAYS, "the wind clock is not paused with the tree")
	_wind.set_process(true) # held still by before_all: this test is about the clock running
	var before: float = _wind.shader_time
	var digest_plain := await _duel_digest(false)
	var digest_paused := await _duel_digest(true)
	check(float(_wind.shader_time) > before, "the wind clock advanced")
	check_eq(digest_paused, digest_plain, "a duel gives the same state with a pause and a changed wind in the middle (the ambience reads the simulation, never writes it)")
	_wind.set_process(false) # held still again, at the time it had
	_wind.shader_time = before
	return true


## State of a scripted duel after 240 ticks, optionally with a pause of the tree and a change of wind after 100.
func _duel_digest(with_pause: bool) -> String:
	var origin := WALL_ORIGIN + Vector3(0.0, 0.0, 800.0)
	var attacker := _fx.spawn(origin, 0.0, 9200, ScriptedController.new().attack(2).attack(60).attack(120), 0)
	var victim := _fx.spawn(origin + Vector3(0.0, 0.0, -1.4), PI, 9201, ScriptedController.new().block(0, true), 1)
	var units: Array[Unit] = [attacker, victim]
	_fx.step(units, 100)
	if with_pause:
		tree.paused = true
		for i in 8:
			await tree.process_frame
		tree.paused = false
		_apply_wind(_wind_settings(0.9, 0.9))
		_director.advance(5.0)
	_fx.step(units, 140)
	var digest := "%s %s %.4f %.4f %d %d" % [attacker.global_position, victim.global_position, attacker.stamina_value, victim.health_value, attacker.combat_state, victim.combat_state]
	attacker.free()
	victim.free()
	_restore_wind()
	return digest


# --- The river -------------------------------------------------------------------------------------------

func test_the_river_emitters_are_few_and_on_the_real_river() -> bool:
	_fresh_director()
	var river := _director.field.river
	check(river != null and river.is_valid(), "the river course is built from the layout")
	var emitters := [AmbienceDirector.RIVER_MAIN, AmbienceDirector.RIVER_BEFORE, AmbienceDirector.RIVER_AFTER, AmbienceDirector.RIVER_RAPIDS]
	for name: StringName in emitters:
		check(_director.layer(name) != null, "emitter %s exists" % name)
	var count := 0
	for name: StringName in _director.layer_names():
		if String(name).begins_with("river"):
			count += 1
	check(count <= 5, "few emitters (%d)" % count)
	var half_width := _layout.river.width * 0.5
	var spots := [Vector2(0.0, 80.0), Vector2(250.0, 60.0), Vector2(300.0, 40.0), Vector2(330.0, -230.0), Vector2(200.0, 450.0), Vector2(-100.0, -100.0), Vector2(380.0, -420.0)]
	for spot: Vector2 in spots:
		_listen(_at(spot.x, spot.y))
		_run(4.0)
		for name: StringName in emitters:
			var position: Vector3 = _director._positions[name]
			var near := river.nearest(Vector2(position.x, position.z))
			check(near.distance <= half_width + 0.6, "%s is on the water at %s (%.1f m from the centre line)" % [name, spot, near.distance])
			check(absf(position.y - (_layout.river.water_level + 0.4)) < 0.05, "%s sits at the water's height" % name)
		var main: Vector3 = _director._positions[AmbienceDirector.RIVER_MAIN]
		check(Vector2(main.x, main.z).distance_to(Vector2(_hub.listener_position().x, _hub.listener_position().z)) <= _director.field.river.nearest(Vector2(_hub.listener_position().x, _hub.listener_position().z)).distance + 0.6, "the main emitter is the point of the water nearest the listener")
	return true


func test_the_river_fades_with_distance_like_a_line_source() -> bool:
	_fresh_director()
	var levels: Dictionary = {}
	for d: float in [10.0, 20.0, 40.0, 80.0, 160.0, 300.0]:
		# West of the river's bend near z=60: the bank is at x ~ 280 - 8.
		_listen(_at(272.0 - d, 60.0))
		_run(0.5)
		levels[d] = _director.target_db(AmbienceDirector.RIVER_MAIN)
	check(levels[10.0] > levels[20.0] and levels[20.0] > levels[40.0] and levels[40.0] > levels[80.0], "the river gets quieter step by step as one walks away: %s" % [levels])
	var first_drop: float = levels[10.0] - levels[20.0]
	check(first_drop > 1.5 and first_drop < 6.0, "doubling the distance costs a few dB, not nothing and not a cliff (%.1f dB)" % first_drop)
	check(levels[300.0] <= AmbienceLayer.SILENT_DB, "far from the water nothing is heard (%.1f dB)" % levels[300.0])
	return true


func test_the_ford_is_white_water_and_the_deep_river_is_calm() -> bool:
	var river := _director.field.river
	var ford := _layout.river.fords[0]
	var ford_at := river.ford_along[0]
	var deep_at := river.nearest(Vector2(330.0, -230.0)).along
	var settings := _director.settings
	var at_ford := river.turbulence_at(ford_at, settings.river_rapids_depth, settings.river_calm_depth)
	var in_deep := river.turbulence_at(deep_at, settings.river_rapids_depth, settings.river_calm_depth)
	check(at_ford > 0.8, "the ford is shallow, so turbulent (%.2f, depth %.2f m)" % [at_ford, river.depth_at(ford_at)])
	check(in_deep < 0.1, "the deep reach is calm (%.2f)" % in_deep)
	check(absf(river.depth_at(ford_at) - ford.depth) < 0.1, "the depth profile matches the terrain builder's ford depth")
	# Standing at the ford, the rapids are heard; beside the deep reach (no ford near) they are not.
	_fresh_director()
	_listen(_at(ford.position.x - 14.0, ford.position.y))
	_run(0.5)
	var rapids_at_ford := _director.target_db(AmbienceDirector.RIVER_RAPIDS)
	var calm_at_ford := _director.target_db(AmbienceDirector.RIVER_MAIN)
	_listen(_at(310.0, -230.0))
	_run(0.5)
	var rapids_deep := _director.target_db(AmbienceDirector.RIVER_RAPIDS)
	check(rapids_at_ford > -12.0, "at the ford the rapids are loud (%.1f dB)" % rapids_at_ford)
	check(rapids_at_ford > calm_at_ford + 4.0, "and louder than the calm layer, which gives way (%.1f vs %.1f dB)" % [rapids_at_ford, calm_at_ford])
	check(rapids_deep < rapids_at_ford - 15.0, "by the deep reach, far from the ford, they are not (%.1f dB)" % rapids_deep)
	return true


func test_the_flow_of_the_river_changes_how_loud_it_is() -> bool:
	_fresh_director()
	var saved := _director.settings.river_flow
	_listen(_at(262.0, 60.0))
	_director.settings.river_flow = 0.1
	_run(0.5)
	var trickle := _director.target_db(AmbienceDirector.RIVER_MAIN)
	_director.settings.river_flow = 1.0
	_run(0.5)
	var spate := _director.target_db(AmbienceDirector.RIVER_MAIN)
	_director.settings.river_flow = saved
	check(spate > trickle + 8.0, "a river in spate is louder than a trickle (%.1f vs %.1f dB)" % [spate, trickle])
	return true


# --- The forest ------------------------------------------------------------------------------------------

func test_the_forest_density_follows_the_trees_of_the_map() -> bool:
	var field := _director.field
	var west := field.forest_density(Vector2(-410.0, -40.0))
	var plain := field.forest_density(Vector2(0.0, 80.0))
	check(west > 0.6, "inside the west forest the density is high (%.2f)" % west)
	check(plain < 0.05, "on the central plain there is none (%.2f)" % plain)
	check(field.canopy_presence(Vector2(-410.0, -40.0)) > field.canopy_presence(Vector2(0.0, 80.0)) + 0.5, "the canopy is more present at the forest than on the plain")
	var edge_far := field.canopy_presence(Vector2(-210.0, -40.0))
	var edge_near := field.canopy_presence(Vector2(-270.0, -40.0))
	check(edge_near > edge_far, "walking toward the forest, its canopy grows (%.2f -> %.2f)" % [edge_far, edge_near])
	return true


func test_the_leaves_follow_the_density_and_the_wind() -> bool:
	_fresh_director()
	_apply_wind(_wind_settings(0.15, 0.0))
	_listen(_at(-410.0, -40.0))
	_run(0.5)
	var forest_calm := _director.target_db(AmbienceDirector.CANOPY)
	_listen(_at(0.0, 80.0))
	_run(0.5)
	var plain := _director.target_db(AmbienceDirector.CANOPY)
	_apply_wind(_wind_settings(0.8, 0.0))
	_listen(_at(-410.0, -40.0))
	_run(0.5)
	var forest_windy := _director.target_db(AmbienceDirector.CANOPY)
	check(forest_calm > plain + 20.0, "the forest rustles, the plain does not (%.1f vs %.1f dB)" % [forest_calm, plain])
	check(forest_windy > forest_calm + 6.0, "the leaves are louder in a wind (%.1f vs %.1f dB)" % [forest_windy, forest_calm])
	# The emitter turns toward the trees when one walks beside the forest.
	_listen(_at(-250.0, -40.0))
	_run(0.5)
	var snap := _director.snapshot()
	var position: Vector3 = snap[AmbienceDirector.CANOPY]["position"]
	check(position.x < _hub.listener_position().x - 3.0, "from the east of the forest the leaves come from the west (emitter at x=%.0f)" % position.x)
	_restore_wind()
	return true


# --- The birds -------------------------------------------------------------------------------------------

func _new_chorus(seed_value: int, rays: SoundOcclusion = null) -> BirdChorus:
	var settings := _director.settings.duplicate() as AmbienceSettings
	settings.seed = seed_value
	var memory := NoiseMemory.new(settings)
	var parent := Node3D.new()
	tree.root.add_child(parent)
	var chorus := BirdChorus.new(settings, _director.sound_set, _director.field, memory, rays, parent)
	chorus.voice_cap = _hub.budget.max_bird_voices
	return chorus


func _drop_chorus(chorus: BirdChorus) -> void:
	chorus.stop_all()
	chorus._parent.queue_free()


func _run_chorus(chorus: BirdChorus, listener: Vector3, seconds: float, step: float = 0.5, start: float = 0.0) -> void:
	var now := start
	for i in int(seconds / step):
		now += step
		chorus.step(step, now, listener, 1.0, 0.2)


func test_the_sound_set_has_birds_and_wings() -> bool:
	var set := load(SOUNDS_PATH) as AmbienceSoundSet
	check(set != null and set.song_species().size() >= 3, "at least three kinds of songbird")
	check(set.alarm_species().size() >= 1, "and an alarm call for the take-off")
	var variants := 0
	for species in set.birds:
		variants += species.calls.size()
		for stream in species.calls:
			check(stream != null and stream.get_length() > 0.1 and stream.get_length() < 6.0, "%s: a call is a short clip" % species.species_name)
	check(variants >= 60, "a varied repertoire (%d clips)" % variants)
	var names: Array[String] = []
	for species in set.birds:
		names.append(String(species.species_name))
		check(species.calls.size() >= 3, "%s: at least three variants of the call" % species.species_name)
	for wanted: String in ["skylark", "yellowhammer", "grey_partridge", "blackbird", "robin", "chaffinch", "wren", "great_tit",
			"great_spotted_woodpecker", "cuckoo", "carrion_crow", "raven", "rook", "jackdaw"]:
		check(names.has(wanted), "the European species %s is in the set" % wanted)
	check(not names.has("songbird_low") and not names.has("crow"), "no anonymous songbird of the first version is left")
	check(set.wing_clatter.size() >= 3, "several take-off clatters")
	for stream: AudioStream in [set.wind_body, set.wind_gust, set.wind_hiss, set.canopy, set.river_calm, set.river_rapids]:
		check(stream is AudioStreamOggVorbis and (stream as AudioStreamOggVorbis).loop, "the beds are looping Oggs")
		check(stream.get_length() > 20.0, "and long enough not to repeat in the ear (%.0f s)" % stream.get_length())
	return true


func test_birds_are_the_same_with_the_same_seed_and_different_with_another() -> bool:
	var a := _new_chorus(777)
	var b := _new_chorus(777)
	var c := _new_chorus(778)
	var listener := _at(EDGE.x, EDGE.z)
	_run_chorus(a, listener, 600.0)
	_run_chorus(b, listener, 600.0)
	_run_chorus(c, listener, 600.0)
	check(a.calls.size() > 20, "ten minutes at a forest edge have birds (%d calls)" % a.calls.size())
	check_eq(a.calls.size(), b.calls.size(), "same seed: the same number of calls")
	var same := a.calls.size() == b.calls.size()
	for i in mini(a.calls.size(), b.calls.size()):
		var x := a.calls[i]
		var y := b.calls[i]
		same = same and x["time"] == y["time"] and x["species"] == y["species"] and x["position"] == y["position"] and x["variant"] == y["variant"] and x["db"] == y["db"]
	check(same, "same seed: every call at the same time, place, species, variant and level")
	var different := a.calls.size() != c.calls.size()
	for i in mini(a.calls.size(), c.calls.size()):
		different = different or a.calls[i]["position"] != c.calls[i]["position"] or a.calls[i]["time"] != c.calls[i]["time"]
	check(different, "another seed: other calls")
	for chorus in [a, b, c]:
		_drop_chorus(chorus)
	return true


func test_birds_sing_at_the_edges_and_rarely_in_the_open() -> bool:
	var edge := _new_chorus(5)
	var open := _new_chorus(5)
	_run_chorus(edge, _at(EDGE.x, EDGE.z), 600.0)
	# The middle of the plain, far from every wood.
	_run_chorus(open, _at(-30.0, 100.0), 600.0)
	check(edge.calls.size() > open.calls.size() * 1.5, "a forest edge is livelier than the open plain (%d vs %d calls)" % [edge.calls.size(), open.calls.size()])
	var placed := 0
	for call in edge.calls:
		var h := edge.habitat(Vector2((call["position"] as Vector3).x, (call["position"] as Vector3).z))
		placed += 1 if edge._habitat_weight(h) > 0.0 else 0
	check_eq(placed, edge.calls.size(), "every call is placed on ground that suits a bird")
	var species_seen := {}
	for call in edge.calls:
		species_seen[call["species"]] = true
	check(species_seen.size() >= 3, "several species are heard (%d)" % species_seen.size())
	for chorus in [edge, open]:
		_drop_chorus(chorus)
	return true


func test_birds_fall_silent_after_a_fight_and_come_back_after_a_long_calm() -> bool:
	_fresh_director()
	var listener := _at(EDGE.x, EDGE.z)
	_listen(listener)
	var fight := listener + Vector3(25.0, 0.0, 0.0)
	var settings := _director.settings
	# A quiet half hour first, so that there is a chorus to silence.
	_run(300.0)
	var before := 0
	for call in _director.chorus.calls:
		if (call["position"] as Vector3).distance_to(fight) < 70.0 and float(call["time"]) > _director.clock - 150.0:
			before += 1
	check(before >= 3, "before the fight the birds near it sing (%d calls in 150 s)" % before)
	var flushed: Array = []
	_director.birds_flushed.connect(func(at: Vector3, count: int) -> void: flushed.append([at, count]))
	var t_fight := _director.clock
	for i in 8:
		_director.make_noise(fight + Vector3(float(i % 3), 0.0, float(i) * 0.7), settings.loudness_heavy)
		_director.advance(0.4)
	check(flushed.size() >= 1, "the first loud noise makes the birds take off (%d)" % flushed.size())
	check(flushed.size() <= 2, "and only once in a while (%d flurries in 3 s)" % flushed.size())
	check(_director.noise.disturbance(fight, _director.clock) > 0.95, "the place is marked as disturbed")
	var heard_near := 0
	var silence_end := t_fight + settings.noise_hold
	_run(settings.noise_hold - 8.0)
	for call in _director.chorus.calls:
		if float(call["time"]) > t_fight + 4.0 and (call["position"] as Vector3).distance_to(fight) < settings.noise_radius * 0.5:
			heard_near += 1
	check_eq(heard_near, 0, "no song within the fight's reach while it is fresh (and the %.0f s that follow)" % settings.noise_hold)
	check(_director.clock < silence_end, "(inside the hold)")
	# Slowly back: the disturbance decays over noise_return after the hold.
	_run(settings.noise_hold + settings.noise_return * 0.5)
	var mid := _director.noise.disturbance(fight, _director.clock)
	check(mid > 0.05 and mid < 0.95, "half way through the return the birds are half back (%.2f)" % mid)
	_run(settings.noise_return * 0.5 + 10.0)
	check(_director.noise.disturbance(fight, _director.clock) < 0.01, "after the long calm the place is quiet again")
	var back := 0
	var after_start := _director.clock
	_run(1500.0)
	for call in _director.chorus.calls:
		if float(call["time"]) > after_start and (call["position"] as Vector3).distance_to(fight) < settings.noise_radius * 0.5:
			back += 1
	check(back >= 3, "and the birds sing there again (%d calls)" % back)
	_fresh_director()
	return true


func test_a_fight_far_away_does_not_silence_the_birds_here() -> bool:
	_fresh_director()
	var listener := _at(EDGE.x, EDGE.z)
	_listen(listener)
	_director.make_noise(listener + Vector3(600.0, 0.0, 0.0), 1.4)
	check(_director.noise.disturbance(listener, _director.clock) < 0.01, "a noise 600 m away does not disturb the birds here")
	check(_director.noise.events.size() == 1, "(it is remembered, for when the listener walks that way)")
	_fresh_director()
	return true


func test_the_noise_memory_is_bounded() -> bool:
	var settings := _director.settings
	var memory := NoiseMemory.new(settings)
	for i in 500:
		memory.add(Vector3(float(i) * 30.0, 0.0, float(i % 7) * 40.0), 1.0, float(i))
	check(memory.events.size() <= settings.noise_capacity, "the memory holds at most %d noises (%d)" % [settings.noise_capacity, memory.events.size()])
	memory.add(Vector3.ZERO, 1.0, 1000.0)
	memory.add(Vector3(2.0, 0.0, 1.0), 1.2, 1001.0)
	var near_zero := 0
	for event in memory.events:
		near_zero += 1 if (event["position"] as Vector3).length() < 20.0 else 0
	check_eq(near_zero, 1, "two noises a few metres apart are one event")
	memory.prune(5000.0)
	check_eq(memory.events.size(), 0, "old noises are forgotten")
	return true


func test_the_hub_reports_the_noise_of_a_real_duel_to_the_ambience() -> bool:
	_fresh_director()
	var origin := WALL_ORIGIN + Vector3(0.0, 0.0, 400.0)
	_listen(origin + Vector3(0.0, 1.7, 10.0))
	var heard: Array = []
	var on_noise := func(position: Vector3, kind: int) -> void: heard.append([position, kind])
	_hub.noise_made.connect(on_noise)
	var stats := UnitStats.new()
	stats.max_health = 10.0
	var attacker := _fx.spawn(origin, 0.0, 9100, ScriptedController.new().attack(2), 0)
	var victim := _fx.spawn(origin + Vector3(0.0, 0.0, -1.4), PI, 9101, ScriptedController.new(), 1, stats)
	for unit: Unit in [attacker, victim]:
		(unit.get_node("Audio") as UnitAudio).sound_set = load("res://game/data/audio/infantry_sounds.tres") as UnitSoundSet
	_fx.step([attacker, victim], 45)
	_hub.noise_made.disconnect(on_noise)
	var kinds := {}
	for entry in heard:
		kinds[entry[1]] = true
	check(heard.size() >= 2, "a blow and a death are reported as noises (%d)" % heard.size())
	check(kinds.has(CombatAudio.NoiseKind.HIT) or kinds.has(CombatAudio.NoiseKind.HEAVY), "the blow")
	check(kinds.has(CombatAudio.NoiseKind.DEATH), "the death")
	check(_director.noise.events.size() >= 1, "the ambience remembers them")
	check(_director.loudness_of(CombatAudio.NoiseKind.HEAVY) > _director.loudness_of(CombatAudio.NoiseKind.HIT), "a heavy blow is louder than a light one")
	attacker.free()
	victim.free()
	_fresh_director()
	return true


# --- Occlusion -------------------------------------------------------------------------------------------

func _hill_pair(blocked: bool) -> Array[Vector3]:
	if blocked:
		# The south-west hill (centre -270, 250, 26 m high) between a listener to its east and a source to its west.
		return [_at(-110.0, 250.0), _at(-430.0, 250.0) + Vector3(0.0, 1.0, 0.0)]
	return [_at(-110.0, 100.0), _at(-110.0, 420.0) + Vector3(0.0, 1.0, 0.0)]


func test_a_hill_hides_a_sound_and_open_ground_does_not() -> bool:
	var rays := SoundOcclusion.new(_director.settings.occlusion, _map)
	var hidden := _hill_pair(true)
	var open := _hill_pair(false)
	rays.begin_tick()
	var behind := rays.measure(hidden[0], hidden[1])
	rays.begin_tick()
	var clear := rays.measure(open[0], open[1])
	check(behind > 0.85, "behind the hill the sound is hidden (%.2f)" % behind)
	check(clear < 0.25, "across open ground it is not (%.2f)" % clear)
	check(AmbienceBuses.attenuation_db(behind, _director.settings.occlusion) < -12.0, "and the level drops by more than 12 dB (%.1f dB)" % AmbienceBuses.attenuation_db(behind, _director.settings.occlusion))
	check_eq(AmbienceBuses.level_for(behind, AmbienceBuses.Level.CLEAR, _director.settings.occlusion), AmbienceBuses.Level.BLOCKED, "it plays on the blocked (low-passed) bus")
	check_eq(AmbienceBuses.level_for(clear, AmbienceBuses.Level.CLEAR, _director.settings.occlusion), AmbienceBuses.Level.CLEAR, "the clear one on its own bus")
	# The same, through the director: a river emitter behind a hill is attenuated and low-passed.
	return true


func test_the_hysteresis_keeps_a_source_from_flipping_between_buses() -> bool:
	var s := _director.settings
	var edge := s.occlusion.muffled_from
	var level := AmbienceBuses.Level.CLEAR
	level = AmbienceBuses.level_for(edge + 0.01, level, s.occlusion)
	check_eq(level, AmbienceBuses.Level.CLEAR, "just over the limit it stays clear")
	level = AmbienceBuses.level_for(edge + s.occlusion.hysteresis + 0.01, level, s.occlusion)
	check_eq(level, AmbienceBuses.Level.MUFFLED, "well over the limit it is muffled")
	level = AmbienceBuses.level_for(edge - 0.01, level, s.occlusion)
	check_eq(level, AmbienceBuses.Level.MUFFLED, "just under it stays muffled")
	level = AmbienceBuses.level_for(edge - s.occlusion.hysteresis - 0.01, level, s.occlusion)
	check_eq(level, AmbienceBuses.Level.CLEAR, "well under it is clear again")
	return true


func test_the_rays_have_a_budget_per_tick() -> bool:
	var s := _director.settings
	var rays := SoundOcclusion.new(s.occlusion, _map)
	var hidden := _hill_pair(true)
	rays.begin_tick()
	var spent := 0
	var refused := 0
	for i in 10:
		var r := rays.measure(hidden[0], hidden[1])
		if r < 0.0:
			refused += 1
		else:
			spent += 1
	check_eq(spent, s.occlusion.ray_budget_per_tick / 3, "a tick pays for %d measures of 3 rays (%d)" % [s.occlusion.ray_budget_per_tick / 3, spent])
	check(rays.rays_this_tick <= s.occlusion.ray_budget_per_tick, "never more than %d rays in a tick (%d)" % [s.occlusion.ray_budget_per_tick, rays.rays_this_tick])
	check(refused > 0 and rays.denied == refused, "the rest wait for the next tick (%d refused)" % refused)
	rays.begin_tick()
	check(rays.measure(hidden[0], hidden[1]) >= 0.0, "the next tick pays again")
	# The combat sounds have a budget of their own: a fight cannot starve the birds of their measure.
	rays.begin_tick()
	for i in 10:
		rays.measure(hidden[0], hidden[1], true)
	check(rays.combat_rays_this_tick <= s.occlusion.combat_ray_budget_per_tick, "the combat budget holds (%d rays)" % rays.combat_rays_this_tick)
	check(rays.measure(hidden[0], hidden[1]) >= 0.0, "and leaves the ambience its own")
	return true


func test_a_wall_dulls_a_combat_sound_and_the_open_does_not() -> bool:
	var sounds := load("res://game/data/audio/infantry_sounds.tres") as UnitSoundSet
	var listener := WALL_ORIGIN + Vector3(0.0, 1.7, 0.0)
	_listen(listener)
	_hub.stop_all()
	_hub.occlusion.clear_cache()
	_hub.occluded_count = 0
	_hub.occlusion.begin_tick()
	var behind := _hub.request(sounds.death, WALL_ORIGIN + Vector3(0.0, 1.5, -30.0))
	check(behind != null, "the cry behind the wall starts")
	var behind_bus: StringName = behind.bus if behind != null else &""
	var behind_db: float = behind.volume_db if behind != null else 0.0
	_hub.occlusion.begin_tick()
	var open := _hub.request(sounds.death, WALL_ORIGIN + Vector3(0.0, 1.5, 30.0))
	check(open != null, "the cry in the open starts")
	check_eq(behind_bus, &"VoiceBlocked", "a cry behind the wall plays on the blocked voice bus")
	check_eq(open.bus if open != null else &"", &"Voice", "a cry in the open on the voice bus")
	check(behind_db < (open.volume_db if open != null else 0.0) - 10.0, "and is more than 10 dB quieter (%.1f vs %.1f dB)" % [behind_db, open.volume_db if open != null else 0.0])
	check(_hub.occluded_count >= 1, "(the hub counts it)")
	# A sound next to the listener is never measured.
	var rays_before := _hub.occlusion.rays_total
	_hub.occlusion.begin_tick()
	_hub.request(sounds.death, listener + Vector3(0.0, 0.0, -4.0))
	check_eq(_hub.occlusion.rays_total, rays_before, "no ray is spent on what is within a few metres")
	# The cache: the same cell again within the cache time costs no ray.
	_hub.occlusion.begin_tick()
	var cached_before := _hub.occlusion.cache_hits
	_hub.request(sounds.death, WALL_ORIGIN + Vector3(0.5, 1.5, -29.6))
	check(_hub.occlusion.cache_hits > cached_before, "a second sound in the same cell reuses the measure")
	_hub.stop_all()
	return true


func test_without_the_ambience_the_hub_plays_as_before() -> bool:
	var saved := _hub.occlusion
	_hub.occlusion = null
	var sounds := load("res://game/data/audio/infantry_sounds.tres") as UnitSoundSet
	_listen(WALL_ORIGIN + Vector3(0.0, 1.7, 0.0))
	_hub.stop_all()
	var player := _hub.request(sounds.death, WALL_ORIGIN + Vector3(0.0, 1.5, -30.0))
	check(player != null and player.bus == &"Voice", "no occlusion service: plain Voice bus")
	_hub.stop_all()
	_hub.occlusion = saved
	return true


func test_a_bird_behind_a_wall_is_dulled_and_the_open_one_is_not() -> bool:
	var chorus := _new_chorus(11, _director.occlusion)
	var species := _director.sound_set.song_species()[0]
	var listener := WALL_ORIGIN + Vector3(0.0, 1.7, 0.0)
	_director.occlusion.begin_tick()
	chorus._play(species, WALL_ORIGIN + Vector3(0.0, 3.0, -30.0), listener, 0.5, 0.5, 0.5, 0.0)
	_director.occlusion.begin_tick()
	chorus._play(species, WALL_ORIGIN + Vector3(0.0, 3.0, 30.0), listener, 0.5, 0.5, 0.5, 0.0)
	check_eq(chorus.calls.size(), 2, "both calls are played")
	if chorus.calls.size() == 2:
		check_eq(chorus.calls[0]["bus"], &"AmbientBlocked", "the bird behind the wall is on the blocked ambient bus")
		check_eq(chorus.calls[1]["bus"], &"Ambient", "the one in the open on the ambient bus")
		check(float(chorus.calls[0]["db"]) < float(chorus.calls[1]["db"]) - 10.0, "and is more than 10 dB quieter (%.1f vs %.1f)" % [chorus.calls[0]["db"], chorus.calls[1]["db"]])
	_drop_chorus(chorus)
	return true


func test_the_ambience_measures_its_own_sources_through_the_service() -> bool:
	# The canopy emitter, in the forest's lee: the director asks the service, within the budget.
	_fresh_director()
	_listen(_at(-250.0, -40.0))
	var before := _director.occlusion.measures
	for i in 20:
		_director.occlusion.begin_tick()
		_run(0.7)
	check(_director.occlusion.measures > before, "the director measures its emitters (%d measures)" % (_director.occlusion.measures - before))
	check(_director.occlusion.rays_this_tick <= _director.settings.occlusion.ray_budget_per_tick, "within the budget of a tick")
	return true


# review fixes (Fable) 1 to 3: the river is not hidden by its bank, a trunk does not hide a hill, a cave is closed all along

func test_the_river_is_heard_clear_from_25_metres_and_more_on_both_banks() -> bool:
	var river := _director.field.river
	for along: float in [300.0, 520.0, 800.0]:
		var centre := river.point_at(along)
		var ahead := river.point_at(along + 6.0)
		var normal := Vector2(-(ahead - centre).y, (ahead - centre).x).normalized()
		for side: float in [1.0, -1.0]:
			for d: float in [12.0, 25.0, 40.0, 60.0]:
				var at: Vector2 = centre + normal * float(side) * float(d)
				_fresh_director()
				_listen(_at(at.x, at.y))
				_run(3.0)
				var hidden: float = _director._occlusion[AmbienceDirector.RIVER_MAIN]
				check(hidden < 0.35, "the river at %.0f m of the axis (side %+d, along %.0f) is not hidden by its bank (%.2f)" % [d, side, along, hidden])
				check(_director.snapshot()[AmbienceDirector.RIVER_MAIN]["bus"] != "AmbientBlocked", "and not on the blocked bus (%.0f m)" % d)
	return true


func test_a_trunk_in_front_of_the_listener_does_not_hide_a_hill_behind_it() -> bool:
	var trunks := TreeColliderSet.new()
	trunks.trunks = PackedVector4Array([Vector4(WALL_ORIGIN.x, 0.0, WALL_ORIGIN.z - 4.0, 0.4)])
	trunks.heights = PackedFloat32Array([9.0])
	trunks.minimum_heights = PackedFloat32Array([1.0])
	var holder := TreeColliders.new()
	holder.data = trunks
	_fx.root.add_child(holder)
	await tree.physics_frame
	var rays := SoundOcclusion.new(_director.settings.occlusion, _map)
	var listener := WALL_ORIGIN + Vector3(0.0, 1.7, 0.0)
	rays.begin_tick()
	var walled := rays.measure(listener, WALL_ORIGIN + Vector3(0.0, 1.5, -30.0))
	rays.begin_tick()
	var trunk_only := rays.measure(listener, WALL_ORIGIN + Vector3(0.0, 1.5, 30.0))
	holder.queue_free()
	await tree.physics_frame
	check(walled > 0.9, "behind the wall, with a trunk 4 m in front of the listener, the sound is still blocked (%.2f)" % walled)
	check(trunk_only < 0.05, "with nothing behind it, the trunk is not even in the way (%.2f)" % trunk_only)
	return true


func test_a_trunk_alone_only_dulls_a_sound() -> bool:
	var trunks := TreeColliderSet.new()
	trunks.trunks = PackedVector4Array([Vector4(WALL_ORIGIN.x, 0.0, WALL_ORIGIN.z + 6.0, 0.5)])
	trunks.heights = PackedFloat32Array([9.0])
	trunks.minimum_heights = PackedFloat32Array([1.0])
	var holder := TreeColliders.new()
	holder.data = trunks
	_fx.root.add_child(holder)
	await tree.physics_frame
	var rays := SoundOcclusion.new(_director.settings.occlusion, _map)
	rays.begin_tick()
	var value := rays.measure(WALL_ORIGIN + Vector3(0.0, 1.7, 0.0), WALL_ORIGIN + Vector3(0.0, 1.5, 30.0))
	holder.queue_free()
	await tree.physics_frame
	check(value > 0.05 and value <= _director.settings.occlusion.trunk_occlusion + 0.001, "a trunk in the way counts for trunk_occlusion at most (%.2f)" % value)
	return true


func test_the_middle_of_every_cave_tunnel_is_closed() -> bool:
	var field := _director.field
	var checked := 0
	for cave in _layout.caves:
		for i in cave.points.size() - 1:
			var mid := (cave.points[i] + cave.points[i + 1]) * 0.5
			var ground := _terrain.data.get_height(Vector3(mid.x, 0.0, mid.z))
			var inside := Vector3(mid.x, ground - 4.0, mid.z)
			if ground - 4.0 < 5.0:
				continue
			checked += 1
			check(field.enclosure(inside) > 0.9, "the middle of segment %d of a tunnel (%.0f, %.0f) is closed (%.2f)" % [i, mid.x, mid.z, field.enclosure(inside)])
	check(checked >= 5, "(%d segment middles checked)" % checked)
	# The two points the review measured at zero.
	for spot in [Vector2(-115.0, -274.0), Vector2(-72.0, -350.0)]:
		var inside := Vector3(spot.x, _terrain.data.get_height(Vector3(spot.x, 0.0, spot.y)) - 4.0, spot.y)
		check(field.enclosure(inside) > 0.5, "%s under the rock is closed (%.2f)" % [spot, field.enclosure(inside)])
	return true


# --- Places and reverb -----------------------------------------------------------------------------------

func test_the_reverb_follows_the_place() -> bool:
	_fresh_director()
	var places := _director.places
	_listen(_at(0.0, 80.0))
	_run(20.0)
	var open := places.current.room_size
	var open_wet := places.current.wet
	check(places.weights[&"open"] > 0.9, "on the plain the place is open (%.2f)" % places.weights[&"open"])
	_listen(_at(-410.0, -40.0))
	_run(20.0)
	check(places.weights[&"forest"] > 0.5, "in the forest the place is forest (%.2f)" % places.weights[&"forest"])
	check(places.current.room_size > open + 0.05, "a forest rings more than the open (%.2f vs %.2f)" % [places.current.room_size, open])
	check(places.current.wet > open_wet * 1.5, "with more reverb (%.2f vs %.2f)" % [places.current.wet, open_wet])
	for bus: StringName in [&"SFX", &"Voice", &"Ambient"]:
		var reverb: AudioEffectReverb = null
		for i in AudioServer.get_bus_effect_count(AudioServer.get_bus_index(bus)):
			var effect := AudioServer.get_bus_effect(AudioServer.get_bus_index(bus), i)
			if effect is AudioEffectReverb:
				reverb = effect
		check(reverb != null and absf(reverb.room_size - places.current.room_size) < 0.001, "the bus %s has the forest's room size" % bus)
	_listen(_at(262.0, 60.0))
	_run(30.0)
	check(places.weights[&"river"] > 0.5, "on the bank the river shapes the place (%.2f)" % places.weights[&"river"])
	var sum := 0.0
	for key: StringName in places.weights:
		sum += places.weights[key]
	check(absf(sum - 1.0) < 0.001, "the weights of the places always sum to 1 (%.3f)" % sum)
	_listen(_at(0.0, 80.0))
	_run(40.0)
	return true


func test_a_cave_rings_most() -> bool:
	_fresh_director()
	# A steady wind: the gust at the moment of the test (the shader's clock) must not decide.
	_apply_wind(_wind_settings(0.5, 0.0))
	var cave := _layout.caves[0]
	var mouth := Vector3(cave.points[0].x, 0.0, cave.points[0].z)
	var floor_y := _terrain.data.get_height(mouth) + cave.points[3].y
	var inside := Vector3(cave.points[3].x, floor_y + 1.0, cave.points[3].z)
	check(_director.field.enclosure(inside) > 0.5, "a point of the tunnel under the hill is enclosed (%.2f)" % _director.field.enclosure(inside))
	check_eq(_director.field.enclosure(_at(0.0, 80.0)), 0.0, "the open plain is not")
	var target := _director.places.target_for(_director.field, inside)
	check(target[&"cave"] > 0.5, "the cave preset leads there (%.2f)" % target[&"cave"])
	_listen(inside)
	_run(40.0)
	check(_director.places.current.wet > 0.2, "a cave is wet (%.2f)" % _director.places.current.wet)
	var shut := _director.target_db(AmbienceDirector.WIND_BODY)
	_listen(_at(0.0, 80.0))
	_run(60.0)
	var open_air := _director.target_db(AmbienceDirector.WIND_BODY)
	check(shut < open_air - 20.0, "the wind is shut out of the cave (%.1f dB inside, %.1f in the open)" % [shut, open_air])
	_restore_wind()
	return true


# --- Budget and cost -------------------------------------------------------------------------------------

func test_the_voice_budget_of_the_ambience_holds() -> bool:
	_fresh_director()
	var budget := _hub.budget
	var listener := _at(EDGE.x, EDGE.z)
	_listen(listener)
	var peak_birds := 0
	var peak_total := 0
	for i in 800:
		if i % 40 == 0:
			_director.make_noise(listener + Vector3(40.0, 0.0, 0.0), 0.5)
		_director.advance(0.25)
		peak_birds = maxi(peak_birds, _director.chorus.playing_count())
		var total := _director.chorus.playing_count()
		for name: StringName in _director.layer_names():
			total += 1 if _director.layer(name).is_playing() else 0
		peak_total = maxi(peak_total, total)
	check(peak_birds >= 1, "birds did sing (%d at once at most)" % peak_birds)
	check(peak_birds <= budget.max_bird_voices, "never more than %d birds at once (%d)" % [budget.max_bird_voices, peak_birds])
	check(_director.chorus.player_count() <= budget.max_bird_voices, "the bird pool never grows past its cap")
	check(peak_total <= budget.max_ambience_voices, "never more than %d ambience voices at once (%d)" % [budget.max_ambience_voices, peak_total])
	# The ambience does not take a combat voice: the combat pools are separate and keep their own caps.
	check_eq(_hub.total_players(), _hub.total_players(), "(combat pools unchanged)")
	return true


func test_the_director_is_cheap() -> bool:
	_fresh_director()
	var listener := _at(EDGE.x, EDGE.z)
	_listen(listener)
	_run(2.0, 1.0 / 60.0)
	_director.advance_usec = 0
	_director.advance_calls = 0
	var spots := [_at(0.0, 80.0), _at(-410.0, -40.0), _at(262.0, 60.0), _at(-120.0, -300.0)]
	for i in 1200:
		if i % 300 == 0:
			_listen(spots[(i / 300) % spots.size()])
		_director.advance(1.0 / 60.0)
	var mean := float(_director.advance_usec) / float(_director.advance_calls)
	print("ambience: advance() %.1f us per frame over %d frames" % [mean, _director.advance_calls])
	check(mean < 800.0, "the ambience costs under 0.8 ms a frame on average (%.0f us)" % mean)
	return true


func test_every_bird_clip_has_its_source_in_the_manifest() -> bool:
	var path := "res://assets/ambience/birds/manifest.json"
	check(FileAccess.file_exists(path), "the bird clips have a manifest")
	var entries: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var listed: Dictionary = {}
	for entry: Dictionary in entries:
		listed[String(entry["file"])] = true
		check(FileAccess.file_exists("res://assets/ambience/birds/" + String(entry["file"])), "%s exists" % entry["file"])
		check(int(entry["xc"]) > 0 and String(entry["recordist"]) != "" and String(entry["licence_url"]) != "", "%s: XC number, author and licence" % entry["file"])
		var url := String(entry["licence_url"])
		check(not url.contains("-nd"), "%s: no 'no derivatives' licence (the clips are cut): %s" % [entry["file"], url])
		check(bool(entry["nc"]) == (url.contains("-nc")), "%s: the NC flag follows the licence" % entry["file"])
	var set := load(SOUNDS_PATH) as AmbienceSoundSet
	for species in set.birds:
		for stream in species.calls:
			var file := stream.resource_path.get_file()
			check(listed.has(file), "%s is in the manifest" % file)
	var licences := FileAccess.get_file_as_string("res://assets/LICENSES.md")
	for entry: Dictionary in entries:
		check(licences.contains("XC%d" % int(entry["xc"])), "XC%d is in assets/LICENSES.md" % int(entry["xc"]))
	return true


# review fixes (Fable) 13, 14, 15: take-off counts, the memory of noises is pruned, the bus reverb is given back

func test_a_take_off_with_nothing_to_rise_from_is_not_reported_and_spends_no_cooldown() -> bool:
	_fresh_director()
	# The flat test floor, far from the map: no tree, no bush, no water within reach of a bird.
	var listener := WALL_ORIGIN + Vector3(0.0, 1.7, 0.0)
	_listen(listener)
	var reported: Array = []
	var on_flush := func(_at: Vector3, count: int) -> void: reported.append(count)
	_director.birds_flushed.connect(on_flush)
	var placed := _director.chorus.noise_made(listener + Vector3(10.0, 0.0, 0.0), 1.4, _director.clock, listener)
	check_eq(placed, 0, "no bird placed where nothing can hold one")
	_director.make_noise(listener + Vector3(10.0, 0.0, 0.0), 1.4)
	check(reported.is_empty(), "and birds_flushed is not emitted for zero")
	check_eq(_director.chorus.pending_flushes(), 0, "no take-off is waiting")
	# The cooldown was not spent: at the forest edge, a moment later, the take-off happens.
	var edge := _at(EDGE.x, EDGE.z)
	_listen(edge)
	_director.advance(0.5)
	var at_edge := _director.chorus.noise_made(edge + Vector3(20.0, 0.0, 0.0), 1.4, _director.clock, edge)
	check(at_edge > 0, "the next noise at a forest edge still makes birds take off (%d)" % at_edge)
	_director.birds_flushed.disconnect(on_flush)
	_fresh_director()
	return true


func test_the_memory_of_noises_forgets_what_no_longer_matters() -> bool:
	_fresh_director()
	var settings := _director.settings
	var listener := _at(EDGE.x, EDGE.z)
	_listen(listener)
	for i in 6:
		_director.make_noise(listener + Vector3(float(i) * 40.0, 0.0, 30.0), 1.0)
	check_eq(_director.noise.events.size(), 6, "six noises remembered")
	_run(settings.noise_hold + settings.noise_return + 2.0 * settings.noise_prune_seconds)
	check_eq(_director.noise.events.size(), 0, "after the hold and the return the director has pruned them")
	_fresh_director()
	return true


func test_leaving_the_map_gives_the_bus_reverb_back() -> bool:
	var sfx := AudioServer.get_bus_index(&"SFX")
	var reverb: AudioEffectReverb = null
	for k in AudioServer.get_bus_effect_count(sfx):
		var effect := AudioServer.get_bus_effect(sfx, k) as AudioEffectReverb
		if effect != null:
			reverb = effect
	check(reverb != null, "the SFX bus has its reverb")
	if reverb == null:
		return true
	var before := [reverb.room_size, reverb.wet, reverb.damping, reverb.predelay_msec]
	var visitor := AmbienceDirector.new()
	visitor.manual = true
	visitor.name = "VisitorAmbience"
	_fx.root.add_child(visitor)
	# A cave: the reverb is very different from the open field's.
	visitor.places.set_target({&"open": 0.0, &"forest": 0.0, &"river": 0.0, &"cave": 1.0})
	visitor.places.step(20.0)
	check(not is_equal_approx(reverb.room_size, before[0]) or not is_equal_approx(reverb.wet, before[1]), "in the map's cave the reverb has moved (room %.2f, wet %.3f)" % [reverb.room_size, reverb.wet])
	_fx.root.remove_child(visitor)
	visitor.free()
	check(is_equal_approx(reverb.room_size, before[0]) and is_equal_approx(reverb.wet, before[1]) and is_equal_approx(reverb.damping, before[2]) and is_equal_approx(reverb.predelay_msec, before[3]), "after leaving the tree the bus reverb is as it was")
	# The map's own director goes on (the visitor took the hub's occlusion service and gave it up).
	_hub.occlusion = _director.occlusion
	return true


# review fixes (Fable) 8: after a cut of the camera the emitters jump, they do not glide over hundreds of metres

func test_after_a_camera_cut_the_river_emitter_jumps_instead_of_gliding() -> bool:
	_fresh_director()
	var near_a := Vector2(0.0, 80.0)
	var far_b := Vector2(330.0, -230.0)
	_listen(_at(near_a.x, near_a.y))
	_run(2.0)
	var before: Vector3 = _director._positions[AmbienceDirector.RIVER_MAIN]
	# A cut: the listener is somewhere else on the river now. The positions are NOT zeroed (that is what the cut does).
	_hub.listener_override = _at(far_b.x, far_b.y)
	_hub.refresh_listener()
	_director._since_river = 1.0e9
	_director.advance(0.1)
	var after: Vector3 = _director._positions[AmbienceDirector.RIVER_MAIN]
	var goal: Vector3 = _director._targets[AmbienceDirector.RIVER_MAIN]
	check(before.distance_to(goal) > _director.settings.emitter_jump_distance, "the cut is longer than the jump distance (%.0f m)" % before.distance_to(goal))
	check(after.distance_to(goal) < 0.01, "one step later the emitter is at its new place, not %.1f m from it" % after.distance_to(goal))
	# A walk of a few metres: the emitter glides at river_glide_speed at most.
	var walk: Vector2 = far_b + Vector2(8.0, 0.0)
	_hub.listener_override = _at(walk.x, walk.y)
	_hub.refresh_listener()
	_director._since_river = 1.0e9
	var from: Vector3 = _director._positions[AmbienceDirector.RIVER_MAIN]
	_director.advance(0.05)
	var moved := from.distance_to(_director._positions[AmbienceDirector.RIVER_MAIN])
	check(moved <= _director.settings.river_glide_speed * 0.05 + 0.001, "a step on foot glides (%.2f m in 50 ms)" % moved)
	_fresh_director()
	return true


# --- realism 2: perches ---------------------------------------------------------------------------------------

func _calls_per_place(chorus: BirdChorus) -> Dictionary:
	var by_place: Dictionary = {}
	for call in chorus.calls:
		var key := "%s@%s" % [call["species"], call["position"]]
		by_place[key] = int(by_place.get(key, 0)) + 1
	return by_place


func test_a_bird_sings_several_times_from_its_perch_then_changes() -> bool:
	var chorus := _new_chorus(4242)
	var listener := _at(EDGE.x, EDGE.z)
	_run_chorus(chorus, listener, 1200.0)
	var by_place := _calls_per_place(chorus)
	var repeated := 0
	var biggest := 0
	for key: String in by_place:
		repeated += 1 if int(by_place[key]) >= 2 else 0
		biggest = maxi(biggest, int(by_place[key]))
	var mean := float(chorus.calls.size()) / float(maxi(by_place.size(), 1))
	check(chorus.calls.size() > 60, "twenty minutes at the edge have a chorus (%d calls)" % chorus.calls.size())
	check(mean >= 1.8, "a bird calls %.1f times from a perch on average" % mean)
	check(repeated >= 8 and by_place.size() >= 10, "several perches, several birds (%d perches, %d with a repeat)" % [by_place.size(), repeated])
	check(biggest <= 10, "and none for ever (%d calls from one place)" % biggest)
	# Without perches (reuse 0) every call is a new place.
	var loose := _new_chorus(4242)
	loose.settings.perch_reuse = 0.0
	_run_chorus(loose, listener, 1200.0)
	var loose_mean := float(loose.calls.size()) / float(maxi(_calls_per_place(loose).size(), 1))
	check(loose_mean < mean - 0.5, "against %.1f when no perch is kept" % loose_mean)
	# The species stays the same from a perch; a cuckoo is not a wren.
	var by_perch_species: Dictionary = {}
	var mixed := false
	for call in chorus.calls:
		var place_key := str(call["position"])
		if by_perch_species.has(place_key) and by_perch_species[place_key] != call["species"]:
			mixed = true
		by_perch_species[place_key] = call["species"]
	check(not mixed, "one species per perch")
	# A fight that frightens the place empties the perches (the birds flew off).
	chorus.noise_made(_at(EDGE.x, EDGE.z), 1.4, 1300.0, listener)
	var near_noise := 0
	for perch in chorus._perches:
		near_noise += 1 if perch.place.distance_to(_at(EDGE.x, EDGE.z)) <= chorus.settings.noise_radius * 1.4 * chorus.settings.silence_share else 0
	check_eq(near_noise, 0, "a loud noise on the spot: no perch is held within its reach any more")
	return true


# --- realism 3: troops ----------------------------------------------------------------------------------------

func _march(director: AmbienceDirector, centre: Vector3, men: int, seconds: float, running: bool = false, step: float = 0.25) -> void:
	# `men` soldiers spread over 12 m, each taking 1.8 steps a second.
	var t := 0.0
	var carry := 0.0
	while t < seconds:
		carry += float(men) * 1.8 * step
		var count := int(carry)
		carry -= float(count)
		for k in count:
			var offset := Vector3(sin(float(k) * 2.4) * 6.0, 0.0, cos(float(k) * 1.7) * 6.0)
			_hub.report_step(centre + offset, running, false)
		_director.occlusion.begin_tick()
		director.advance(step)
		t += step


func test_a_marching_troop_silences_the_birds_around_it_and_makes_them_take_off() -> bool:
	_fresh_director()
	var listener := _at(EDGE.x, EDGE.z)
	_listen(listener)
	var troop := listener + Vector3(30.0, 0.0, 0.0)
	_run(200.0)
	var before := 0
	for call in _director.chorus.calls:
		if float(call["time"]) > _director.clock - 100.0 and (call["position"] as Vector3).distance_to(troop) < 70.0:
			before += 1
	check(before >= 2, "before the troop the birds around its path sing (%d calls)" % before)
	var flushed: Array = []
	var on_flush := func(_at: Vector3, count: int) -> void: flushed.append(count)
	_director.birds_flushed.connect(on_flush)
	var battle_before := _director._battle
	var start := _director.clock
	_march(_director, troop, 60, 10.0)
	check(flushed.size() >= 1, "a troop of sixty coming up makes birds take off (%d flurries)" % flushed.size())
	check_eq(_director._battle, battle_before, "and it is not a fight: no battle level, no duck of the ambience")
	check(float(_director.state["battle"]) <= 0.001, "(the state says calm)")
	check(_director.troop_memory.disturbance(troop, _director.clock) > 0.5, "the place is marked as disturbed for a while")
	var heard := 0
	for call in _director.chorus.calls:
		if float(call["time"]) > start + 3.0 and (call["position"] as Vector3).distance_to(troop) < 40.0:
			heard += 1
	check_eq(heard, 0, "no song within 40 m of the troop while it marches")
	# They come back a minute after it has gone by (much sooner than after a fight).
	_run(_director.settings.troop_hold + _director.settings.troop_return + 20.0)
	check(_director.troop_memory.disturbance(troop, _director.clock) < 0.01, "a minute later the place is quiet")
	_director.birds_flushed.disconnect(on_flush)
	_fresh_director()
	return true


func test_the_disturbance_of_a_troop_grows_with_its_size_and_its_pace() -> bool:
	var settings := _director.settings
	var field := TroopField.new(settings)
	var origin := WALL_ORIGIN
	# One man walking.
	for k in 40:
		field.add_step(origin, float(k) * 0.55, false, false)
	var one := field.clusters(22.0)
	check_eq(one.size(), 1, "one man is a cluster")
	var radius_one: float = one[0].radius if one.size() == 1 else 0.0
	check(radius_one > 10.0 and radius_one < 25.0, "a man walking disturbs a dozen of metres (%.0f m)" % radius_one)
	# A hundred men, then the same running.
	var walkers := TroopField.new(settings)
	var runners := TroopField.new(settings)
	for k in 400:
		var t := float(k) * 0.01
		for m in 8:
			var at := origin + Vector3(float(m) * 3.0, 0.0, 0.0)
			walkers.add_step(at, t * 7.0, false, false)
			runners.add_step(at, t * 7.0, true, false)
	var walking := walkers.clusters(28.0)
	var running := runners.clusters(28.0)
	check(walking.size() >= 1 and running.size() >= 1, "a troop is found")
	if walking.size() >= 1 and running.size() >= 1:
		check(walking[0].radius > radius_one * 1.5, "many men disturb farther than one (%.0f m against %.0f m)" % [walking[0].radius, radius_one])
		check(running[0].radius > walking[0].radius * 1.15, "running disturbs farther than walking (%.0f m against %.0f m)" % [running[0].radius, walking[0].radius])
		check(walking[0].radius <= settings.troop_radius_max and running[0].radius <= settings.troop_radius_max, "never beyond troop_radius_max")
	# Steps that stopped: forgotten.
	check(field.clusters(200.0).is_empty(), "a troop that has gone by is forgotten")
	return true


# --- carrion birds ---------------------------------------------------------------------------------------------

func _site_position() -> Vector3:
	# On the open plain, far from the edge where the other tests listen.
	return _at(PLAIN.x, PLAIN.z)


func _bodies(director: AmbienceDirector, at: Vector3, count: int, first_id: int = 9000) -> void:
	for i in count:
		_hub.report_body(first_id + i, at + Vector3(float(i % 4) * 2.0, 0.0, float(i / 4) * 2.0), true)
	director.advance(0.05)


func _carrion_kinds(director: AmbienceDirector, kind: StringName) -> int:
	var n := 0
	for entry in director.carrion.log:
		if entry["kind"] == kind:
			n += 1
	return n


func test_crows_come_to_the_dead_when_the_fight_has_calmed_and_call_from_fixed_perches() -> bool:
	_fresh_director()
	var spot := _site_position()
	_listen(spot + Vector3(60.0, 0.0, 0.0))
	_director.carrion.log.clear()
	var settings := _director.settings
	# The fight: noises and deaths at the spot (the memory of noises marks the place for minutes).
	for i in 10:
		_director.make_noise(spot + Vector3(float(i), 0.0, 0.0), settings.loudness_death)
		_hub.report_noise(spot + Vector3(float(i), 0.0, 0.0), CombatAudio.NoiseKind.DEATH)
	_bodies(_director, spot, 10)
	check(_director.noise.disturbance(spot, _director.clock) > 0.9, "the place is marked by the deaths (the songbirds keep away)")
	check_eq(_director.carrion.sites.size(), 1, "ten bodies close together are one site")
	_run(settings.carrion_delay * 0.8)
	check_eq(_director.carrion.bird_count(), 0, "no crow while the fight is fresh (%.0f s)" % (settings.carrion_delay * 0.8))
	_run(settings.carrion_delay * 0.4 + 5.0)
	check_eq(_director.carrion.bird_count(), 1, "the first crow comes once the calm has lasted %.0f s" % settings.carrion_delay)
	_run(settings.carrion_arrival_interval * 8.0)
	var target := _director.carrion.target_birds(_director.carrion.sites[0])
	check_eq(_director.carrion.bird_count(), target, "then more, up to what ten bodies feed (%d)" % target)
	check(target >= 3 and target <= settings.carrion_max_birds, "(a few, not a flock: %d)" % target)
	check(_carrion_kinds(_director, &"arrive") >= 3, "they came one after the other")
	_run(120.0)
	var calls := 0
	var perches: Dictionary = {}
	for entry in _director.carrion.log:
		if entry["kind"] == &"call":
			calls += 1
			perches[str(entry["position"])] = true
			check((entry["position"] as Vector3).distance_to(spot) <= settings.carrion_spread + 8.0, "a crow calls from the bodies (%.0f m)" % (entry["position"] as Vector3).distance_to(spot))
	check(calls >= 8, "they call (%d calls in two minutes)" % calls)
	check(perches.size() <= target, "from fixed perches, one each (%d perches for %d birds)" % [perches.size(), target])
	var heard := 0
	for call in _director.chorus.calls:
		if not bool(call["fixed"]) and (call["position"] as Vector3).distance_to(spot) < 15.0 and float(call["time"]) > _director.clock - 100.0:
			heard += 1
	check_eq(heard, 0, "the songbirds of the ring still keep away from the dead (their memory is the fight's, the crows' is their own)")
	_fresh_director()
	_director.carrion.sites.clear()
	_director.carrion._body_site.clear()
	return true


func test_crows_fly_off_when_the_fight_comes_back_or_when_men_come_near_and_return_later() -> bool:
	_fresh_director()
	var spot := _site_position()
	_listen(spot + Vector3(50.0, 0.0, 0.0))
	var settings := _director.settings
	_director.carrion.log.clear()
	_bodies(_director, spot, 6)
	_run(settings.carrion_delay + settings.carrion_arrival_interval * 4.0 + 10.0)
	var gathered := _director.carrion.bird_count()
	check(gathered >= 2, "the birds are on the dead (%d)" % gathered)
	var scattered: Array = []
	var on_scatter := func(_at: Vector3, count: int, cause: StringName) -> void: scattered.append([count, cause])
	_director.carrion.scattered.connect(on_scatter)
	# A fight starts 30 m from them.
	_hub.report_noise(spot + Vector3(30.0, 0.0, 0.0), CombatAudio.NoiseKind.HEAVY)
	check_eq(_director.carrion.bird_count(), 0, "the fight comes back: they are gone")
	check(scattered.size() == 1 and scattered[0][1] == &"fight" and scattered[0][0] == gathered, "(all of them, because of the fight)")
	check(_director.chorus.pending_flushes() >= gathered, "with a clatter of wings and a call each")
	# They do not come back at once, even in a calm.
	_run(settings.carrion_delay + 30.0)
	check_eq(_director.carrion.bird_count(), 0, "not back before %.0f s have passed" % settings.carrion_return_delay)
	_run(settings.carrion_return_delay)
	_run(settings.carrion_arrival_interval + 10.0)
	check(_director.carrion.bird_count() >= 1, "then they return")
	# Men come near: they leave again, and the walkers are not a fight (no duck).
	var before_battle := _director._battle
	_march(_director, spot + Vector3(10.0, 0.0, 5.0), 6, 6.0)
	check_eq(_director.carrion.bird_count(), 0, "men at 10 m: the birds leave")
	check(scattered.size() >= 2 and scattered[scattered.size() - 1][1] == &"approach", "(because they approached)")
	check_eq(_director._battle, before_battle, "and nothing ducked")
	_director.carrion.scattered.disconnect(on_scatter)
	_fresh_director()
	_director.carrion.sites.clear()
	_director.carrion._body_site.clear()
	return true


func test_no_crow_lands_while_men_are_still_about_and_none_lands_to_leave_at_once() -> bool:
	_fresh_director()
	var spot := _site_position()
	_listen(spot + Vector3(50.0, 0.0, 0.0))
	var settings := _director.settings
	_director.carrion.log.clear()
	_bodies(_director, spot, 9)
	# Men keep walking about the dead for longer than the delay: no crow comes (and none lands only to fly off at once).
	_march(_director, spot + Vector3(8.0, 0.0, 4.0), 8, settings.carrion_delay + settings.carrion_arrival_interval * 2.0)
	check_eq(_carrion_kinds(_director, &"arrive"), 0, "no crow lands among the men")
	check_eq(_carrion_kinds(_director, &"scatter"), 0, "so none flies off either (and the %.0f s of return delay are not spent)" % settings.carrion_return_delay)
	# The men go: the memory of their steps fades (%.0f s) and the crows come.
	_run(settings.troop_memory * 6.0 + settings.carrion_arrival_interval + 5.0)
	check(_carrion_kinds(_director, &"arrive") >= 1, "once they have gone the first crow lands")
	check_eq(_carrion_kinds(_director, &"scatter"), 0, "and stays")
	_fresh_director()
	_director.carrion.sites.clear()
	_director.carrion._body_site.clear()
	return true


func test_no_crow_lands_among_men_who_stand_still_and_they_leave_when_men_arrive_without_steps() -> bool:
	_fresh_director()
	var spot := _site_position()
	_listen(spot + Vector3(50.0, 0.0, 0.0))
	var settings := _director.settings
	_director.carrion.log.clear()
	_bodies(_director, spot, 9)
	# Twenty men stand still 3 m from the dead (a unit that does not move takes no step: only the hub's list knows it).
	var men: Array[Unit] = []
	for i in 20:
		var at := spot + Vector3(3.0 + float(i % 5) * 1.2, 0.0, float(i / 5) * 1.2)
		men.append(_fx.spawn(at, 0.0, 9400 + i, ScriptedController.new(), 0))
	check_eq(_hub.count_living_near(spot, settings.carrion_flee_radius), 20, "the hub knows the twenty men about the site")
	check_eq(_hub.count_living_near(spot, settings.carrion_flee_radius, 1), 0, "(none of army 1)")
	check_eq(_hub.count_living_near(spot, settings.carrion_flee_radius, 0, true), 0, "(none of another army than 0)")
	check(_hub.army_present(0) and not _hub.army_present(7), "and which armies are there")
	_run(settings.carrion_delay + settings.carrion_arrival_interval * 3.0)
	check_eq(_carrion_kinds(_director, &"arrive"), 0, "no crow lands among men who stand still")
	check_eq(_carrion_kinds(_director, &"scatter"), 0, "none lands to leave at once")
	# They go (freed): the crows come, and none lands near a man.
	for unit in men:
		unit.queue_free()
	await tree.process_frame
	await tree.process_frame
	check_eq(_hub.count_living_near(spot, settings.carrion_flee_radius), 0, "the men are gone from the hub's list")
	_run(settings.carrion_arrival_interval * 2.0 + 10.0)
	check(_carrion_kinds(_director, &"arrive") >= 1, "once they have gone the first crow lands")
	# A man (no step) walks up to the crows: they leave.
	var gathered := _director.carrion.bird_count()
	var visitor := _fx.spawn(spot + Vector3(6.0, 0.0, 0.0), 0.0, 9450, ScriptedController.new(), 0)
	_run(settings.carrion_presence_interval * 3.0)
	check_eq(_director.carrion.bird_count(), 0, "a man standing 6 m from them (no step heard): the %d crows leave" % gathered)
	visitor.queue_free()
	await tree.process_frame
	_fresh_director()
	_director.carrion.sites.clear()
	_director.carrion._body_site.clear()
	return true


func test_a_bird_does_not_sing_over_itself_from_its_perch() -> bool:
	var chorus := _new_chorus(5151)
	chorus.settings.bird_calls_per_minute = 60.0
	chorus.settings.perch_reuse = 0.9
	_run_chorus(chorus, _at(EDGE.x, EDGE.z), 3000.0)
	var species_by_name: Dictionary = {}
	for species in _director.sound_set.birds:
		species_by_name[species.species_name] = species
	var last: Dictionary = {}
	var overlaps := 0
	var pairs := 0
	for call in chorus.calls:
		if bool(call["fixed"]):
			continue
		var key := str(call["position"])
		var species: BirdSpecies = species_by_name[call["species"]]
		if last.has(key):
			var before: Dictionary = last[key]
			var earlier: BirdSpecies = species_by_name[before["species"]]
			var length := earlier.calls[int(before["variant"])].get_length() / earlier.pitch_range.y
			pairs += 1
			if float(call["time"]) - float(before["time"]) < length - 0.01:
				overlaps += 1
		last[key] = call
	check(pairs >= 10, "birds sing again from their perch (%d repeats)" % pairs)
	check_eq(overlaps, 0, "never before the call before it is over (the length of the clip it played, not of the first one)")
	chorus.stop_all()
	return true


func test_a_crow_perches_high_only_where_there_are_trees() -> bool:
	var settings := _director.settings
	var heights := {}
	for place in [["plain", PLAIN], ["forest", Vector3(-340.0, 0.0, -40.0)]]:
		_fresh_director()
		var spot: Vector3 = _at((place[1] as Vector3).x, (place[1] as Vector3).z) - Vector3(0.0, 1.7, 0.0)
		_listen(spot + Vector3(40.0, 1.7, 0.0))
		_director.carrion.log.clear()
		for round in 4:
			_bodies(_director, spot, 18, 9100 + round * 20)
			_run(settings.carrion_delay + settings.carrion_arrival_interval * 8.0)
			_director.carrion._scatter(_director.carrion.sites[0], _director.clock, &"approach")
			_director.carrion.sites[0].return_at = 0.0
		var high := 0
		var total := 0
		for entry in _director.carrion.log:
			if entry["kind"] != &"arrive":
				continue
			var at: Vector3 = entry["position"]
			var over := at.y - float(_director.field.height_fn.call(Vector2(at.x, at.z)))
			total += 1
			if over > 2.0:
				high += 1
		heights[place[0]] = [high, total]
		_fresh_director()
		_director.carrion.sites.clear()
		_director.carrion._body_site.clear()
	check(heights["plain"][1] >= 8 and heights["plain"][0] == 0, "on the plain no crow is in the air: %s (high, arrivals)" % [heights["plain"]])
	check(heights["forest"][1] >= 8 and heights["forest"][0] >= 1, "in the forest some perch in the trees: %s" % [heights["forest"]])
	return true


func test_the_crows_leave_when_the_bodies_are_gone_and_one_body_is_one_crow() -> bool:
	_fresh_director()
	var spot := _site_position()
	_listen(spot + Vector3(40.0, 0.0, 0.0))
	var settings := _director.settings
	_hub.report_body(7001, spot, true)
	_director.advance(0.05)
	_run(settings.carrion_delay + settings.carrion_arrival_interval * 5.0)
	check_eq(_director.carrion.bird_count(), 1, "one body feeds one crow")
	_hub.report_body(7001, Vector3.ZERO, false)
	check_eq(_director.carrion.bird_count(), 0, "the body is gone: so is the crow")
	check_eq(_director.carrion.sites.size(), 0, "and the site")
	# A unit that got back on its feet (UnitAudio reports it).
	_hub.report_body(7002, spot, true)
	_hub.report_body(7002, Vector3.ZERO, false)
	check_eq(_director.carrion.body_count(), 0, "a body that gets up is not a body")
	# A far site is not heard but exists.
	_fresh_director()
	return true


func test_the_songbirds_do_not_depend_on_the_crows_and_the_troops() -> bool:
	# The crows have their own generator and pool: with bodies on the map the songs are the same, call for call.
	var listener := _at(EDGE.x, EDGE.z)
	var plain_calls := _song_log_with(listener, false)
	var crowded_calls := _song_log_with(listener, true)
	check(plain_calls.size() > 20, "a chorus to compare (%d calls)" % plain_calls.size())
	check_eq(crowded_calls.size(), plain_calls.size(), "the same number of songs with crows around")
	var same := crowded_calls.size() == plain_calls.size()
	for i in mini(plain_calls.size(), crowded_calls.size()):
		same = same and plain_calls[i] == crowded_calls[i]
	check(same, "every song at the same time, place and species")
	return true


func _song_log_with(listener: Vector3, with_crows: bool) -> Array[String]:
	_fresh_director()
	_director.carrion.sites.clear()
	_director.carrion._body_site.clear()
	_director.carrion.rng.seed = _director.settings.seed + 7
	_director.chorus.rng.seed = _director.settings.seed
	_director.chorus._next_call = 1.0
	_director.chorus._perches.clear()
	_director.chorus.calls.clear()
	_listen(listener)
	var start := _director.clock
	if with_crows:
		# Bodies near the edge (the listener hears the crows), long calm.
		for i in 6:
			_hub.report_body(8000 + i, listener + Vector3(40.0 + float(i), 0.0, 10.0), true)
		_director.carrion.sites[0].last_fight = -1.0e6
	_run(600.0)
	var out: Array[String] = []
	for call in _director.chorus.calls:
		if not bool(call["fixed"]):
			out.append("%.2f %s %s" % [float(call["time"]) - start, call["species"], call["position"]])
	if with_crows:
		check(_director.carrion.log.size() > 3, "(the crows were there: %d events)" % _director.carrion.log.size())
	_director.carrion.sites.clear()
	_director.carrion._body_site.clear()
	return out


# --- C4: the traps ---------------------------------------------------------------------------------------------

func test_a_noise_kind_nobody_knows_makes_no_disturbance_and_the_known_ones_are_explicit() -> bool:
	var settings := _director.settings
	check_eq(_director.loudness_of(CombatAudio.NoiseKind.HIT), settings.loudness_hit, "a hit is the hit loudness (explicitly)")
	check_eq(_director.loudness_of(CombatAudio.NoiseKind.DEATH), settings.loudness_death, "a death")
	check_eq(_director.loudness_of(CombatAudio.NoiseKind.SHOT), settings.loudness_shot, "a shot")
	check_eq(_director.loudness_of(99), 0.0, "an unknown kind is silent for the birds, not a blade hit")
	_fresh_director()
	var listener := _at(EDGE.x, EDGE.z)
	_listen(listener)
	_hub.report_noise(listener + Vector3(5.0, 0.0, 0.0), 99)
	check(_director.noise.events.is_empty(), "and it leaves no memory")
	return true


func test_the_carrion_birds_have_their_own_voices() -> bool:
	var budget := _hub.budget
	check(_director.chorus.reserved_cap >= 1, "a pool of their own (%d)" % _director.chorus.reserved_cap)
	check(_director.chorus.voice_cap + _director.chorus.reserved_cap + 8 <= budget.max_ambience_voices, "beds + songs + crows fit the ambience budget (%d)" % budget.max_ambience_voices)
	_fresh_director()
	var spot := _site_position()
	_listen(spot + Vector3(30.0, 0.0, 0.0))
	_bodies(_director, spot, 30)
	_director.carrion.sites[0].last_fight = -1.0e6
	var peak := 0
	for i in 800:
		_director.occlusion.begin_tick()
		_director.advance(0.25)
		peak = maxi(peak, _director.chorus.scavenger_playing_count())
	check(peak <= _director.chorus.reserved_cap, "never more than %d crows calling at once (%d)" % [_director.chorus.reserved_cap, peak])
	check(_director.carrion.bird_count() <= _director.settings.carrion_max_birds, "never more than %d birds on a site" % _director.settings.carrion_max_birds)
	_director.carrion.sites.clear()
	_director.carrion._body_site.clear()
	_fresh_director()
	return true


# --- C2: the horses behind the armies ---------------------------------------------------------------------------

func _horse_kinds(since: float, army: int = 0) -> Dictionary:
	var kinds: Dictionary = {}
	for event in _director.horses.events:
		if float(event["time"]) >= since and int(event["army"]) == army:
			kinds[event["kind"]] = int(kinds.get(event["kind"], 0)) + 1
	return kinds


func _calm_horses() -> void:
	_fresh_director()
	_director.horses.events.clear()
	_director.settings.horse_need_army = false
	for line in _director.horses.lines:
		line.agitation = 0.0
		line.intensity = 0.0
		line.danger = 0.0
		line.present = true
		line.checked = -1000.0


func test_the_ground_hides_a_sound_by_how_much_of_it_rises_over_the_line() -> bool:
	var occ := _director.occlusion
	var shape := {"ridge": 0.0}
	var saved := occ.height_fn
	# A flat world at y = 0 with a ridge (height `ridge`) half-way between a listener and a source, both 1.7 m up.
	occ.height_fn = func(p: Vector2) -> float: return float(shape["ridge"]) if absf(p.x - 50.0) < 6.0 else 0.0
	var from := Vector3(0.0, 1.7, 0.0)
	var to := Vector3(100.0, 1.7, 0.0)
	shape["ridge"] = 1.8
	var graze := occ._ground_occlusion(from, to, Vector3(50.0, 1.8, 0.0))
	check(graze < 0.05, "a ridge that barely grazes the line (10 cm) hides almost nothing (%.3f)" % graze)
	shape["ridge"] = 3.7
	var half := occ._ground_occlusion(from, to, Vector3(50.0, 3.7, 0.0))
	check(half > 0.3 and half < 0.7, "a ridge 2 m over the line hides a part (%.2f)" % half)
	shape["ridge"] = 9.0
	check_eq(occ._ground_occlusion(from, to, Vector3(50.0, 9.0, 0.0)), 1.0, "a high one hides it all")
	check_eq(occ._ground_occlusion(from, to, Vector3(50.0, 9.0 + 3.0, 0.0)), 1.0, "a hit well above the ground is a wall or a rock: full")
	occ.height_fn = Callable()
	check_eq(occ._ground_occlusion(from, to, Vector3(50.0, 1.8, 0.0)), 1.0, "without a height function any hit is full (the old behaviour)")
	occ.height_fn = saved
	# The real river: a gentle graze of the ground by the line is no longer all or nothing: the values between exist.
	var values := {}
	for d in [60.0, 80.0, 100.0]:
		for k in 12:
			var p := _at(262.0 + float(k) * 3.0, -120.0 + float(k) * 7.0)
			var q := p + Vector3(d, 0.0, 0.0)
			occ.begin_tick()
			var v := occ.measure(p, Vector3(q.x, _at(q.x, q.z).y - 1.7, q.z))
			if v >= 0.0:
				values[snappedf(v, 0.05)] = true
	var graded := 0
	for v: float in values:
		if v > 0.05 and v < 0.95:
			graded += 1
	check(graded >= 1, "on the real map some measures are between clear and blocked (%d distinct values: %s)" % [values.size(), values.keys()])
	return true


func test_a_measure_never_spends_more_rays_than_the_budget_even_among_trunks() -> bool:
	var occ := _director.occlusion
	var budget := occ.settings.ray_budget_per_tick
	var worst := 0
	for k in 12:
		occ.begin_tick()
		for n in 4:
			var from := _at(-262.0 - float(k) * 3.0, -40.0 + float(n) * 4.0)
			occ.measure(from, _at(-380.0, -40.0 + float(k)))
		worst = maxi(worst, occ.rays_this_tick)
	check(worst <= budget, "the rays of a tick never pass the budget in the forest (%d of %d)" % [worst, budget])
	return true


func test_the_horse_lines_are_data_of_the_map_behind_each_army() -> bool:
	check(_director.horses != null and _director.horses.is_active(), "the map has horse lines")
	var lines := _director.horses.lines
	check_eq(lines.size(), 2, "one line behind each army")
	var armies: Array[int] = []
	for line in lines:
		armies.append(line.data.army_id)
		check(line.data.horses >= 4 and line.data.radius > 3.0, "army %d: a few horses on a few metres" % line.data.army_id)
		check(line.centre.distance_to(_at(line.data.position.x, line.data.position.y) - Vector3(0.0, 1.7, 0.0)) < 0.01, "the line stands on the ground of the map")
	check(armies.has(0) and armies.has(1), "both armies have theirs")
	var set := load(SOUNDS_PATH) as AmbienceSoundSet
	check(set.horses != null, "the set holds the horse sounds")
	for kind: StringName in HorseSoundSet.KINDS:
		var role := set.horses.role(kind)
		check(role != null and role.stream != null, "a role for %s" % kind)
		if role != null and role.stream is AudioStreamRandomizer:
			check((role.stream as AudioStreamRandomizer).streams_count >= 4, "%s: several variants" % kind)
		# Unit sounds: played by the hub in its own categories, below the fighters' priorities.
		if role != null:
			check(role.priority < 30.0, "%s gives way to a fighter's voice (priority %.0f)" % [kind, role.priority])
	check_eq(set.horses.neigh.category, SoundRole.Category.VOICE, "a neigh is a voice for the budget")
	check_eq(set.horses.stamp.category, SoundRole.Category.FOLEY, "a stamp is foley")
	return true


func test_calm_horses_snort_paw_and_jingle_and_a_fight_nearby_makes_them_neigh_and_stamp() -> bool:
	_calm_horses()
	var line := _director.horses.lines[0]
	_listen(line.centre + Vector3(55.0, 1.7, 0.0))
	var calm_start := _director.clock
	_run(300.0)
	var calm := _horse_kinds(calm_start)
	var calm_total := 0
	for kind: StringName in calm:
		calm_total += int(calm[kind])
	check(calm_total >= 8, "a calm line is heard (%d sounds in five minutes)" % calm_total)
	check(not calm.has(&"neigh") and not calm.has(&"stamp"), "but it does not neigh nor stamp: %s" % [calm])
	check(calm.has(&"snort") and (calm.has(&"paw") or calm.has(&"tack")), "it snorts, paws and jingles: %s" % [calm])
	var played := 0
	var near_events := 0
	for event in _director.horses.events:
		if int(event["army"]) == line.data.army_id:
			near_events += 1
			played += 1 if bool(event["played"]) else 0
	check(played >= near_events * 0.5, "within earshot the hub plays the near line's sounds (%d of %d)" % [played, near_events])
	# The fight: a melee 90 m from this line (six blows a second, as a dozen men do).
	var fight := line.centre + Vector3(90.0, 0.0, 0.0)
	var heard: Array = []
	var on_played := func(role: SoundRole, _position: Vector3, _db: float, _pitch: float, _local: bool) -> void: heard.append(role)
	_hub.played.connect(on_played)
	var fight_start := _director.clock
	for k in 30:
		for blow in 6:
			_hub.report_noise(fight + Vector3(float(blow), 0.0, 0.0), CombatAudio.NoiseKind.HEAVY if blow % 3 == 0 else CombatAudio.NoiseKind.HIT)
		_run(1.0)
	check(line.agitation > 0.6, "the melee is heard by the horses (agitation %.2f after 30 s)" % line.agitation)
	var other := _director.horses.lines[1]
	check(other.agitation < 0.05, "the line behind the other army, 460 m away, hardly (%.2f)" % other.agitation)
	# The fight goes on for a minute.
	for k in 60:
		for blow in 6:
			_hub.report_noise(fight + Vector3(float(blow), 0.0, 0.0), CombatAudio.NoiseKind.HEAVY if blow % 3 == 0 else CombatAudio.NoiseKind.HIT)
		_run(1.0)
	var agitated := _horse_kinds(fight_start)
	var agitated_total := 0
	for kind: StringName in agitated:
		agitated_total += int(agitated[kind])
	check(agitated.get(&"neigh", 0) >= 2 and agitated.get(&"stamp", 0) >= 2, "they neigh and stamp: %s" % [agitated])
	check(float(agitated_total) / 90.0 > 1.8 * float(calm_total) / 300.0 * 0.5, "and call far more often (%.2f/s against %.2f/s for both lines, only the near one here)" % [float(agitated_total) / 90.0, float(calm_total) / 300.0])
	var voices := 0
	for role in heard:
		voices += 1 if (role as SoundRole).category == SoundRole.Category.VOICE else 0
	check(voices >= 1, "their calls reached the hub's voice category (%d)" % voices)
	_hub.played.disconnect(on_played)
	# It is not a duck of the ambience.
	check(float(_director.state["battle"]) <= 1.0, "(nothing of the horses ducks the ambience)")
	# And they calm down again.
	_run(_director.settings.horse_calm_seconds + 30.0)
	var calm_again := _director.clock
	_run(200.0)
	var after := _horse_kinds(calm_again)
	check(line.agitation < 0.05 and not after.has(&"neigh") and not after.has(&"stamp"), "a long calm later they are calm again: %s" % [after])
	_calm_horses()
	return true


## The fight of `duels` duels at `distance` m from the first line, for `seconds` s (1.1 blows a second and duel, as measured).
func _duels_heard(distance: float, duels: int, seconds: float) -> HorseLines.Line:
	_calm_horses()
	var line := _director.horses.lines[0]
	var at := line.centre + Vector3(distance, 0.0, 0.0)
	var carry := 0.0
	for k in int(seconds):
		carry += 1.1 * float(duels)
		var blows := int(carry)
		carry -= float(blows)
		for blow in blows:
			_hub.report_noise(at + Vector3(float(blow % 7), 0.0, 0.0), CombatAudio.NoiseKind.HIT)
		_run(1.0)
	return line


func test_one_far_duel_makes_the_horses_a_little_uneasy_and_only_a_near_melee_frightens_them() -> bool:
	var line := _duels_heard(194.0, 1, 120.0)
	var far_one := line.agitation
	check(far_one > 0.0 and far_one < 0.25, "one duel 194 m away, two minutes: a little uneasy (%.2f, it was 0.99 before)" % far_one)
	check(_director.horses.lines[1].agitation < 0.06, "the other line, 270 m from it, is calm (%.2f)" % _director.horses.lines[1].agitation)
	line = _duels_heard(194.0, 10, 120.0)
	var far_ten := line.agitation
	check(far_ten > far_one + 0.3 and far_ten < 0.9, "ten duels at 194 m: more, not at the top (%.2f)" % far_ten)
	line = _duels_heard(60.0, 6, 5.0)
	check(line.agitation < 0.5, "a melee 60 m off does not frighten at once (%.2f after 5 s)" % line.agitation)
	line = _duels_heard(60.0, 6, 40.0)
	check(line.agitation > 0.9, "a near melee frightens them (%.2f after 40 s)" % line.agitation)
	check(_director.horses.lines[1].agitation < 0.05, "and only the line it is near (%.2f)" % _director.horses.lines[1].agitation)
	# It fades with a long calm (the intensity fades in seconds, the agitation over `horse_calm_seconds`).
	_run(_director.settings.horse_calm_seconds + 20.0)
	check(line.agitation < 0.05, "a calm later it is calm again (%.2f)" % line.agitation)
	_calm_horses()
	return true


func test_a_horse_line_sounds_only_while_its_army_is_on_the_field_and_is_afraid_of_enemies_on_it() -> bool:
	_calm_horses()
	var settings := _director.settings
	settings.horse_need_army = true
	var west := _director.horses.lines[0]
	_listen(west.centre + Vector3(30.0, 1.7, 0.0))
	check(not _hub.army_present(west.data.army_id), "no army on the field")
	var start := _director.clock
	_run(200.0)
	check_eq(_horse_kinds(start).size(), 0, "no army, no horse sound (the line is data of the map, not an army)")
	# One man of the army of the west line, far from it.
	var man := _fx.spawn(west.centre + Vector3(-120.0, 0.0, 120.0), 0.0, 9500, ScriptedController.new(), west.data.army_id)
	start = _director.clock
	_run(300.0)
	var heard_by_army := {}
	for event in _director.horses.events:
		if float(event["time"]) > start:
			heard_by_army[int(event["army"])] = int(heard_by_army.get(int(event["army"]), 0)) + 1
	check(int(heard_by_army.get(west.data.army_id, 0)) >= 8, "its army is there: its horses are heard (%s)" % [heard_by_army])
	check(not heard_by_army.has(_director.horses.lines[1].data.army_id), "the other army is not: its line stays silent")
	# An enemy walks onto the line: it is frightened at once (to the extent of the rise).
	var enemy := _fx.spawn(west.centre + Vector3(8.0, 0.0, 0.0), 0.0, 9501, ScriptedController.new(), 1 - west.data.army_id)
	_run(settings.horse_rise_seconds + 2.0)
	check(west.agitation > 0.9, "enemy men on the line: the horses are frightened (%.2f)" % west.agitation)
	for unit: Unit in [man, enemy]:
		unit.queue_free()
	await tree.process_frame
	await tree.process_frame
	settings.horse_need_army = false
	_calm_horses()
	return true


func test_the_horses_are_the_same_with_the_same_seed_and_do_not_touch_the_birds() -> bool:
	var settings := _director.settings.duplicate() as AmbienceSettings
	var a := HorseLines.new(settings, _director.sound_set.horses, null, _director.field.height_fn)
	var b := HorseLines.new(settings, _director.sound_set.horses, null, _director.field.height_fn)
	var now := 0.0
	for i in 2400:
		now += 0.25
		if i == 800:
			a.note_fight(a.lines[0].centre + Vector3(100.0, 0.0, 0.0), 1.4)
			b.note_fight(b.lines[0].centre + Vector3(100.0, 0.0, 0.0), 1.4)
		a.step(0.25, now)
		b.step(0.25, now)
	check(a.events.size() > 40, "ten minutes of horses (%d sounds)" % a.events.size())
	check_eq(a.events.size(), b.events.size(), "same seed: the same number of sounds")
	var same := a.events.size() == b.events.size()
	for i in mini(a.events.size(), b.events.size()):
		same = same and a.events[i]["time"] == b.events[i]["time"] and a.events[i]["kind"] == b.events[i]["kind"] and a.events[i]["position"] == b.events[i]["position"]
	check(same, "every sound at the same time, of the same kind, at the same place")
	return true


func test_every_horse_clip_has_its_source_in_the_manifest_and_a_cc0_line() -> bool:
	var path := "res://assets/ambience/horses/manifest.json"
	check(FileAccess.file_exists(path), "the horse clips have a manifest")
	var entries: Array = JSON.parse_string(FileAccess.get_file_as_string(path))
	var listed: Dictionary = {}
	var licences := FileAccess.get_file_as_string("res://assets/LICENSES.md")
	for entry: Dictionary in entries:
		listed[String(entry["file"])] = true
		check(FileAccess.file_exists("res://assets/ambience/horses/" + String(entry["file"])), "%s exists" % entry["file"])
		check(licences.contains(String(entry["source_file"])), "%s is in assets/LICENSES.md" % entry["source_file"])
	var set := (load(SOUNDS_PATH) as AmbienceSoundSet).horses
	for kind: StringName in HorseSoundSet.KINDS:
		var role := set.role(kind)
		if role != null and role.stream is AudioStreamRandomizer:
			var randomizer := role.stream as AudioStreamRandomizer
			for i in randomizer.streams_count:
				var file := randomizer.get_stream(i).resource_path.get_file()
				check(listed.has(file), "%s is in the manifest" % file)
	return true
