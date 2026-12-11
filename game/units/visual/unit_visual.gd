class_name UnitVisual
extends Node3D
## Presentation of a unit: humanoid mannequin, AnimationTree, sockets, hit zones, ragdoll.
##
## Reads the state of a unit according to the contract of docs/TECH.md §5.1 (`bind(unit)`),
## never writes to it. The AnimationTree runs in physics mode so the blade is in the same
## place on every tick whatever the frame rate.
##
## Contract members read from the unit (all optional-safe through get()):
##   velocity, is_on_floor(), is_crouching, look_yaw, combat_state, attack_kind, combo_index,
##   state_progress, dodge_direction, unit_id; optional is_sprinting.
## Signals used: attack_started, hit_received, blocked, jumped, landed, died, combat_state_changed.

signal ragdoll_started

## Mirrors the `CombatState` enum of the contract (same order). Integration code can pass the
## real enum values: only the integers are compared.
enum CombatState { IDLE, WINDUP, ACTIVE, RECOVERY, BLOCKING, BLOCK_IMPACT, DODGING, STAGGERED, DEAD }
enum AttackKind { LIGHT, HEAVY }

const DEFAULT_TUNING: UnitVisualTuning = preload("res://game/data/visual/unit_visual_tuning.tres")
const SWORD_SCENE: PackedScene = preload("res://game/units/visual/greybox_sword.tscn")
const SHIELD_SCENE: PackedScene = preload("res://game/units/visual/greybox_shield.tscn")

@export var tuning: UnitVisualTuning = DEFAULT_TUNING
## Face `look_yaw` (world) every tick. Turn it off if the unit already rotates its visual.
@export var drive_yaw: bool = true
## Contract convention of Vector2 directions: Input.get_vector style, forward is -y.
@export var forward_is_negative_y: bool = true
@export var show_weapon: bool = true
@export var show_shield: bool = true

## Active ragdolls, oldest first (TECH §2.2: 20 at most, the oldest are frozen where they lie).
static var _active_ragdolls: Array[UnitVisual] = []

var _unit: Object
var _skeleton: Skeleton3D
var _tree: AnimationTree
var _player: AnimationPlayer
var _pivot: Node3D
var _model: Node3D
var _twist: StrafeTwistModifier
var _sockets: Dictionary = {}
var _trace_points: Array[Node3D] = []
var _hitboxes: Array[Area3D] = []
var _simulator: PhysicalBoneSimulator3D
var _playback: AnimationNodeStateMachinePlayback

var _time: float = 0.0
var _state: StringName = &"Locomotion"
var _reaction_state: StringName = &""
var _reaction_until: float = 0.0
var _jump_until: float = 0.0
var _land_until: float = 0.0
var _block_since: float = -1.0
var _pivot_yaw: float = 0.0
var _pivot_yaw_target: float = 0.0
var _twist_value: float = 0.0
var _dead: bool = false
var _death_time: float = 0.0
var _death_impulse: Vector3 = Vector3.ZERO
var _ragdoll_active: bool = false
var _ragdoll_frozen: bool = false
var _ragdoll_time: float = 0.0
var _library: AnimationLibrary
var _lod: int = 0
var _lod_tick: int = 0
var _lod_accumulated: float = 0.0


func _ready() -> void:
	_pivot = $Pivot
	_model = $Pivot/Model
	_player = $AnimationPlayer
	_tree = $AnimationTree
	_skeleton = _model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	assert(_skeleton != null, "UnitVisual: the model needs a Skeleton3D named GeneralSkeleton (humanoid retarget)")
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	_library = _player.get_animation_library(&"")
	_twist = StrafeTwistModifier.new()
	_twist.name = "StrafeTwist"
	_skeleton.add_child(_twist)
	_build_sockets()
	_build_tree()
	set_physics_process(true)


func _exit_tree() -> void:
	_active_ragdolls.erase(self)


func _build_tree() -> void:
	_tree.tree_root = UnitAnimationTree.get_root(tuning)
	_tree.anim_player = _tree.get_path_to(_player)
	_tree.root_node = _tree.get_path_to(_model)
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	_tree.active = true
	_playback = _tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	_playback.start(&"Locomotion", true)


