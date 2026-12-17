class_name CombatAudio
extends Node
## Shared sound budget of the battlefield (one per SceneTree, created on first use).
##
## UnitAudio nodes ask it to play a SoundRole at a position. It answers with a bounded pool of
## AudioStreamPlayer3D, reused instead of one player per sound:
##  - a sound farther than the role's max_distance from the listener is dropped before anything is allocated;
##  - each SoundRole.Category has a cap of simultaneous sounds (AudioBudget.max_voices);
##  - when a pool is full, the new sound steals the playing sound of lowest priority, or is dropped
##    if it is the least important (priority = role priority + local player bonus - distance penalty);
##    a sound younger than AudioBudget.min_voice_age is never stolen (it would be cut before it was heard).
## It also ducks the Ambient and Music buses when something hits hard near the listener.
## Presentation only: it never writes to the simulation (docs/TECH.md 5.1 and 5.2).

const BUS_MASTER: StringName = &"Master"
const BUS_SFX: StringName = &"SFX"
const BUS_VOICE: StringName = &"Voice"
const BUS_AMBIENT: StringName = &"Ambient"
const BUS_MUSIC: StringName = &"Music"
const BUS_UI: StringName = &"UI"
const NODE_NAME: StringName = &"CombatAudioHub"
## Project setting (project.godot, section [wargame]) holding the path of the AudioBudget resource.
const BUDGET_SETTING: StringName = &"wargame/audio/budget"

@export var budget: AudioBudget
## What a projectile sounds like where it lands (the ground, a wall, the body of someone): shared by every unit.
@export var ranged_sounds: RangedSoundSet = preload("res://game/data/audio/ranged_sounds.tres")
## Emitted for every sound actually started (tests and debug overlays listen to it).
signal played(role: SoundRole, position: Vector3, volume_db: float, pitch: float, local: bool)
## A loud noise of the fight, at a position, heard or not (the sound itself may be too far to be played): the birds of the
## ambience listen to it (AmbienceDirector). `kind` is a NoiseKind. Presentation only.
signal noise_made(position: Vector3, kind: int)
## A soldier took a step at `position` (the steps are not "noises": the birds do not mind one man, they mind a troop): the
## ambience counts them to know where men walk and how fast. `running` is a sprint, `crouching` a sneak. Presentation only.
signal footstep_made(position: Vector3, running: bool, crouching: bool)
## A body lies somewhere, or is gone (`present` false): a death, a unit freed, a unit back on its feet. `id` identifies the
## body (the unit's instance id). The carrion birds of the ambience gather on bodies; the simulation is not asked anything
## (docs/TECH.md 5.12: the sound keeps its own list, `game/units/` has no signal for a body leaving).
signal body_changed(id: int, position: Vector3, present: bool)

## What made the noise: the ambience maps each kind to a loudness (AmbienceSettings.loudness_*).
enum NoiseKind { HIT, HEAVY, DEATH, SHOT, CLASH }

## The ambience's ray service, set by AmbienceDirector. With it, a sound hidden by the relief or a wall is attenuated and
## low-passed (a muffled or blocked twin of its bus). Null: no occlusion, the sound plays as before.
var occlusion: SoundOcclusion = null
## Sounds played behind something, since the start (for the benches).
var occluded_count: int = 0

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

## Tests move the hub's clock forward instead of waiting (see _now_msec).
var clock_offset_msec: int = 0

var _pools: Array[Array] = []
var _scores: Dictionary = {}
var _started_at: Dictionary = {}
var _owners: Dictionary = {}
var _listener_frame: int = -1
var _listener_pos: Vector3 = Vector3.ZERO
var _duck_buses: Array[AudioEffectAmplify] = []
var _duck_db: float = 0.0
var _duck_target: float = 0.0
var _duck_hold_left: float = 0.0


## The hub of this tree, created (and added to the root, deferred) when missing or when the previous
## one is gone or being freed.
static func of(tree: SceneTree) -> CombatAudio:
	if tree.root.has_meta(&"combat_audio_hub"):
		var existing := tree.root.get_meta(&"combat_audio_hub") as CombatAudio
		if is_instance_valid(existing) and not existing.is_queued_for_deletion():
			return existing
	var hub := CombatAudio.new()
	hub.name = NODE_NAME
	# The meta makes every caller of this frame share the hub, before the deferred add happens.
	tree.root.set_meta(&"combat_audio_hub", hub)
	tree.root.add_child.call_deferred(hub)
	return hub


