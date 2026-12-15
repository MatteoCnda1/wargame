class_name UnitCameraRig
extends Node3D
## First / third person camera for a unit. Presentation only: it reads the unit, never writes it.
##  - Third person: over the right shoulder, a SpringArm3D keeps the camera out of the terrain and
##    tree trunks (layers 1 `world` and 2 `vegetation`).
##  - First person: at the unit's `head` socket (the unit's own body is hidden if its visual
##    implements set_first_person).
## V (action `toggle_view`) switches. Look angles come from the unit (`look_yaw`, `look_pitch`);
## for the local player they are read from the controller's live look instead, which saves up to
## one physics tick of mouse latency (the simulation still uses the tick-sampled value).

enum Mode { THIRD_PERSON, FIRST_PERSON }

signal mode_changed(mode: Mode)

@export var target: Unit
@export var mode: Mode = Mode.THIRD_PERSON
## Every setting lives in this Resource (game/data/camera/unit_camera.tres by default).
@export var settings: UnitCameraSettings
## Personal preferences (field of view, distance, shoulder). Left empty, a rig that was given no
## `settings` follows PlayerPreferences.current() live; a rig given its own `settings` keeps them.
@export var preferences: PlayerPreferences

var camera: Camera3D
var _arm: SpringArm3D
## Current distance of the pivot to the shoulder (shrinks at once next to a wall, grows back slowly).
var _shoulder: float = -1.0
## Camera shake: trauma 0..1, decaying; the clock only drives the noise (presentation, never the simulation).
var _trauma: float = 0.0
var _shake_clock: float = 0.0
var _shaking_visual: Object
## 0..1: how far the view has gone into the aim of a bow or a crossbow (zoom, camera pulled in over the shoulder).
var _aim: float = 0.0
## How much further than the arm the view is turned up or down (radians): the arm stops at `arm_pitch_limit_degrees`.
var _view_extra_pitch: float = 0.0


func _ready() -> void:
	top_level = true
	if settings == null:
		# The default rig: its own copy of the shared settings, which the preferences then override.
		settings = (load("res://game/data/camera/unit_camera.tres") as UnitCameraSettings).duplicate() as UnitCameraSettings
		if preferences == null:
			preferences = PlayerPreferences.current()
	if preferences != null:
		preferences.changed.connect(_apply_preferences)
		_apply_preferences()
	_arm = SpringArm3D.new()
	_arm.name = "SpringArm"
	var probe := SphereShape3D.new()
	probe.radius = settings.collision_radius
	_arm.shape = probe
	_arm.collision_mask = settings.collision_mask
	_arm.margin = settings.collision_margin
	add_child(_arm)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.near = settings.near_plane
	camera.far = settings.far_plane
	_arm.add_child(camera)
	camera.current = true
	set_mode(mode)


## The player's preferences override the field of view, the distance and the shoulder of `settings`.
## Called at start and on every `changed` of the preferences: the camera follows at once.
func _apply_preferences() -> void:
	if preferences == null or settings == null:
		return
	settings.fov = preferences.fov_third_person
	settings.first_person_fov = preferences.fov_first_person
	settings.arm_length = preferences.camera_distance
	settings.shoulder_side = preferences.shoulder_side
	if camera != null:
		camera.fov = settings.first_person_fov if mode == Mode.FIRST_PERSON else settings.fov


func set_target(new_target: Unit) -> void:
	_set_first_person(false)
	# The unit the camera leaves must not stay in the aim view (head scaled away, slung shield see-through).
	if target != null and is_instance_valid(target) and target.visual != null and target.visual.has_method("set_aim_view"):
		target.visual.call("set_aim_view", false)
	_listen_for_flinches(null)
	target = new_target
	_aim = 0.0 # the aim blend belongs to the unit that was followed: the new one starts from the plain view
	_set_first_person(mode == Mode.FIRST_PERSON)


## A camera that goes away (a free camera takes over, the scene ends) leaves its unit in the plain view: head and slung shield back.
func _exit_tree() -> void:
	if target != null and is_instance_valid(target) and target.visual != null and is_instance_valid(target.visual):
		if target.visual.has_method("set_aim_view"):
			target.visual.call("set_aim_view", false)
		_set_first_person(false)