# ---------------------------------------------------------------- sockets

func _attachment(bone_name: String, node_name: String) -> BoneAttachment3D:
	var attachment := BoneAttachment3D.new()
	attachment.name = node_name
	attachment.bone_name = bone_name
	_skeleton.add_child(attachment)
	return attachment


func _socket(parent: Node3D, socket_name: StringName, offset: Vector3, rotation_degrees_value: Vector3) -> Node3D:
	var socket := Node3D.new()
	socket.name = String(socket_name)
	socket.position = offset
	socket.rotation_degrees = rotation_degrees_value
	parent.add_child(socket)
	_sockets[socket_name] = socket
	return socket


func _build_sockets() -> void:
	# Right hand: the grip, with the greybox sword. Sword +Y (blade) maps onto the hand +X
	# (across the palm, thumb side), which is how a fist holds a hilt.
	var hand: BoneAttachment3D = _attachment("RightHand", "WeaponAttachment")
	var weapon: Node3D = _socket(hand, &"weapon_r", tuning.weapon_offset, tuning.weapon_rotation_degrees)
	var sword: Node3D = SWORD_SCENE.instantiate()
	sword.visible = show_weapon
	weapon.add_child(sword)
	_trace_points = [sword.get_node("TraceGuard") as Node3D, sword.get_node("TraceTip") as Node3D]
	_sockets[&"weapon_guard"] = _trace_points[0]
	_sockets[&"weapon_tip"] = _trace_points[1]
	# Left forearm: the shield on the outside of the arm.
	var forearm: BoneAttachment3D = _attachment("LeftLowerArm", "ShieldAttachment")
	var shield_socket: Node3D = _socket(forearm, &"shield_l", tuning.shield_offset, tuning.shield_rotation_degrees)
	var shield: Node3D = SHIELD_SCENE.instantiate()
	shield.visible = show_shield
	shield_socket.add_child(shield)
	# Eyes: first person camera anchor. Offset given in model space, taken through the bone's rest.
	var head_attachment: BoneAttachment3D = _attachment("Head", "HeadAttachment")
	var head_bone: int = _skeleton.find_bone("Head")
	var rest: Transform3D = _skeleton.get_bone_global_rest(head_bone)
	_socket(head_attachment, &"head", rest.basis.inverse() * tuning.eye_offset, Vector3.ZERO)


## Socket node by name: `weapon_r` (right hand), `shield_l` (left forearm), `head` (eyes).
## Also `weapon_guard` and `weapon_tip`. Null when unknown.
func get_socket(socket_name: StringName) -> Node3D:
	return _sockets.get(socket_name) as Node3D


## Guard and tip of the blade, tracked by the weapon traces.
func weapon_trace_points() -> Array[Node3D]:
	return _trace_points


## Bone name -> hit zone (`HEAD`, `TORSO`, `ARMS`, `LEGS`).
func hitbox_bones() -> Dictionary:
	return UnitHitboxes.zone_by_bone()


## Creates the Area3D hit shapes on layer 4 (once) and returns them.
func create_hitboxes() -> Array[Area3D]:
	if _hitboxes.is_empty():
		var id: int = int(_read(&"unit_id", -1))
		_hitboxes = UnitHitboxes.create(_skeleton, id)
	return _hitboxes


## Hides or shows the mannequin mesh (the sword and shield stay as they are). For the first
## person camera, which sits inside the head.
func set_body_visible(shown: bool) -> void:
	for mesh: Node in _skeleton.find_children("*", "MeshInstance3D", false, false):
		(mesh as MeshInstance3D).visible = shown


## Animation level of detail (docs/TECH.md §3). 0: AnimationTree in physics mode, every tick.
## 1: manual mode, advanced every `lod_manual_interval_ticks` ticks, no strafe twist.
## 2: pose frozen, nothing evaluated.
func set_animation_lod(level: int) -> void:
	if level == _lod or _ragdoll_active:
		return
	_lod = level
	_lod_tick = 0
	_lod_accumulated = 0.0
	match level:
		0:
			_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
			_tree.active = true
			_twist.active = true
		1:
			_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			_tree.active = true
			_twist.active = false
		_:
			_tree.active = false
			_twist.active = false