func _init() -> void:
	var path: String = ProjectSettings.get_setting(BUDGET_SETTING, "")
	budget = (load(path) as AudioBudget) if path != "" and ResourceLoader.exists(path) else null
	if budget == null:
		budget = AudioBudget.new()
	for i: int in SoundRole.Category.size():
		_pools.append([])
		stats.append({"requests": 0, "played": 0, "too_far": 0, "dropped": 0, "stolen": 0, "protected": 0})


func _ready() -> void:
	# `--script` runs do not load the project's default layout.
	AmbienceBuses.ensure_layout()
	AudioMix.apply_default()
	for bus: StringName in [BUS_AMBIENT, BUS_MUSIC]:
		var index := AudioServer.get_bus_index(bus)
		if index == -1:
			continue
		for effect_index: int in AudioServer.get_bus_effect_count(index):
			var amplify := AudioServer.get_bus_effect(index, effect_index) as AudioEffectAmplify
			if amplify != null:
				_duck_buses.append(amplify)
				break
	# Whatever is playing belongs to the scene that is leaving.
	get_tree().scene_changed.connect(stop_all)
	ProjectileSystem.events.impact.connect(_on_projectile_impact)
	set_process(false)


func _exit_tree() -> void:
	if ProjectileSystem.events.impact.is_connected(_on_projectile_impact):
		ProjectileSystem.events.impact.disconnect(_on_projectile_impact)
	var tree := get_tree()
	if tree != null and tree.root.has_meta(&"combat_audio_hub") and tree.root.get_meta(&"combat_audio_hub") == self:
		tree.root.remove_meta(&"combat_audio_hub")


## A projectile reached something: the ground or a wall, or the shaft in a body. (The shield and the wound have their own
## sounds, played by the unit that receives them: UnitAudio.)
func _on_projectile_impact(contact: ProjectileSystem.Contact, _info: HitInfo) -> void:
	if ranged_sounds == null or contact.speed < ranged_sounds.world_hit_min_speed:
		return
	match contact.fate:
		ProjectileSystem.Fate.WORLD:
			request(ranged_sounds.hit_ground, contact.point, 0.0, 1.0, false, 0.0, null)
		ProjectileSystem.Fate.BODY:
			var plate := contact.unit != null and contact.unit.equipment.armor != null \
					and contact.unit.equipment.armor.resistance(Unit.DamageType.PIERCE, contact.zone) >= 0.4
			request(ranged_sounds.hit_metal if plate else ranged_sounds.hit_body, contact.point, 0.0, 1.0, false, 0.0, null)


## Tells the ambience that something loud happened at `position` (a blade hit, a death, a shot, a clash).
func report_noise(position: Vector3, kind: int) -> void:
	noise_made.emit(position, kind)


## Tells the ambience that a soldier took a step.
func report_step(position: Vector3, running: bool, crouching: bool) -> void:
	footstep_made.emit(position, running, crouching)


## The units that exist (registered by their UnitAudio): the ambience asks where living men stand, read only. A man who does not
## move takes no steps, so only this list tells that he is there (the crows do not land among men who stand still).
var _living: Array[Unit] = []


func register_unit(unit: Unit) -> void:
	if unit != null and not _living.has(unit):
		_living.append(unit)


func unregister_unit(unit: Unit) -> void:
	_living.erase(unit)


## How many living men stand within `radius` m (on the ground plane) of `position`. `army_id` >= 0 keeps one army only,
## `other_armies` keeps every army but that one.
func count_living_near(position: Vector3, radius: float, army_id: int = -1, other_armies: bool = false) -> int:
	var count := 0
	var r2 := radius * radius
	for unit in _living:
		if not is_instance_valid(unit) or unit.is_dead:
			continue
		if army_id >= 0 and (unit.army_id == army_id) == other_armies:
			continue
		var d := unit.global_position - position
		if d.x * d.x + d.z * d.z <= r2:
			count += 1
	return count


