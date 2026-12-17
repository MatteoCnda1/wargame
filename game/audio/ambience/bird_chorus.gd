class_name BirdChorus
extends RefCounted
## The birds of the ambience: single calls placed in 3D around the listener, drawn with a seed.
##
## A call happens at the pace of a Poisson process (`bird_calls_per_minute`, fewer in a gale, none in a cave). Where: a few
## candidate places on a ring around the listener, the habitat picks one (forest edges are the liveliest, open ground the
## quietest); the species suits the habitat there. A place near a recent noise of the fight is silent (NoiseMemory), and
## comes back slowly. A pool of AudioStreamPlayer3D bounds the voices.
##
## Reproducible: every random choice comes from one RandomNumberGenerator seeded with `settings.seed`, and the time is the
## `now` the caller gives (not the wall clock), so the same seed, listener and noises give the same calls. The log of the
## calls (`calls`) is what the tests compare.
## Presentation only: it reads the map and the noises, it never touches the simulation.

signal called(species: BirdSpecies, position: Vector3, volume_db: float)

var settings: AmbienceSettings
var sound_set: AmbienceSoundSet
var field: AmbienceField
var noise: NoiseMemory
var occlusion: SoundOcclusion
var rng := RandomNumberGenerator.new()

## Every call started: {time, species, position, db, bus}.
var calls: Array[Dictionary] = []
var max_logged: int = 512
## Players the pool may hold (AudioBudget.max_bird_voices): the cap of simultaneous calls.
var voice_cap: int = 6

var _parent: Node
var _players: Array[AudioStreamPlayer3D] = []
## When (on the director's clock) each player is done with its clip. The pool frees a player by this clock, not by the
## audio engine's, so that the calls do not depend on the real time the sound takes (and a test can run ten minutes at once).
var _busy_until: Dictionary[AudioStreamPlayer3D, float] = {}
var _next_call: float = 0.0
var _clock: float = 0.0
var _song: Array[BirdSpecies] = []
var _alarm: Array[BirdSpecies] = []
var _flushes: Array[Dictionary] = []
var _last_flush: float = -1.0e9
var _total_weight: float = 0.0


func _init(ambience: AmbienceSettings, sounds: AmbienceSoundSet, map_field: AmbienceField, memory: NoiseMemory, rays: SoundOcclusion, parent: Node) -> void:
	settings = ambience
	sound_set = sounds
	field = map_field
	noise = memory
	occlusion = rays
	_parent = parent
	rng.seed = settings.seed
	_song = sound_set.song_species() if sound_set != null else ([] as Array[BirdSpecies])
	_alarm = sound_set.alarm_species() if sound_set != null else ([] as Array[BirdSpecies])
	_next_call = _draw_interval(1.0)


func playing_count() -> int:
	var count := 0
	for player in _players:
		if player.playing:
			count += 1
	return count


func player_count() -> int:
	return _players.size()


## Silences the birds within `radius` of a loud noise (they fall silent, frightened).
func silence_near(position: Vector3, radius: float) -> void:
	for player in _players:
		if player.playing and player.global_position.distance_to(position) <= radius:
			player.stop()


## Advances by `delta` seconds, at `now` on the director's clock. `activity` (0..1) is what the place allows: a cave,
## a gale or a fight nearby lower it. Returns the number of calls started in this step.
func step(delta: float, now: float, listener: Vector3, activity: float, wind_force: float) -> int:
	_clock = now
	var started := 0
	var rate_scale := activity * lerpf(1.0, settings.bird_wind_quiet, clampf(wind_force * wind_force, 0.0, 1.0))
	_next_call -= delta
	if _next_call <= 0.0:
		if _song.size() > 0 and rate_scale > 0.001 and _try_call(listener):
			started += 1
		_next_call = _draw_interval(maxf(rate_scale, 0.05))
	started += _step_flushes(now, listener)
	return started


func _draw_interval(rate_scale: float) -> float:
	var mean := 60.0 / maxf(settings.bird_calls_per_minute, 0.01) / maxf(rate_scale, 0.01)
	return -log(maxf(rng.randf(), 0.0001)) * mean


## Habitat weight (0..1) of a place for the song of birds, and the share of each habitat: open, edge, forest, river.
func habitat(p: Vector2) -> Vector4:
	var under := field.forest_density(p)
	var open := 1.0 - smoothstep(settings.habitat_open_fade.x, settings.habitat_open_fade.y, under)
	var edge := maxf(0.0, 1.0 - absf(under - settings.habitat_edge_centre) / maxf(settings.habitat_edge_width, 0.01))
	var forest := smoothstep(settings.habitat_forest_rise.x, settings.habitat_forest_rise.y, under)
	var river := 0.0
	if field.river != null and field.river.is_valid():
		river = 1.0 - smoothstep(settings.habitat_river_fade.x, settings.habitat_river_fade.y, field.river.nearest(p).distance)
	return Vector4(open, edge, forest, river)