func get_animation_lod() -> int:
	return _lod


func get_skeleton() -> Skeleton3D:
	return _skeleton


func get_animation_tree() -> AnimationTree:
	return _tree


## Name of the state machine node currently playing (e.g. "Attack2", "BlockHold").
func current_state() -> StringName:
	return _playback.get_current_node()


## Clip played by that node (the library clip name, "" while a blend of several plays).
func current_clip() -> StringName:
	var state: StringName = current_state()
	if UnitAnimationTree.CLIP_STATES.has(state):
		return StringName(UnitAnimationTree.CLIP_STATES[state])
	if UnitAnimationTree.SEEK_STATES.has(state):
		return StringName(UnitAnimationTree.SEEK_STATES[state])
	return &""


# ---------------------------------------------------------------- binding

## Starts reading `unit` (see the contract in docs/TECH.md §5.1) and connects its signals.
func bind(unit: Object) -> void:
	unbind()
	_unit = unit
	_dead = false
	_connect(&"jumped", _on_jumped)
	_connect(&"landed", _on_landed)
	_connect(&"hit_received", _on_hit_received)
	_connect(&"died", _on_died)
	_connect(&"combat_state_changed", _on_combat_state_changed)


func unbind() -> void:
	if _unit == null:
		return
	for pair: Array in [[&"jumped", _on_jumped], [&"landed", _on_landed], [&"hit_received", _on_hit_received],
			[&"died", _on_died], [&"combat_state_changed", _on_combat_state_changed]]:
		if is_instance_valid(_unit) and _unit.has_signal(pair[0]) and _unit.is_connected(pair[0], pair[1]):
			_unit.disconnect(pair[0], pair[1])
	_unit = null


func _connect(signal_name: StringName, callable: Callable) -> void:
	if _unit.has_signal(signal_name):
		_unit.connect(signal_name, callable)


func _read(property: StringName, default: Variant = null) -> Variant:
	if _unit == null or not is_instance_valid(_unit):
		return default
	var value: Variant = _unit.get(property)
	return default if value == null else value


func _combat_state() -> int:
	var value: Variant = _read(&"combat_state", 0)
	if value is String or value is StringName:
		return CombatState.get(String(value), 0)
	return int(value)


func _on_jumped() -> void:
	_jump_until = _time + tuning.jump_start_time
	_land_until = 0.0


func _on_landed(fall_speed: float = 0.0) -> void:
	_jump_until = 0.0
	var duration: float = tuning.land_min_time
	if absf(fall_speed) > tuning.land_hard_speed:
		duration *= 1.8
	_land_until = _time + duration


func _on_hit_received(info: Variant) -> void:
	if _dead:
		return
	var state_name: String = CombatState.keys()[_combat_state()]
	if tuning.hit_ignored_states.has(state_name):
		return
	var direction: Vector3 = _info_direction(info)
	_reaction_state = _hit_state(direction)
	_reaction_until = _time + tuning.hit_reaction_time


func _on_died(info: Variant = null) -> void:
	if _dead:
		return
	_dead = true
	_death_time = 0.0
	set_animation_lod(0)
	var direction: Vector3 = _info_direction(info)
	_death_impulse = direction.normalized() * tuning.default_ragdoll_impulse if direction.length() > 0.01 else Vector3.ZERO
	_set_state(&"Death")


func _on_combat_state_changed(state: int) -> void:
	if state == CombatState.DEAD and not _dead:
		_on_died(null)


func _info_direction(info: Variant) -> Vector3:
	var value: Variant = null
	if info is Dictionary:
		value = (info as Dictionary).get("direction")
	elif info is Object:
		value = (info as Object).get(&"direction")
	return value if value is Vector3 else Vector3.ZERO