## Adds trauma (0..1) to the camera shake.
func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func _listen_for_flinches(unit: Unit) -> void:
	if _shaking_visual != null and is_instance_valid(_shaking_visual) and _shaking_visual.has_signal("flinched"):
		var old: Signal = _shaking_visual.flinched
		if old.is_connected(_on_flinched):
			old.disconnect(_on_flinched)
	_shaking_visual = null
	if unit != null and is_instance_valid(unit) and unit.visual != null:
		_shaking_visual = unit.visual
		if unit.visual.has_signal("flinched"):
			(unit.visual.flinched as Signal).connect(_on_flinched)


func _on_flinched(reaction: HitReaction, _push: Vector3, scale: float) -> void:
	if settings.shake_enabled and reaction != null:
		add_trauma(reaction.camera_shake * scale)


func set_mode(new_mode: Mode) -> void:
	mode = new_mode
	var first := mode == Mode.FIRST_PERSON
	_arm.spring_length = 0.0 if first else settings.arm_length
	camera.fov = settings.first_person_fov if first else settings.fov
	_shoulder = -1.0
	_set_first_person(first)
	mode_changed.emit(mode)


func toggle_mode() -> void:
	set_mode(Mode.THIRD_PERSON if mode == Mode.FIRST_PERSON else Mode.FIRST_PERSON)


## The tactical view has the camera (docs/TECH.md 5.8): the rig stops following the unit and keeps what it had (mode, shoulder,
## distance, shake) untouched, so that `resume` gives back exactly the same view. The unit shows its whole body meanwhile.
var suspended: bool = false


func suspend() -> void:
	if suspended:
		return
	suspended = true
	set_process(false)
	set_process_unhandled_input(false)
	if target != null and is_instance_valid(target) and target.visual != null and target.visual.has_method("set_aim_view"):
		target.visual.call("set_aim_view", false)
	_set_first_person(false)


func resume() -> void:
	if not suspended:
		return
	suspended = false
	set_process(true)
	set_process_unhandled_input(true)
	_set_first_person(mode == Mode.FIRST_PERSON)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_view"):
		toggle_mode()


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	if target.visual != _shaking_visual:
		_listen_for_flinches(target)
	var look := _look_angles()
	var raw_look := look
	var ranged_data := target.equipment.active_ranged()
	var aiming: bool = ranged_data != null and target.ranged.is_aiming and not target.is_dead
	_aim = move_toward(_aim, 1.0 if aiming else 0.0, delta * settings.aim_blend_per_second)
	if aiming:
		# The view goes where the arrow goes: the sway of the aim shakes the picture too.
		look += Vector2(target.ranged.aim_offset.x, target.ranged.aim_offset.y)
	if target.visual != null and target.visual.has_method("set_aim_view"):
		target.visual.call("set_aim_view", _aim > 0.5 and mode == Mode.THIRD_PERSON)
	var base_fov: float = settings.first_person_fov if mode == Mode.FIRST_PERSON else settings.fov
	var fov_scale: float = lerpf(1.0, ranged_data.aim_fov_multiplier if ranged_data != null else 1.0, _aim)
	if _aim > 0.0 or camera.fov != base_fov:
		camera.fov = base_fov * fov_scale
	var pitch_offset := 0.0 if mode == Mode.FIRST_PERSON else deg_to_rad(settings.pitch_offset_degrees) * (1.0 - _aim)
	var view_pitch := clampf(look.y + pitch_offset, -PI * 0.5, PI * 0.5)
	var arm_limit := deg_to_rad(settings.arm_pitch_limit_degrees)
	var arm_pitch := view_pitch if mode == Mode.FIRST_PERSON else clampf(view_pitch, -arm_limit, arm_limit)
	_view_extra_pitch = view_pitch - arm_pitch
	# The arm (where the camera sits) is turned by `basis`; the camera then turns by the rest of the pitch on its own.
	var basis := Basis.from_euler(Vector3(arm_pitch, look.x, 0.0))
	var origin: Vector3
	if mode == Mode.FIRST_PERSON:
		# Only the global position of the socket is used: its local transform depends on the rig
		# of the visual (a BoneAttachment3D, a lean of the body...).
		var eyes := target.get_socket(&"head")
		origin = eyes.get_global_transform_interpolated().origin if eyes != null \
				else target.get_global_transform_interpolated().origin + Vector3(0.0, settings.fallback_eye_height, 0.0)
		_arm.position = Vector3.ZERO
	else:
		var base := target.get_global_transform_interpolated().origin
		var head := target.get_socket(&"head")
		var height := settings.fallback_eye_height
		if head != null:
			height = target.to_local(head.global_position).y
		origin = base + Vector3(0.0, height + lerpf(settings.pivot_above_head, settings.aim_pivot_above_head, _aim), 0.0)
		var shoulder := _shoulder_distance(origin, basis, delta)
		_arm.position = Vector3(float(settings.shoulder_side) * lerpf(shoulder, minf(shoulder, settings.aim_shoulder_offset), _aim), 0.0, 0.0)
		_limit_arm(origin, basis, absf(_arm.position.x))
		if _aim > 0.0:
			origin += _keep_head_clear(basis, shoulder)
	global_transform = Transform3D(basis, origin)
	_shake(delta)
	_publish_aim_ray(raw_look, pitch_offset)