func _habitat_weight(h: Vector4) -> float:
	return clampf(h.x * settings.bird_open_weight + h.y * settings.bird_edge_weight + h.z * settings.bird_forest_weight + h.w * settings.bird_river_weight, 0.0, 1.0)


## The candidate places of a call are always drawn (the same number of random values whatever happens next).
func _try_call(listener: Vector3) -> bool:
	var best := Vector3.ZERO
	var best_weight := -1.0
	var best_h := Vector4.ZERO
	var total := 0.0
	var candidates: Array[Vector3] = []
	var weights: Array[float] = []
	var habitats: Array[Vector4] = []
	for i in settings.bird_candidates:
		var angle := rng.randf() * TAU
		var radius := lerpf(settings.bird_min_distance, settings.bird_max_distance, sqrt(rng.randf()))
		var p := Vector2(listener.x, listener.z) + Vector2(cos(angle), sin(angle)) * radius
		var h := habitat(p)
		var ground := float(field.height_fn.call(p))
		var place := Vector3(p.x, ground, p.y)
		var w := _habitat_weight(h) * pow(1.0 - noise.disturbance(place, _clock), 2.0)
		candidates.append(place)
		weights.append(w)
		habitats.append(h)
		total += w
	var pick := rng.randf() * maxf(total, 0.0001)
	var accept := rng.randf()
	var species_draw := rng.randf()
	var variant_draw := rng.randf()
	var pitch_draw := rng.randf()
	var db_draw := rng.randf()
	var height_draw := rng.randf()
	if total <= 0.02:
		return false
	var acc := 0.0
	for i in candidates.size():
		acc += weights[i]
		if pick <= acc:
			best = candidates[i]
			best_weight = weights[i]
			best_h = habitats[i]
			break
	if best_weight < 0.0 or accept > minf(1.0, best_weight * settings.bird_accept_gain):
		return false
	var species := _pick_species(_song, best_h, species_draw)
	if species == null:
		return false
	var place := best + Vector3(0.0, lerpf(species.height_range.x, species.height_range.y, height_draw), 0.0)
	return _play(species, place, listener, variant_draw, pitch_draw, db_draw, 0.0)


func _pick_species(list: Array[BirdSpecies], h: Vector4, draw: float) -> BirdSpecies:
	var total := 0.0
	var scores: Array[float] = []
	for species in list:
		var fit := species.affinity.x * h.x + species.affinity.y * h.y + species.affinity.z * h.z + species.affinity.w * h.w
		var score := maxf(fit, 0.02) * species.weight
		scores.append(score)
		total += score
	var pick := draw * total
	var acc := 0.0
	for i in list.size():
		acc += scores[i]
		if pick <= acc:
			return list[i]
	return list[list.size() - 1] if not list.is_empty() else null


## Starts one call. `delay` (s) is used by the take-off cues, which do not play at once.
func _play(species: BirdSpecies, place: Vector3, listener: Vector3, variant_draw: float, pitch_draw: float, db_draw: float, extra_db: float) -> bool:
	var distance := listener.distance_to(place)
	if distance > species.max_distance or species.calls.is_empty():
		return false
	var player := _free_player()
	if player == null:
		return false
	var index := mini(int(variant_draw * species.calls.size()), species.calls.size() - 1)
	var occ := 0.0
	if occlusion != null and distance >= settings.occlusion.min_distance:
		occ = maxf(occlusion.measure(listener, place), 0.0)
	var level := AmbienceBuses.level_for(occ, AmbienceBuses.Level.CLEAR, settings.occlusion)
	var db := species.volume_db + extra_db + lerpf(settings.bird_level_jitter_db.x, settings.bird_level_jitter_db.y, db_draw) + AmbienceBuses.attenuation_db(occ, settings.occlusion)
	player.stream = species.calls[index]
	player.bus = AmbienceBuses.bus_for(AmbienceBuses.AMBIENT, level)
	player.volume_db = db
	player.pitch_scale = lerpf(species.pitch_range.x, species.pitch_range.y, pitch_draw)
	player.unit_size = species.unit_size
	player.max_distance = species.max_distance
	player.global_position = place
	player.play()
	_busy_until[player] = _clock + player.stream.get_length() / maxf(player.pitch_scale, 0.1)
	if calls.size() < max_logged:
		calls.append({"time": _clock, "species": species.species_name, "position": place, "db": db, "bus": player.bus, "variant": index})
	called.emit(species, place, db)
	return true


