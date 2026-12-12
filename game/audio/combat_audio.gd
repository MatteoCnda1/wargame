class_name CombatAudio
extends Node
## Shared sound budget of the battlefield (one per SceneTree, created on first use).
##
## UnitAudio nodes ask it to play a SoundRole at a position. It answers with a bounded pool of
## AudioStreamPlayer3D, reused instead of one player per sound:
##  - a sound farther than the role's max_distance from the listener is dropped before anything is allocated;
##  - each SoundRole.Category has a cap of simultaneous sounds (AudioBudget.max_voices);
##  - when a pool is full, the new sound steals the playing sound of lowest priority, or is dropped
##    if it is the least important (priority = role priority + local player bonus - distance penalty).
## It also ducks the Ambient and Music buses when something hits hard near the listener.
## Presentation only: it never writes to the simulation (docs/TECH.md 5.1 and 5.2).

const BUS_MASTER: StringName = &"Master"
const BUS_SFX: StringName = &"SFX"
const BUS_VOICE: StringName = &"Voice"
const BUS_AMBIENT: StringName = &"Ambient"
const BUS_MUSIC: StringName = &"Music"
const BUS_UI: StringName = &"UI"
const NODE_NAME: StringName = &"CombatAudioHub"
const BUS_LAYOUT: String = "res://default_bus_layout.tres"
const DEFAULT_BUDGET: String = "res://game/data/audio/audio_budget.tres"

@export var budget: AudioBudget
## Emitted for every sound actually started (tests and debug overlays listen to it).
signal played(role: SoundRole, position: Vector3, volume_db: float, pitch: float, local: bool)

## Tests and tools without a camera set the listener here; the current Camera3D wins otherwise.
var listener_override: Variant = null:
	set(value):
		listener_override = value
		_listener_frame = -1

## Per category: requests, played, dropped (too far), dropped (priority), stolen.
var stats: Array[Dictionary] = []
## Total CPU time spent inside request() (microseconds), for the bench.
var request_usec: int = 0
var request_count: int = 0

var _pools: Array[Array] = []
var _scores: Dictionary = {}
var _listener_frame: int = -1
var _listener_pos: Vector3 = Vector3.ZERO
var _duck_buses: Array[AudioEffectAmplify] = []
var _duck_db: float = 0.0
var _duck_target: float = 0.0
var _duck_hold_left: float = 0.0


## The hub of this tree, created (and added to the root, deferred) when missing.
static func of(tree: SceneTree) -> CombatAudio:
	if tree.root.has_meta(&"combat_audio_hub"):
		var existing: Variant = tree.root.get_meta(&"combat_audio_hub")
		if is_instance_valid(existing):
			return existing as CombatAudio
	var hub := CombatAudio.new()
	hub.name = NODE_NAME
	# The meta makes every caller of this frame share the hub, before the deferred add happens.
	tree.root.set_meta(&"combat_audio_hub", hub)
	tree.root.add_child.call_deferred(hub)
	return hub


func _init() -> void:
	budget = load(DEFAULT_BUDGET) as AudioBudget
	for i: int in SoundRole.Category.size():
		_pools.append([])
		stats.append({"requests": 0, "played": 0, "too_far": 0, "dropped": 0, "stolen": 0})


func _ready() -> void:
	if AudioServer.get_bus_index(BUS_SFX) == -1:
		# `--script` runs do not load the project's default layout.
		AudioServer.set_bus_layout(load(BUS_LAYOUT) as AudioBusLayout)
	for bus: StringName in [BUS_AMBIENT, BUS_MUSIC]:
		var index := AudioServer.get_bus_index(bus)
		if index == -1:
			continue
		for effect_index: int in AudioServer.get_bus_effect_count(index):
			var amplify := AudioServer.get_bus_effect(index, effect_index) as AudioEffectAmplify
			if amplify != null:
				_duck_buses.append(amplify)
				break
	set_process(false)


func listener_position() -> Vector3:
	var frame := Engine.get_process_frames()
	if frame != _listener_frame:
		_listener_frame = frame
		var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
		if camera != null:
			_listener_pos = camera.global_position
		elif listener_override != null:
			_listener_pos = listener_override as Vector3
		else:
			_listener_pos = Vector3.ZERO
	return _listener_pos


## Forces the next listener_position() to be read again (tests that move the camera within a frame).
func refresh_listener() -> void:
	_listener_frame = -1


## Silences every player (tests, scene changes).
func stop_all() -> void:
	for pool: Array in _pools:
		for player: AudioStreamPlayer3D in pool:
			player.stop()
	_scores.clear()


