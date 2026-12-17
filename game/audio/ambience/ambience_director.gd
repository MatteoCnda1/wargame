class_name AmbienceDirector
extends Node
## The ambience of a map (docs/TECH.md 5.12): the wind, the river, the leaves, the birds, the reverb of the place and the
## occlusion of what the relief hides. One node in the map scene, next to its terrain and its trees.
##
## Every frame (the layers glide) and several times a second (the analysis) it asks the map where the listener is: how
## exposed to the wind, how deep in the forest, how far from the river, inside a cave or not. From that it sets the target
## level of each looping layer, places the few 3D emitters of the river and of the canopy on the real map, draws the
## birds, and tunes the reverb of the buses. The wind it plays is the wind the plants show: the same WindSettings and
## the same gust (WindField), read at the listener's place and at the shaders' time.
##
## Presentation only (docs/TECH.md 5.1): it listens to the signals of the hub (`CombatAudio.noise_made`), reads the map
## and never writes to the simulation. Everything random comes from `settings.seed`.

signal birds_flushed(position: Vector3, count: int)


## One of the three emitters spread along the river: its layer, where on the river (m along it) and its level against the nearest.
class RiverEmitter extends RefCounted:
	var layer_name: StringName
	var along: float
	var side_db: float

	func _init(layer: StringName, at: float, db: float) -> void:
		layer_name = layer
		along = at
		side_db = db


const WIND_BODY: StringName = &"wind_body"
const WIND_GUST: StringName = &"wind_gust"
const WIND_HISS: StringName = &"wind_hiss"
const CANOPY: StringName = &"canopy"
const RIVER_MAIN: StringName = &"river_main"
const RIVER_BEFORE: StringName = &"river_before"
const RIVER_AFTER: StringName = &"river_after"
const RIVER_RAPIDS: StringName = &"river_rapids"
## The default settings and sounds of a map that does not give its own.
const DEFAULT_SETTINGS := "res://game/data/audio/ambience_battle_01.tres"
const DEFAULT_SOUNDS := "res://game/data/audio/ambience_sounds.tres"

@export var settings: AmbienceSettings
@export var sound_set: AmbienceSoundSet
@export var layout: MapLayout
## The node holding the TreeColliderSet of the map (its trunks give the forest) and the terrain (its height gives the exposure).
@export var tree_colliders_path: NodePath = ^"../TreeCollision"
@export var terrain_path: NodePath = ^"../Terrain3D"
@export var enabled: bool = true
## Tests and tools drive the clock themselves with advance(): `_process` then does nothing.
@export var manual: bool = false

var field: AmbienceField
var occlusion: SoundOcclusion
var noise: NoiseMemory
var chorus: BirdChorus
## Where soldiers walk (from their steps), what they disturb of the birds, and the crows that gather on the dead.
var troops: TroopField
var troop_memory: NoiseMemory
var carrion: CarrionField
## The horses behind the armies (data of the map); null when the map has none.
var horses: HorseLines
var places: AmbiencePlaces
var hub: CombatAudio
## Seconds of the ambience's own clock (what the noises and the birds are timed in).
var clock: float = 0.0

var _sources: Node3D
var _layers: Dictionary[StringName, AmbienceLayer] = {}
## Smoothed place of the 3D emitters, and their target.
var _positions: Dictionary[StringName, Vector3] = {}
var _targets: Dictionary[StringName, Vector3] = {}
## Per layer: where the occlusion is measured to, when that is not the emitter itself (a river is measured to the middle
## of its water, over the banks: the emitter sits at the edge of the water, under the top of the bank).
var _probes: Dictionary[StringName, Vector3] = {}
## Per layer: the occlusion measured, the bus level in use, when to measure again.
var _occlusion: Dictionary[StringName, float] = {}
var _levels: Dictionary[StringName, int] = {}
var _next_measure: Dictionary[StringName, float] = {}
var _rng := RandomNumberGenerator.new()
var _listener := Vector3.ZERO
var _since_analysis: float = 1.0e9
var _since_river: float = 1.0e9
var _since_prune: float = 0.0
var _since_troops: float = 0.0
var _terrain: Node
var _wind_settings: WindSettings
## What the last analysis found: used by the layers every frame, and by the tests.
var state: Dictionary[String, float] = {
	"force": 0.0, "gust": 0.0, "exposure": 0.0, "windward": 0.0, "forest": 0.0, "canopy": 0.0, "enclosure": 0.0,
	"river_distance": INF, "battle": 0.0, "wind_ear": 0.0,
}
var _battle: float = 0.0
## CPU time of advance() (microseconds) and the number of calls, for the bench.
var advance_usec: int = 0
var advance_calls: int = 0