## True when at least one living man of the army exists (anywhere).
func army_present(army_id: int) -> bool:
	for unit in _living:
		if is_instance_valid(unit) and not unit.is_dead and unit.army_id == army_id:
			return true
	return false


## Tells the ambience that a body lies at `position` (`present`), or is gone.
func report_body(id: int, position: Vector3, present: bool) -> void:
	body_changed.emit(id, position, present)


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
	_owners.clear()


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
## `owner` (the unit asking) lets stop_owned() silence its voice later.
func request(role: SoundRole, position: Vector3, volume_db: float = 0.0, pitch: float = 1.0,
		local: bool = false, priority_bonus: float = 0.0, owner: Object = null) -> AudioStreamPlayer3D:
	var started := Time.get_ticks_usec()
	var player := _request(role, position, volume_db, pitch, local, priority_bonus, owner)
	request_usec += Time.get_ticks_usec() - started
	request_count += 1
	return player


func _request(role: SoundRole, position: Vector3, volume_db: float, pitch: float, local: bool, priority_bonus: float, owner: Object) -> AudioStreamPlayer3D:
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
		var victim := _weakest_stealable(category)
		if victim == null:
			counters["dropped"] += 1
			counters["protected"] += 1
			return null
		if _scores.get(victim.get_instance_id(), 0.0) >= score:
			counters["dropped"] += 1
			return null
		victim.stop()
		counters["stolen"] += 1
		player = victim
	var base_bus: StringName = BUS_VOICE if category == SoundRole.Category.VOICE else BUS_SFX
	var occlusion_db := 0.0
	if occlusion != null:
		var hidden := occlusion.combat(listener_position(), position, _now_msec())
		if hidden > 0.0:
			var level := AmbienceBuses.level_for(hidden, AmbienceBuses.Level.CLEAR, occlusion.settings)
			base_bus = AmbienceBuses.bus_for(base_bus, level)
			occlusion_db = AmbienceBuses.attenuation_db(hidden, occlusion.settings)
			if level != AmbienceBuses.Level.CLEAR:
				occluded_count += 1
	player.stream = role.stream
	player.bus = base_bus
	player.volume_db = role.volume_db + volume_db + occlusion_db
	player.pitch_scale = maxf(0.05, pitch)
	player.max_distance = role.max_distance
	player.unit_size = role.unit_size
	player.global_position = position
	player.play()
	var id := player.get_instance_id()
	_scores[id] = score
	_started_at[id] = _now_msec()
	_owners[id] = owner.get_instance_id() if owner != null else 0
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


## The playing sound of lowest score among those old enough to be cut (null when all are too young).
func _weakest_stealable(category: int) -> AudioStreamPlayer3D:
	var weakest: AudioStreamPlayer3D = null
	var weakest_score := INF
	var now := _now_msec()
	var min_age := int(budget.min_voice_age * 1000.0)
	for player: AudioStreamPlayer3D in _pools[category]:
		var id := player.get_instance_id()
		if now - int(_started_at.get(id, 0)) < min_age:
			continue
		var score: float = _scores.get(id, 0.0)
		if score < weakest_score:
			weakest_score = score
			weakest = player
	return weakest


## Silences what `owner` is still saying in `category` (a dying unit cuts off its own breath).
func stop_owned(owner: Object, category: int) -> void:
	var owner_id := owner.get_instance_id()
	for player: AudioStreamPlayer3D in _pools[category]:
		if player.playing and _owners.get(player.get_instance_id(), 0) == owner_id:
			player.stop()


func _now_msec() -> int:
	return Time.get_ticks_msec() + clock_offset_msec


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
		_duck_db = move_toward(_duck_db, _duck_target, delta * budget.duck_attack_rate)
	else:
		_duck_target = 0.0
		_duck_db = move_toward(_duck_db, 0.0, delta * absf(budget.duck_db_heavy) / maxf(0.05, budget.duck_release))
		if is_zero_approx(_duck_db):
			_duck_db = 0.0
			set_process(false)
	for amplify: AudioEffectAmplify in _duck_buses:
		amplify.volume_db = _duck_db
