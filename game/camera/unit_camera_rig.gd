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

var camera: Camera3D
var _arm: SpringArm3D
## Current distance of the pivot to the shoulder (shrinks at once next to a wall, grows back slowly).
var _shoulder: float = -1.0


func _ready() -> void:
	top_level = true
	if settings == null:
		settings = load("res://game/data/camera/unit_camera.tres") as UnitCameraSettings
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
	camera.near = 0.05
	camera.far = 4000.0
	_arm.add_child(camera)
	camera.current = true
	set_mode(mode)


func set_target(new_target: Unit) -> void:
	_set_first_person(false)
	target = new_target
	_set_first_person(mode == Mode.FIRST_PERSON)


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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_view"):
		toggle_mode()


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var look := _look_angles()
	var pitch_offset := 0.0 if mode == Mode.FIRST_PERSON else deg_to_rad(settings.pitch_offset_degrees)
	var basis := Basis.from_euler(Vector3(clampf(look.y + pitch_offset, -PI * 0.5, PI * 0.5), look.x, 0.0))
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
		origin = base + Vector3(0.0, height + settings.pivot_above_head, 0.0)
		_arm.position = Vector3(float(settings.shoulder_side) * _shoulder_distance(origin, basis, delta), 0.0, 0.0)
	global_transform = Transform3D(basis, origin)


## How far to the side the camera can sit: a ray from the pivot to the shoulder shortens the
## offset next to a wall, before the arm goes back (the arm only checks behind the shoulder).
func _shoulder_distance(pivot: Vector3, basis: Basis, delta: float) -> float:
	var wanted := settings.shoulder_offset
	var side := basis.x * float(settings.shoulder_side)
	var reach := wanted + settings.wall_clearance
	var query := PhysicsRayQueryParameters3D.create(pivot, pivot + side * reach, settings.collision_mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var allowed := wanted
	if not hit.is_empty():
		allowed = clampf(pivot.distance_to(hit.get("position", pivot) as Vector3) - settings.wall_clearance, 0.0, wanted)
	if _shoulder < 0.0 or allowed <= _shoulder:
		_shoulder = allowed
	else:
		_shoulder = minf(allowed, _shoulder + settings.shoulder_return_speed * delta)
	return _shoulder


func _look_angles() -> Vector2:
	if settings.use_live_look and target.controller != null and target.controller.is_local_player():
		var live := target.controller.live_look()
		if is_finite(live.x) and is_finite(live.y):
			return live
	return Vector2(target.look_yaw, target.look_pitch)


func _set_first_person(first: bool) -> void:
	if target != null and is_instance_valid(target) and target.visual.has_method("set_first_person"):
		target.visual.call("set_first_person", first)