func _ready() -> void:
	if not enabled:
		set_process(false)
		set_physics_process(false)
		return
	AmbienceBuses.ensure_layout()
	AudioMix.apply_default()
	if settings == null:
		settings = load(DEFAULT_SETTINGS) as AmbienceSettings
	if sound_set == null:
		sound_set = load(DEFAULT_SOUNDS) as AmbienceSoundSet
	if settings == null:
		push_error("AmbienceDirector: no AmbienceSettings")
		set_process(false)
		return
	_rng.seed = settings.seed + 1
	_sources = Node3D.new()
	_sources.name = "Sources"
	add_child(_sources)
	hub = CombatAudio.of(get_tree())
	var tree_set: TreeColliderSet = null
	var colliders := get_node_or_null(tree_colliders_path)
	if colliders != null:
		tree_set = colliders.get(&"data") as TreeColliderSet
	_terrain = get_node_or_null(terrain_path)
	field = AmbienceField.new(settings, layout, tree_set)
	if _terrain != null:
		field.height_fn = _terrain_height
	occlusion = SoundOcclusion.new(settings.occlusion, _sources)
	occlusion.height_fn = field.height_fn
	noise = NoiseMemory.new(settings)
	places = AmbiencePlaces.new(settings)
	chorus = BirdChorus.new(settings, sound_set, field, noise, occlusion, _sources)
	# The beds and followers take at most 8 voices; the carrion birds have their own pool out of the rest.
	chorus.reserved_cap = mini(settings.scavenger_voices, maxi(hub.budget.max_ambience_voices - 8, 0))
	chorus.voice_cap = mini(hub.budget.max_bird_voices, maxi(hub.budget.max_ambience_voices - 8 - chorus.reserved_cap, 0))
	troops = TroopField.new(settings)
	troop_memory = NoiseMemory.new(settings, settings.troop_hold, settings.troop_return)
	chorus.troops = troop_memory
	carrion = CarrionField.new(settings, sound_set, chorus, troops)
	carrion.living_near = func(position: Vector3, radius: float) -> int: return hub.count_living_near(position, radius)
	if sound_set != null and sound_set.horses != null and not settings.horse_lines.is_empty():
		horses = HorseLines.new(settings, sound_set.horses, hub, field.height_fn)
	_build_layers()
	hub.occlusion = occlusion
	hub.noise_made.connect(_on_noise)
	hub.footstep_made.connect(_on_step)
	hub.body_changed.connect(_on_body)
	var wind := get_node_or_null("/root/Wind")
	if wind != null:
		wind.settings_changed.connect(_on_wind_changed)
		_wind_settings = wind.get(&"settings") as WindSettings
	if _wind_settings == null:
		_wind_settings = load("res://game/data/environment/wind_temperate.tres") as WindSettings
	set_process(not manual)


func _exit_tree() -> void:
	if hub != null and is_instance_valid(hub):
		if hub.occlusion == occlusion:
			hub.occlusion = null
		if hub.noise_made.is_connected(_on_noise):
			hub.noise_made.disconnect(_on_noise)
		if hub.footstep_made.is_connected(_on_step):
			hub.footstep_made.disconnect(_on_step)
		if hub.body_changed.is_connected(_on_body):
			hub.body_changed.disconnect(_on_body)
	for layer: AmbienceLayer in _layers.values():
		layer.player.call(&"stop")
	# The reverb of the buses is the map's: leaving the map gives them back as they were (a menu is not a cave).
	if places != null:
		places.restore()


func _terrain_height(p: Vector2) -> float:
	var data: Object = _terrain.get(&"data")
	if data == null:
		return 0.0
	var h: float = data.call(&"get_height", Vector3(p.x, 0.0, p.y))
	return h if is_finite(h) else 0.0