## Hit reaction for a blow travelling along `direction` (world space): front, back, sides.
func _hit_state(direction: Vector3) -> StringName:
	if direction.length() < 0.01:
		return &"HitFront"
	var local: Vector3 = _facing_basis().inverse() * (-direction.normalized())
	# local points to where the blow comes from; the unit looks along -Z.
	if absf(local.z) >= absf(local.x):
		return &"HitFront" if local.z < 0.0 else &"HitBack"
	return &"HitRight" if local.x > 0.0 else &"HitLeft"


func _facing_basis() -> Basis:
	return Basis(Vector3.UP, float(_read(&"look_yaw", global_rotation.y)))


# ---------------------------------------------------------------- per tick

func _physics_process(delta: float) -> void:
	_time += delta
	if _ragdoll_active:
		_ragdoll_tick(delta)
		return
	if _unit == null or not is_instance_valid(_unit):
		return
	if _lod >= 2:
		return
	if drive_yaw:
		global_rotation = Vector3(0.0, float(_read(&"look_yaw", global_rotation.y)), 0.0)
	var state: StringName = _desired_state()
	_set_state(state)
	_drive_parameters(state, delta)
	_update_pivot(delta)
	if _lod == 1:
		_lod_accumulated += delta
		_lod_tick += 1
		if _lod_tick % maxi(tuning.lod_manual_interval_ticks, 1) == 0:
			_tree.advance(_lod_accumulated)
			_lod_accumulated = 0.0
	if _dead:
		_death_time += delta
		if tuning.death_ragdoll_delay >= 0.0 and _death_time >= tuning.death_ragdoll_delay:
			start_ragdoll(_death_impulse)


func _set_state(state: StringName) -> void:
	if state == _state and _playback.is_playing():
		return
	_state = state
	_playback.travel(state)


func _horizontal_velocity() -> Vector3:
	var v: Variant = _read(&"velocity", Vector3.ZERO)
	var velocity: Vector3 = v if v is Vector3 else Vector3.ZERO
	velocity.y = 0.0
	return velocity


func _on_floor() -> bool:
	if _unit.has_method(&"is_on_floor"):
		return bool(_unit.call(&"is_on_floor"))
	return true


func _desired_state() -> StringName:
	if _dead:
		return &"Death"
	var combat: int = _combat_state()
	var progress: float = float(_read(&"state_progress", 0.0))
	var kind: int = int(_read(&"attack_kind", AttackKind.LIGHT))
	if combat != CombatState.BLOCKING:
		_block_since = -1.0
	match combat:
		CombatState.WINDUP:
			_reaction_until = 0.0
			if kind == AttackKind.HEAVY:
				return &"HeavyHold" if progress >= 0.999 else &"HeavyCharge"
			return _light_state()
		CombatState.ACTIVE, CombatState.RECOVERY:
			_reaction_until = 0.0
			return &"HeavyStrike" if kind == AttackKind.HEAVY else _light_state()
		CombatState.BLOCKING:
			if _block_since < 0.0:
				_block_since = _time
			return &"BlockEnter" if _time - _block_since < tuning.block_enter_time else &"BlockHold"
		CombatState.BLOCK_IMPACT:
			return &"BlockImpact"
		CombatState.DODGING:
			return _dodge_state()
		CombatState.STAGGERED:
			return &"Stunned"
		CombatState.DEAD:
			return &"Death"
	# IDLE: reactions, air, ground locomotion.
	if _reaction_until > _time:
		return _reaction_state
	if not _on_floor():
		return &"JumpStart" if _jump_until > _time else &"Fall"
	var speed: float = _horizontal_velocity().length()
	if _land_until > _time and speed < 1.5:
		return &"Land"
	if bool(_read(&"is_crouching", false)):
		return &"Crouch"
	if _is_sprinting(speed):
		return &"Sprint"
	return &"Locomotion"


func _is_sprinting(speed: float) -> bool:
	var flag: Variant = _read(&"is_sprinting", null)
	if flag != null:
		return bool(flag) and speed > tuning.idle_speed_threshold
	return speed > tuning.sprint_speed_threshold


func _light_state() -> StringName:
	return StringName("Attack%d" % (clampi(int(_read(&"combo_index", 0)), 0, 2) + 1))