func _free_player() -> AudioStreamPlayer3D:
	for player in _players:
		if not player.playing:
			return player
		if _clock >= float(_busy_until.get(player, 0.0)):
			player.stop()
			return player
	if _players.size() < voice_cap:
		var player := AudioStreamPlayer3D.new()
		player.name = "Bird%d" % _players.size()
		player.max_polyphony = 1
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player.attenuation_filter_cutoff_hz = settings.bird_air_cutoff_hz
		player.attenuation_filter_db = settings.bird_air_db
		_parent.add_child(player)
		_players.append(player)
		return player
	return null


# --- Take-off -----------------------------------------------------------------------------------------

## A loud noise at `position`: birds near it are silent from now on. If the place was calm and the noise loud, the
## birds take off: a clatter of wings and alarm calls, close to the noise. Returns the number of birds placed in the take-off
## (0 when no tree or bush is near enough for any to rise: no flurry, no cooldown spent).
func noise_made(position: Vector3, loudness: float, now: float, listener: Vector3) -> int:
	var was_calm := noise.disturbance(position, now) < settings.flush_calm_disturbance
	silence_near(position, settings.noise_radius * loudness * settings.silence_share)
	if loudness < settings.flush_min_loudness or not was_calm:
		return 0
	if listener.distance_to(position) > settings.flush_listener_range:
		return 0
	if now - _last_flush < settings.flush_cooldown:
		return 0
	var planned := settings.flush_calls.x + rng.randi() % (settings.flush_calls.y - settings.flush_calls.x + 1)
	var scheduled := 0
	for i in planned:
		# A bird rises from a tree or a bush: a few places are tried, the first with something to rise from is taken. The same
		# number of values is drawn whatever is found (the later draws of the chorus do not depend on the map).
		var place := Vector3.ZERO
		var found := false
		for attempt in settings.flush_attempts:
			var angle := rng.randf() * TAU
			var radius := rng.randf_range(settings.flush_ring.x, settings.flush_ring.y)
			if found:
				continue
			var p := Vector2(position.x, position.z) + Vector2(cos(angle), sin(angle)) * radius
			var h := habitat(p)
			if h.y + h.z + h.w >= settings.flush_min_cover:
				place = Vector3(p.x, float(field.height_fn.call(p)), p.y)
				found = true
		var delay := rng.randf_range(0.0, settings.flush_delay_max)
		var height := rng.randf_range(settings.flush_height.x, settings.flush_height.y)
		var draw := rng.randf()
		var pitch := rng.randf()
		if not found:
			continue
		_flushes.append({"at": now + delay + settings.flush_stagger * float(i), "place": place + Vector3(0.0, height, 0.0), "draw": draw, "pitch": pitch})
		scheduled += 1
	# Only a take-off that really happened (a place with a tree or a bush to rise from) starts the cooldown and is reported.
	if scheduled > 0:
		_last_flush = now
	return scheduled


func _step_flushes(now: float, listener: Vector3) -> int:
	var started := 0
	for i in range(_flushes.size() - 1, -1, -1):
		var flush := _flushes[i]
		if now < float(flush["at"]):
			continue
		_flushes.remove_at(i)
		var place: Vector3 = flush["place"]
		if sound_set != null and not sound_set.wing_clatter.is_empty() and listener.distance_to(place) <= settings.flush_audible_range:
			var player := _free_player()
			if player != null:
				var index := mini(int(float(flush["draw"]) * sound_set.wing_clatter.size()), sound_set.wing_clatter.size() - 1)
				player.stream = sound_set.wing_clatter[index]
				player.bus = AmbienceBuses.AMBIENT
				player.volume_db = sound_set.wing_clatter_db
				player.pitch_scale = lerpf(settings.wing_pitch.x, settings.wing_pitch.y, float(flush["pitch"]))
				player.unit_size = settings.wing_unit_size
				player.max_distance = settings.wing_max_distance
				player.global_position = place
				player.play()
				_busy_until[player] = _clock + player.stream.get_length() / maxf(player.pitch_scale, 0.1)
				started += 1
		if not _alarm.is_empty():
			var species := _alarm[mini(int(float(flush["pitch"]) * _alarm.size()), _alarm.size() - 1)]
			if _play(species, place + Vector3(0.0, settings.flush_alarm_lift, 0.0), listener, float(flush["draw"]), float(flush["pitch"]), float(flush["draw"]), 0.0):
				started += 1
	return started


func pending_flushes() -> int:
	return _flushes.size()


func stop_all() -> void:
	for player in _players:
		player.stop()