func _on_wind_changed(new_settings: WindSettings) -> void:
	_wind_settings = new_settings


func _process(delta: float) -> void:
	advance(delta)


func _physics_process(_delta: float) -> void:
	if occlusion != null:
		occlusion.begin_tick()


# --- Layers -------------------------------------------------------------------------------------------

func _build_layers() -> void:
	if sound_set == null:
		return
	_add_bed(WIND_BODY, sound_set.wind_body, sound_set.wind_body_trim_db)
	_add_bed(WIND_GUST, sound_set.wind_gust, sound_set.wind_gust_trim_db)
	_add_bed(WIND_HISS, sound_set.wind_hiss, sound_set.wind_hiss_trim_db)
	_add_source(CANOPY, sound_set.canopy, sound_set.canopy_trim_db)
	if field.river != null and field.river.is_valid():
		_add_source(RIVER_MAIN, sound_set.river_calm, sound_set.river_calm_trim_db)
		_add_source(RIVER_BEFORE, sound_set.river_calm, sound_set.river_calm_trim_db)
		_add_source(RIVER_AFTER, sound_set.river_calm, sound_set.river_calm_trim_db)
		_add_source(RIVER_RAPIDS, sound_set.river_rapids, sound_set.river_rapids_trim_db)


func _loop(stream: AudioStream) -> AudioStream:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		if (stream as AudioStreamWAV).loop_end <= 0:
			(stream as AudioStreamWAV).loop_end = int((stream as AudioStreamWAV).get_length() * (stream as AudioStreamWAV).mix_rate)
	return stream


func _add_bed(layer_name: StringName, stream: AudioStream, trim_db: float) -> void:
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.name = String(layer_name).capitalize().replace(" ", "")
	player.stream = _loop(stream)
	player.bus = AmbienceBuses.AMBIENT
	player.volume_db = -80.0
	add_child(player)
	_layers[layer_name] = AmbienceLayer.new(layer_name, player, trim_db)


func _add_source(layer_name: StringName, stream: AudioStream, trim_db: float) -> void:
	if stream == null:
		return
	var player := AudioStreamPlayer3D.new()
	player.name = String(layer_name).capitalize().replace(" ", "")
	player.stream = _loop(stream)
	player.bus = AmbienceBuses.AMBIENT
	player.volume_db = -80.0
	# The level is computed here (a river is a line, not a point): the engine only pans the sound.
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	player.max_polyphony = 1
	_sources.add_child(player)
	_layers[layer_name] = AmbienceLayer.new(layer_name, player, trim_db)
	_levels[layer_name] = AmbienceBuses.Level.CLEAR
	_occlusion[layer_name] = 0.0
	_next_measure[layer_name] = float(_layers.size()) * settings.occlusion.refresh / float(maxi(settings.occlusion.stagger_slots, 1))
	_positions[layer_name] = Vector3.ZERO
	_targets[layer_name] = Vector3.ZERO


func layer(layer_name: StringName) -> AmbienceLayer:
	return _layers.get(layer_name)


func layer_names() -> Array[StringName]:
	var names: Array[StringName] = []
	names.assign(_layers.keys())
	return names


## Level (dB) a layer is heading for (what the tests and the debug display read).
func target_db(layer_name: StringName) -> float:
	var l := layer(layer_name)
	return l.target_db if l != null else -80.0


# --- Update ---------------------------------------------------------------------------------------------