func _dodge_direction() -> Vector2:
	var value: Variant = _read(&"dodge_direction", Vector2.ZERO)
	var direction: Vector2 = value if value is Vector2 else Vector2.ZERO
	# To (right, forward).
	return Vector2(direction.x, -direction.y if forward_is_negative_y else direction.y)


func _dodge_state() -> StringName:
	var d: Vector2 = _dodge_direction()
	if d.length() < 0.1:
		return &"DodgeBack"
	if absf(d.y) >= absf(d.x):
		return &"DodgeForward" if d.y > 0.0 else &"DodgeBack"
	return &"DodgeRight" if d.x > 0.0 else &"DodgeLeft"


func _drive_parameters(state: StringName, delta: float) -> void:
	var velocity: Vector3 = _horizontal_velocity()
	var local: Vector3 = _facing_basis().inverse() * velocity
	var right: float = local.x
	var forward: float = -local.z
	var speed: float = velocity.length()
	var twist_target: float = 0.0
	match state:
		&"Locomotion":
			_tree.set("parameters/Locomotion/Space/blend_position", Vector2(right, forward))
			_tree.set("parameters/Locomotion/Scale/scale", _loco_scale(speed))
			twist_target = _strafe_twist(right, forward, speed)
		&"Crouch":
			_tree.set("parameters/Crouch/Space/blend_position", speed)
			_tree.set("parameters/Crouch/Scale/scale", _clip_scale(speed, tuning.crouch_clip_speed))
			twist_target = _strafe_twist(right, forward, speed)
		&"Sprint":
			_tree.set("parameters/Sprint/Scale/scale", _clip_scale(speed, tuning.sprint_clip_speed))
			twist_target = _strafe_twist(right, forward, speed)
	if UnitAnimationTree.SEEK_STATES.has(state):
		_seek_attack(state)
	# Pivot yaw: only the dodge turns the body towards its direction.
	_pivot_yaw_target = 0.0
	if state.begins_with("Dodge"):
		var d: Vector2 = _dodge_direction()
		match state:
			&"DodgeBack": _pivot_yaw_target = PI
			&"DodgeLeft": _pivot_yaw_target = PI * 0.5
			&"DodgeRight": _pivot_yaw_target = -PI * 0.5
		if d.length() > 0.1:
			_pivot_yaw_target = -atan2(d.x, d.y)
	var k: float = 1.0 - exp(-delta / maxf(tuning.twist_smoothing, 0.001))
	_twist_value = lerpf(_twist_value, twist_target, k)
	_twist.twist = _twist_value
	_twist.spine_counter = tuning.twist_spine_counter


func _clip_scale(speed: float, clip_speed: float) -> float:
	if speed < tuning.idle_speed_threshold:
		return 1.0
	return clampf(speed / clip_speed, tuning.min_time_scale, tuning.max_time_scale)


## Playback speed of the locomotion blend: the clips of the two rings cover different speeds.
func _loco_scale(speed: float) -> float:
	if speed < tuning.idle_speed_threshold:
		return 1.0
	var reference: float = tuning.walk_clip_speed
	if speed > tuning.walk_ring_speed:
		var t: float = clampf((speed - tuning.walk_ring_speed) / (tuning.run_ring_speed - tuning.walk_ring_speed), 0.0, 1.0)
		reference = lerpf(tuning.walk_clip_speed, tuning.run_clip_speed, t)
	return clampf(speed / reference, tuning.min_time_scale, tuning.max_time_scale)


## Pelvis yaw (radians, model space) for sideways and diagonal movement.
func _strafe_twist(right: float, forward: float, speed: float) -> float:
	if speed < tuning.idle_speed_threshold:
		return 0.0
	var angle: float = atan2(right, forward)
	if absf(angle) > PI * 0.5:
		angle -= signf(angle) * PI
	var limit: float = deg_to_rad(tuning.twist_max_degrees)
	# The model faces +Z: turning towards the unit's right is a negative yaw.
	return -clampf(angle * tuning.twist_factor, -limit, limit)


func _update_pivot(delta: float) -> void:
	var rate: float = 1.0 - exp(-delta / 0.04)
	_pivot_yaw = lerp_angle(_pivot_yaw, _pivot_yaw_target, rate)
	_pivot.rotation.y = _pivot_yaw