## Hands the controller of the local player the line the reticle looks along: from the camera, along the view without the
## sway of the aim and the shake (the simulation adds its own sway to the direction the command carries).
func _publish_aim_ray(raw_look: Vector2, pitch_offset: float) -> void:
	var player := target.controller as PlayerController
	if player == null:
		return
	var view := Basis.from_euler(Vector3(clampf(raw_look.y + pitch_offset, -PI * 0.5, PI * 0.5), raw_look.x, 0.0))
	player.set_aim_ray(camera.global_position, view * Vector3.FORWARD, settings.aim_probe_mask, settings.aim_probe_distance, settings.aim_blocked_margin, settings.aim_blocked_every_ticks)


## Rotates the camera a little by a smooth noise (sines of unrelated frequencies) of amplitude trauma squared.
## Only the camera node turns: the rig and the look angles (what the unit reads) stay as they are.
func _shake(delta: float) -> void:
	if _trauma <= 0.0:
		var rest := Vector3(_view_extra_pitch, 0.0, 0.0)
		if camera.rotation != rest:
			camera.rotation = rest
		return
	_shake_clock += delta
	_trauma = maxf(0.0, _trauma - settings.shake_decay_per_second * delta)
	var amount: float = _trauma * _trauma * deg_to_rad(settings.shake_max_degrees)
	if mode == Mode.FIRST_PERSON:
		amount *= settings.shake_first_person_scale
	if preferences != null:
		amount *= preferences.camera_shake_intensity
	var t: float = _shake_clock * settings.shake_frequency
	camera.rotation = Vector3(_view_extra_pitch + sin(t * 1.0 + 0.7) * amount, sin(t * 1.31 + 2.1) * amount, sin(t * 0.83 + 4.2) * amount * 0.5)


## How far to the side the camera can sit: the same sphere as the arm is swept from the pivot to
## the shoulder (whatever way the player looks), so a wall to the side shortens the offset before
## the arm goes back (the arm only checks behind the shoulder). A pivot already inside something
## (a wall closer than the sphere) puts the shoulder on the pivot. The offset shrinks at most
## `shoulder_shrink_speed` metres per second (a trunk next to the pivot does not make the camera
## jump) and grows back at `shoulder_return_speed`.
func _shoulder_distance(pivot: Vector3, basis: Basis, delta: float) -> float:
	var wanted := settings.shoulder_offset
	var side := basis.x * float(settings.shoulder_side)
	var space := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _arm.shape
	query.transform = Transform3D(Basis.IDENTITY, pivot)
	query.motion = side * wanted
	query.collision_mask = settings.collision_mask
	query.margin = settings.collision_margin
	var allowed := wanted
	if _touches_on_side(space, query, side):
		allowed = 0.0 # cast_motion ignores what the shape already overlaps
	else:
		var fractions := space.cast_motion(query)
		if fractions.size() == 2:
			allowed = wanted * fractions[0]
	if _shoulder < 0.0:
		_shoulder = allowed
	elif allowed <= _shoulder:
		_shoulder = maxf(allowed, _shoulder - settings.shoulder_shrink_speed * delta)
	else:
		_shoulder = minf(allowed, _shoulder + settings.shoulder_return_speed * delta)
	return _shoulder