## One step of the ambience. `_process` calls it with the frame's delta; tests and tools call it themselves.
func advance(delta: float) -> void:
	if settings == null or field == null:
		return
	var started := Time.get_ticks_usec()
	clock += delta
	_listener = hub.listener_position() if hub != null else Vector3.ZERO
	_since_analysis += delta
	if _since_analysis >= 1.0 / maxf(settings.analysis_hz, 0.1):
		_since_analysis = 0.0
		_analyse()
	_battle = maxf(_battle - settings.battle_decay * delta, 0.0)
	_since_river += delta
	_update_river(delta)
	_update_canopy(delta)
	_update_occlusion()
	for layer_name: StringName in _layers:
		var l := _layers[layer_name]
		l.step(delta, settings.layer_rate_db, _rng.randf() * settings.layer_start_offset_max if not l.is_playing() and l.target_db > AmbienceLayer.SILENT_DB else 0.0)
		if _positions.has(layer_name):
			# The emitters glide to their new place: no jump (and so no click) when the nearest bank changes.
			var current: Vector3 = _positions[layer_name]
			# A cut of the camera (a teleport, a new view): the emitter jumps to its place instead of gliding over hundreds of metres.
			var goal: Vector3 = _targets[layer_name]
			if current == Vector3.ZERO or current.distance_to(goal) > settings.emitter_jump_distance:
				current = goal
			else:
				current = current.move_toward(goal, settings.river_glide_speed * delta)
			_positions[layer_name] = current
			(l.player as Node3D).global_position = current
	_since_prune += delta
	if noise != null and _since_prune >= settings.noise_prune_seconds:
		_since_prune = 0.0
		noise.prune(clock)
	if places != null:
		places.step(delta)
	_since_troops += delta
	if troops != null and _since_troops >= settings.troop_report_seconds:
		_since_troops = 0.0
		_report_troops()
	if carrion != null:
		carrion.step(clock, _listener)
	if horses != null:
		horses.step(delta, clock)
	if chorus != null:
		var activity := (1.0 - float(state["enclosure"])) * (1.0 - clampf(float(state["battle"]), 0.0, 1.0))
		chorus.step(delta, clock, _listener, activity, float(state["wind_ear"]))
	advance_usec += Time.get_ticks_usec() - started
	advance_calls += 1


func _wind_time() -> float:
	var wind := get_node_or_null("/root/Wind")
	if wind != null and wind.get(&"shader_time") != null:
		return float(wind.get(&"shader_time"))
	return clock


func _analyse() -> void:
	var p := Vector2(_listener.x, _listener.z)
	var wind := _wind_settings
	var gust := WindField.gust(wind, p, _wind_time()) if wind != null else 0.0
	var force := clampf(wind.strength + wind.gust_strength * gust, 0.0, 1.0) if wind != null else 0.0
	var exposure := field.exposure(p)
	var forest := field.forest_density(p)
	var enclosure := field.enclosure(_listener)
	# The wind at the ear: stronger on a height, weaker in a hollow, much weaker under the trees.
	# Under a hill (a cave) the exposure of the hill's top does not reach the ear, and only a draught is left.
	var exposed := 1.0 + (settings.wind_exposure_gain if exposure > 0.0 else settings.wind_hollow_gain) * exposure * (1.0 - enclosure)
	# Which side of the height: the face the wind hits is stronger, its lee is sheltered.
	var windward := field.windward(p, wind.direction()) if wind != null else 0.0
	exposed *= 1.0 + (settings.wind_windward_gain if windward > 0.0 else settings.wind_lee_shelter) * windward * (1.0 - enclosure)
	# Not clamped to 1: a ridge in a gale is louder than the plain in the same gale (the level takes a soft headroom, below).
	var ear := maxf(force * exposed * (1.0 - settings.wind_forest_shelter * forest) * lerpf(1.0, settings.wind_enclosed_share, enclosure), 0.0)
	state["force"] = force
	state["gust"] = gust
	state["exposure"] = exposure
	state["forest"] = forest
	state["canopy"] = field.canopy_presence(p)
	state["enclosure"] = enclosure
	state["wind_ear"] = ear
	state["windward"] = windward
	state["battle"] = _battle
	var river_distance := INF
	if field.river != null and field.river.is_valid():
		river_distance = field.river.nearest(p).distance
	state["river_distance"] = river_distance
	if places != null:
		places.set_target(places.target_for(field, _listener))
	_set_wind_targets(ear, gust, force, enclosure)
	var global_db := settings.battle_duck_db * _battle + settings.enclosed_db * enclosure
	state["global_db"] = global_db


func _amplitude_db(amplitude: float) -> float:
	return linear_to_db(maxf(amplitude, 0.00001))