## Sounds currently playing in a category.
func active_count(category: int) -> int:
	var count := 0
	for player: AudioStreamPlayer3D in _pools[category]:
		if player.playing:
			count += 1
	return count


func pool_size(category: int) -> int:
	return _pools[category].size()


func total_players() -> int:
	var total := 0
	for pool: Array in _pools:
		total += pool.size()
	return total


func cap(category: int) -> int:
	return budget.max_voices[category] if category < budget.max_voices.size() else 8


## True when `position` is close enough for `role` to be heard at all.
func in_range(role: SoundRole, position: Vector3) -> bool:
	return listener_position().distance_squared_to(position) <= role.max_distance * role.max_distance


## Plays `role` at `position`. `volume_db` and `pitch` are added to the role's own. Returns the
## player used, or null when the sound was too far or lost the priority contest.
func request(role: SoundRole, position: Vector3, volume_db: float = 0.0, pitch: float = 1.0,
		local: bool = false, priority_bonus: float = 0.0) -> AudioStreamPlayer3D:
	var started := Time.get_ticks_usec()
	var player := _request(role, position, volume_db, pitch, local, priority_bonus)
	request_usec += Time.get_ticks_usec() - started
	request_count += 1
	return player


func _request(role: SoundRole, position: Vector3, volume_db: float, pitch: float, local: bool, priority_bonus: float) -> AudioStreamPlayer3D:
	if role == null or role.stream == null or not is_inside_tree():
		return null
	var category := role.category as int
	var counters: Dictionary = stats[category]
	counters["requests"] += 1
	var distance := listener_position().distance_to(position)
	if distance > role.max_distance:
		counters["too_far"] += 1
		return null
	var score := role.priority + priority_bonus + (budget.local_player_bonus if local else 0.0) - distance * budget.distance_penalty
	var player := _free_player(category)
	if player == null:
		var victim := _weakest_playing(category)
		if victim == null or _scores.get(victim.get_instance_id(), 0.0) >= score:
			counters["dropped"] += 1
			return null
		victim.stop()
		counters["stolen"] += 1
		player = victim
	player.stream = role.stream
	player.bus = BUS_VOICE if category == SoundRole.Category.VOICE else BUS_SFX
	player.volume_db = role.volume_db + volume_db
	player.pitch_scale = maxf(0.05, pitch)
	player.max_distance = role.max_distance
	player.unit_size = role.unit_size
	player.global_position = position
	player.play()
	_scores[player.get_instance_id()] = score
	counters["played"] += 1
	played.emit(role, position, player.volume_db, player.pitch_scale, local)
	return player


func _free_player(category: int) -> AudioStreamPlayer3D:
	var pool: Array = _pools[category]
	for player: AudioStreamPlayer3D in pool:
		if not player.playing:
			return player
	if pool.size() < cap(category):
		var player := AudioStreamPlayer3D.new()
		player.name = "%s%d" % [SoundRole.Category.keys()[category], pool.size()]
		player.max_polyphony = 1
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(player)
		pool.append(player)
		return player
	return null


func _weakest_playing(category: int) -> AudioStreamPlayer3D:
	var weakest: AudioStreamPlayer3D = null
	var weakest_score := INF
	for player: AudioStreamPlayer3D in _pools[category]:
		var score: float = _scores.get(player.get_instance_id(), 0.0)
		if score < weakest_score:
			weakest_score = score
			weakest = player
	return weakest


# --- Ducking ------------------------------------------------------------------------------------

## Lowers Ambient and Music for a moment (a hard hit near the listener). Never deeper than the budget's heavy value.
func duck(depth_db: float) -> void:
	if _duck_buses.is_empty():
		return
	_duck_target = minf(_duck_target, maxf(depth_db, budget.duck_db_heavy))
	_duck_hold_left = budget.duck_hold
	set_process(true)


func duck_level_db() -> float:
	return _duck_db


func _process(delta: float) -> void:
	if _duck_hold_left > 0.0:
		_duck_hold_left -= delta
		_duck_db = move_toward(_duck_db, _duck_target, delta * 80.0)
	else:
		_duck_target = 0.0
		_duck_db = move_toward(_duck_db, 0.0, delta * absf(budget.duck_db_heavy) / maxf(0.05, budget.duck_release))
		if is_zero_approx(_duck_db):
			_duck_db = 0.0
			set_process(false)
	for amplify: AudioEffectAmplify in _duck_buses:
		amplify.volume_db = _duck_db