## Sets the clip time of an attack state from the combat state and its progress, so the
## weapon data decides the duration (not the clip).
func _seek_attack(state: StringName) -> void:
	var clip_name: String = UnitAnimationTree.SEEK_STATES[state]
	var clip: Animation = _library.get_animation(clip_name)
	var timing: Vector2 = tuning.attack_timings.get(clip_name, Vector2(clip.length * 0.3, clip.length * 0.6))
	var progress: float = clampf(float(_read(&"state_progress", 0.0)), 0.0, 1.0)
	var t: float
	match _combat_state():
		CombatState.WINDUP:
			t = lerpf(0.0, timing.x, progress)
		CombatState.ACTIVE:
			t = lerpf(timing.x, timing.y, progress)
		_:
			t = lerpf(timing.y, clip.length, progress)
	if state == &"HeavyHold":
		t = timing.x
	_tree.set("parameters/%s/Seek/seek_request" % state, clampf(t, 0.0, clip.length - 0.001))


# ---------------------------------------------------------------- ragdoll

func is_ragdoll_active() -> bool:
	return _ragdoll_active


## Hands the body over to physics from its current pose. `impulse` is a momentum (N·s) shared
## over the whole body; the unit's own velocity is inherited.
func start_ragdoll(impulse: Vector3 = Vector3.ZERO) -> void:
	if _ragdoll_active:
		return
	_ragdoll_active = true
	_dead = true
	_tree.active = false
	_twist.active = false
	if _simulator == null:
		_simulator = UnitRagdoll.build(_skeleton)
	_simulator.physical_bones_start_simulation()
	var velocity: Vector3 = _unit_velocity() + impulse / UnitRagdoll.total_mass()
	for child: Node in _simulator.get_children():
		var body := child as PhysicalBone3D
		if body == null:
			continue
		PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, velocity)
		# Thin limbs fall fast: continuous detection keeps them from sinking into the ground.
		PhysicsServer3D.body_set_enable_continuous_collision_detection(body.get_rid(), true)
		if body.bone_name == "Chest":
			# Shoulder-high push: topples the torso the way the blow went.
			var push: Vector3 = impulse * 0.2
			PhysicsServer3D.body_apply_impulse(body.get_rid(), push, Vector3(0.0, 0.18, 0.0))
	_active_ragdolls.append(self)
	while _active_ragdolls.size() > tuning.max_active_ragdolls:
		_active_ragdolls.pop_front().freeze_ragdoll()
	ragdoll_started.emit()


func _unit_velocity() -> Vector3:
	var v: Variant = _read(&"velocity", Vector3.ZERO)
	return v if v is Vector3 else Vector3.ZERO


## Keeps the ragdoll where it lies and stops simulating it.
func freeze_ragdoll() -> void:
	if not _ragdoll_active or _ragdoll_frozen or _simulator == null:
		return
	_ragdoll_frozen = true
	for child: Node in _simulator.get_children():
		var body := child as PhysicalBone3D
		if body != null:
			PhysicsServer3D.body_set_mode(body.get_rid(), PhysicsServer3D.BODY_MODE_STATIC)
	_active_ragdolls.erase(self)


## Simulated bodies (empty before the ragdoll starts).
func ragdoll_bodies() -> Array[PhysicalBone3D]:
	var bodies: Array[PhysicalBone3D] = []
	if _simulator != null:
		for child: Node in _simulator.get_children():
			if child is PhysicalBone3D:
				bodies.append(child)
	return bodies


## Largest linear speed (m/s) among the ragdoll bodies.
func ragdoll_max_speed() -> float:
	var fastest: float = 0.0
	for body: PhysicalBone3D in ragdoll_bodies():
		var v: Vector3 = PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		fastest = maxf(fastest, v.length())
	return fastest


func _ragdoll_tick(delta: float) -> void:
	_ragdoll_time += delta
	if not _ragdoll_frozen and _ragdoll_time > tuning.ragdoll_freeze_after and ragdoll_max_speed() < 0.05:
		freeze_ragdoll()