func _set_wind_targets(ear: float, gust: float, force: float, enclosure: float) -> void:
	var global_db := settings.battle_duck_db * _battle + settings.enclosed_db * enclosure
	var silent := settings.wind_silent_force
	var a := pow(maxf((ear - silent) / maxf(1.0 - silent, 0.01), 0.0), settings.wind_curve)
	_set_target(WIND_BODY, settings.wind_body_db + _wind_db(a) + global_db)
	# The gust swells with the gust that crosses the plants, and with the force (a gale whistles more).
	var gust_amp := clampf(gust, 0.0, 1.0) * pow(a, settings.wind_gust_exponent) if a > 0.0 else 0.0
	_set_target(WIND_GUST, settings.wind_gust_db + _wind_db(gust_amp) + global_db)
	var gust_layer := layer(WIND_GUST)
	if gust_layer != null:
		gust_layer.pitch = lerpf(settings.wind_gust_pitch.x, settings.wind_gust_pitch.y, clampf(ear, 0.0, 1.0))
	var flutter := _wind_settings.flutter if _wind_settings != null else 0.5
	_set_target(WIND_HISS, settings.wind_hiss_db + _wind_db(pow(a, settings.wind_curve * settings.wind_hiss_curve_scale) * flutter * settings.wind_hiss_flutter_gain) + global_db)


## Level (dB) of a wind amplitude: as it is up to the reference (1), and above it a soft limit toward `wind_headroom_db`
## (tanh) instead of a wall: the louder wind of a ridge in a gale stays louder than the plain's.
func _wind_db(amplitude: float) -> float:
	var db := _amplitude_db(amplitude)
	if db > 0.0 and settings.wind_headroom_db > 0.0:
		return settings.wind_headroom_db * tanh(db / settings.wind_headroom_db)
	return db


func _set_target(layer_name: StringName, db: float) -> void:
	var l: AmbienceLayer = _layers.get(layer_name)
	if l != null:
		l.target_db = db


func _update_canopy(_delta: float) -> void:
	var l := layer(CANOPY)
	if l == null:
		return
	var p := Vector2(_listener.x, _listener.z)
	var presence := float(state["canopy"])
	# Leaves hear the free wind of the canopy, not the shelter of the ground, and rustle a little in calm air.
	var free := clampf(float(state["force"]) * (1.0 + settings.canopy_exposure_gain * maxf(float(state["exposure"]), 0.0)), 0.0, 1.0)
	var drive := lerpf(settings.canopy_floor_force, 1.0, free)
	var amp := presence * pow(drive, settings.canopy_curve)
	var global_db := settings.battle_duck_db * _battle + settings.enclosed_db * float(state["enclosure"])
	l.target_db = settings.canopy_db + _amplitude_db(amp) + global_db - _occlusion_db(CANOPY)
	# The emitter: toward the dense forest, never closer than canopy_min_distance, at the listener when inside it.
	var around := field.forest_around(p, settings.canopy_search_radius)
	var inside := clampf(float(state["forest"]) * settings.canopy_inside_gain, 0.0, 1.0)
	if around.weight <= 0.0:
		return
	var centre := around.centre
	var direction := (centre - p).normalized() if centre.distance_to(p) > 0.5 else Vector2(0.0, -1.0)
	var distance := lerpf(maxf(around.nearest, settings.canopy_min_distance), settings.canopy_min_distance, inside)
	_targets[CANOPY] = Vector3(p.x + direction.x * distance, _listener.y + settings.canopy_height, p.y + direction.y * distance)
	# Farther canopy is also duller and quieter than its blur says: a few extra dB per doubling.
	var d_ref := settings.canopy_min_distance
	l.target_db -= settings.canopy_distance_db_per_doubling * log(maxf(distance / d_ref, 1.0)) / log(2.0) * (1.0 - inside)
	_apply_occlusion_bus(CANOPY, l)


func _occlusion_db(layer_name: StringName) -> float:
	return -AmbienceBuses.attenuation_db(float(_occlusion.get(layer_name, 0.0)), settings.occlusion)


## Gain (dB) of a point source at `distance` from the listener, `reference` being the distance of its nominal level.
func line_source_db(base_db: float, distance: float) -> float:
	var d := maxf(distance, 0.01)
	var falloff := settings.river_db_per_doubling * log(maxf(d / settings.river_ref_distance, 1.0)) / log(2.0)
	var air := settings.river_air_db_per_100m * d / 100.0
	if d >= settings.river_max_distance:
		return -80.0
	return base_db - falloff - air