## True when something the sphere already overlaps lies on the `side` of its centre (an obstacle on
## the other side does not stop the shoulder).
func _touches_on_side(space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D, side: Vector3) -> bool:
	var contacts := space.collide_shape(query, 8)
	for i: int in range(0, contacts.size() - 1, 2):
		if (contacts[i + 1] - query.transform.origin).dot(side) > 0.0:
			return true
	return false


## The arm is cut by a plain ray as well: when the pivot is already within a sphere radius of a
## wall the sphere sweep of the spring arm ignores that wall, and the camera would end up behind it.
func _limit_arm(origin: Vector3, basis: Basis, lateral: float) -> void:
	var back := basis.z
	var shoulder := origin + basis.x * float(settings.shoulder_side) * lateral
	var query := PhysicsRayQueryParameters3D.create(shoulder, shoulder + back * (settings.arm_length + settings.collision_radius), settings.collision_mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var length := settings.arm_length
	if not hit.is_empty():
		length = clampf(shoulder.distance_to(hit.get("position", shoulder) as Vector3) - settings.collision_radius - settings.collision_margin, 0.0, settings.arm_length)
	var aim_length: float = ranged_arm_length()
	_arm.spring_length = lerpf(length, minf(length, aim_length), _aim) if _aim > 0.0 else length


## A wall behind the archer shortens the arm and brings the camera against the head: the head would dissolve under the proximity fade
## (ProximityFade), which the aim never allows (the head stays whole, docs/TECH.md 5.6). While aiming the camera keeps at least
## `aim_head_clearance` from the middle of the head: first by going farther to the side (up to `side_room`, what the sphere sweep to
## the side allows), then, when that is not enough either (walls on both sides and behind), by the pivot going forward. The effect
## comes in with the blend into the aim. Returns the shift of the pivot (zero unless the sides are closed too); the side is set here.
func _keep_head_clear(basis: Basis, side_room: float) -> Vector3:
	var wanted := settings.aim_head_clearance * _aim
	var above := lerpf(settings.pivot_above_head, settings.aim_pivot_above_head, _aim) # the head centre is this far under the pivot
	var lateral := absf(_arm.position.x)
	var behind := _arm.spring_length
	var reach := (basis.z * behind + Vector3.UP * above).length()
	if reach >= wanted:
		return Vector3.ZERO
	# The distance from the head to the camera is sqrt(lateral^2 + reach^2): farther to the side.
	var needed := sqrt(wanted * wanted - reach * reach)
	lateral = maxf(lateral, minf(needed, maxf(side_room, lateral)))
	_arm.position.x = float(settings.shoulder_side) * lateral
	if lateral >= needed - 0.0001:
		return Vector3.ZERO
	# The sides are closed: the pivot goes forward until the camera is `wanted` from the head, `t` metres behind it (negative: before).
	var rest := sqrt(maxf(wanted * wanted - lateral * lateral, 0.0))
	var zy := basis.z.y
	var t := -above * zy - sqrt(maxf(above * above * zy * zy - above * above + rest * rest, 0.0))
	return -basis.z * maxf(behind - t, 0.0)


## The distance behind the line of the arrow the camera takes while aiming (UnitRanged.aim_camera_distance of the weapon).
func ranged_arm_length() -> float:
	var data := target.equipment.active_ranged() if target != null else null
	return data.aim_camera_distance if data != null else settings.arm_length


func aim_amount() -> float:
	return _aim


func _look_angles() -> Vector2:
	if settings.use_live_look and target.controller != null and target.controller.is_local_player():
		var live := target.controller.live_look()
		if is_finite(live.x) and is_finite(live.y):
			return live
	return Vector2(target.look_yaw, target.look_pitch)


func _set_first_person(first: bool) -> void:
	if target != null and is_instance_valid(target) and target.visual != null and target.visual.has_method("set_first_person"):
		target.visual.call("set_first_person", first)