func _update_river(_delta: float) -> void:
	if field.river == null or not field.river.is_valid() or not _layers.has(RIVER_MAIN):
		return
	if _since_river < 1.0 / maxf(settings.river_update_hz, 0.5):
		return
	_since_river = 0.0
	var river := field.river
	var p := Vector2(_listener.x, _listener.z)
	var near := river.nearest(p)
	var along := near.along
	var half_width := river.river.width * 0.5
	var global_db := settings.battle_duck_db * _battle + settings.enclosed_db * float(state["enclosure"])
	var flow_db := lerpf(settings.river_flow_db.x, settings.river_flow_db.y, settings.river_flow)
	var emitters: Array[RiverEmitter] = [
		RiverEmitter.new(RIVER_MAIN, along, 0.0),
		RiverEmitter.new(RIVER_BEFORE, along - settings.river_spread, settings.river_side_db),
		RiverEmitter.new(RIVER_AFTER, along + settings.river_spread, settings.river_side_db),
	]
	for entry in emitters:
		var layer_name := entry.layer_name
		var at := clampf(entry.along, 0.0, river.length)
		var l := layer(layer_name)
		var centre := river.point_at(at)
		var turb := river.turbulence_at(at, settings.river_rapids_depth, settings.river_calm_depth)
		_targets[layer_name] = _bank_point(p, centre, half_width, river.river.water_level + settings.river_emitter_height)
		_probes[layer_name] = Vector3(centre.x, river.river.water_level + settings.river_probe_height, centre.y)
		var d := (Vector2(_targets[layer_name].x, _targets[layer_name].z)).distance_to(p)
		# The deep part is the calm flow; where the water is shallow the calm layer gives way to the white water.
		var db := line_source_db(settings.river_calm_db + entry.side_db + flow_db, d) + _amplitude_db(1.0 - settings.river_calm_turbulence_loss * turb) \
				+ global_db - _occlusion_db(layer_name)
		l.target_db = db
		l.pitch = lerpf(settings.river_pitch.x, settings.river_pitch.y, turb)
		_apply_occlusion_bus(layer_name, l)
	# Rapids: the nearest ford (or other shallow run), as loud as the water is shallow.
	var rapids := layer(RIVER_RAPIDS)
	var best_distance := INF
	var best_at := 0.0
	var best_turb := 0.0
	var best_target := Vector3.ZERO
	var best_probe := Vector3.ZERO
	for k in river.ford_along.size():
		var at := river.ford_along[k]
		var centre := river.point_at(at)
		var turb := river.turbulence_at(at, settings.river_rapids_depth, settings.river_calm_depth)
		var target := _bank_point(p, centre, half_width, river.river.water_level + settings.river_emitter_height)
		var d := Vector2(target.x, target.z).distance_to(p)
		if d < best_distance:
			best_probe = Vector3(centre.x, river.river.water_level + settings.river_probe_height, centre.y)
			best_distance = d
			best_at = at
			best_turb = turb
			best_target = target
	if rapids == null:
		return
	if best_distance < INF:
		_targets[RIVER_RAPIDS] = best_target
		_probes[RIVER_RAPIDS] = best_probe
		rapids.target_db = line_source_db(settings.river_rapids_db + flow_db, best_distance) + _amplitude_db(best_turb) \
				+ global_db - _occlusion_db(RIVER_RAPIDS)
		rapids.pitch = lerpf(settings.river_rapids_pitch.x, settings.river_rapids_pitch.y, settings.river_flow)
		_apply_occlusion_bus(RIVER_RAPIDS, rapids)
	else:
		rapids.target_db = -80.0


## The point of the water nearest the listener on the line from the river's centre to him: a river is heard from its bank.
func _bank_point(listener_xz: Vector2, centre: Vector2, half_width: float, height: float) -> Vector3:
	var to_listener := listener_xz - centre
	var distance := to_listener.length()
	var point := centre
	if distance > 0.01:
		point = centre + to_listener / distance * minf(half_width, distance)
	return Vector3(point.x, height, point.y)


## Re-measures the occlusion of the 3D layers, a few at a time (the service has a budget per tick).
func _update_occlusion() -> void:
	if occlusion == null:
		return
	for layer_name: StringName in _occlusion:
		if clock < float(_next_measure[layer_name]):
			continue
		var l := _layers[layer_name]
		if not l.is_audible() and l.target_db <= AmbienceLayer.SILENT_DB:
			_next_measure[layer_name] = clock + settings.occlusion.refresh
			continue
		var position: Vector3 = _probes.get(layer_name, _positions[layer_name])
		var value := 0.0
		if _listener.distance_to(position) >= settings.occlusion.min_distance:
			value = occlusion.measure(_listener, position)
			if value < 0.0:
				continue
		_occlusion[layer_name] = value
		_next_measure[layer_name] = clock + settings.occlusion.refresh


func _apply_occlusion_bus(layer_name: StringName, l: AmbienceLayer) -> void:
	var level := AmbienceBuses.level_for(float(_occlusion.get(layer_name, 0.0)), int(_levels.get(layer_name, 0)), settings.occlusion)
	_levels[layer_name] = level
	l.set_bus(AmbienceBuses.bus_for(AmbienceBuses.AMBIENT, level))


# --- Noise of the fight ---------------------------------------------------------------------------------

## Loudness (0..1.5) of a kind of noise of the fight. A kind this function does not know is 0: it makes no disturbance (it used to
## count as a blade hit, so that a new kind silently silenced the birds as a hit does).
func loudness_of(kind: int) -> float:
	match kind:
		CombatAudio.NoiseKind.HIT:
			return settings.loudness_hit
		CombatAudio.NoiseKind.HEAVY:
			return settings.loudness_heavy
		CombatAudio.NoiseKind.DEATH:
			return settings.loudness_death
		CombatAudio.NoiseKind.SHOT:
			return settings.loudness_shot
		CombatAudio.NoiseKind.CLASH:
			return settings.loudness_clash
	return 0.0


func _on_noise(position: Vector3, kind: int) -> void:
	var loudness := loudness_of(kind)
	if loudness <= 0.0:
		return
	make_noise(position, loudness)
	if carrion != null:
		carrion.note_fight(position, clock)
	if horses != null:
		horses.note_fight(position, loudness)


## A footstep of a soldier: only counted (where men walk, how fast); the birds react when the troop is big enough.
func _on_step(position: Vector3, running: bool, crouching: bool) -> void:
	if troops != null:
		troops.add_step(position, clock, running, crouching)


## A body lies or is gone: the carrion birds gather on the dead.
func _on_body(id: int, position: Vector3, present: bool) -> void:
	if carrion == null:
		return
	if present:
		carrion.add_body(id, position, clock)
	else:
		carrion.remove_body(id, clock)


## The troops found in the steps silence and scare the birds around them. No duck of the ambience (it is not a battle).
func _report_troops() -> void:
	for cluster in troops.clusters(clock):
		# The birds are told first (they rise if the place was calm), then the place is remembered as disturbed.
		var placed := chorus.troop_passes(cluster.centre, cluster.radius, cluster.soldiers, clock, _listener)
		troop_memory.add(cluster.centre, cluster.radius / maxf(settings.noise_radius, 1.0), clock)
		if placed > 0:
			birds_flushed.emit(cluster.centre, placed)


## A noise of the given loudness (0..1.5) at a position: the birds near it fall silent and may take off, and a fight
## close to the listener lowers the ambience. Public for the tests and for later systems (a horn, a collapse).
func make_noise(position: Vector3, loudness: float) -> void:
	if settings == null or chorus == null:
		return
	var flushed := chorus.noise_made(position, loudness, clock, _listener)
	noise.add(position, loudness, clock)
	if flushed > 0:
		birds_flushed.emit(position, flushed)
	if position.distance_to(_listener) <= settings.battle_radius:
		_battle = clampf(_battle + settings.battle_gain * loudness, 0.0, 1.0)


## A snapshot for a debug display and the tests.
func snapshot() -> Dictionary[StringName, Dictionary]:
	var out: Dictionary[StringName, Dictionary] = {}
	for layer_name: StringName in _layers:
		var l := _layers[layer_name]
		out[layer_name] = {"target_db": l.target_db, "db": l.current_db, "playing": l.is_playing(), "bus": String(l.player.get(&"bus"))}
		if _positions.has(layer_name):
			out[layer_name]["position"] = _positions[layer_name]
	return out
