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
@export_group("Third person")
@export var arm_length: float = 3.2
@export var shoulder_offset: float = 0.55
@export var pivot_height: float = 1.5
@export var third_person_fov: float = 72.0
@export_flags_3d_physics var collision_mask: int = 3
@export var collision_radius: float = 0.25
@export_group("First person")
@export var first_person_fov: float = 85.0
@export_group("Look")
@export var use_live_look: bool = true

var camera: Camera3D
var _arm: SpringArm3D


func _ready() -> void:
	top_level = true
	_arm = SpringArm3D.new()
	_arm.name = "SpringArm"
	var probe := SphereShape3D.new()
	probe.radius = collision_radius
	_arm.shape = probe
	_arm.collision_mask = collision_mask
	_arm.margin = 0.05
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
	_arm.spring_length = 0.0 if first else arm_length
	camera.fov = first_person_fov if first else third_person_fov
	_set_first_person(first)
	mode_changed.emit(mode)


func toggle_mode() -> void:
	set_mode(Mode.THIRD_PERSON if mode == Mode.FIRST_PERSON else Mode.FIRST_PERSON)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_view"):
		toggle_mode()


func _process(_delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	var look := _look_angles()
	var basis := Basis.from_euler(Vector3(look.y, look.x, 0.0))
	var origin: Vector3
	if mode == Mode.FIRST_PERSON:
		var head := target.get_socket(&"head")
		origin = head.get_global_transform_interpolated().origin if head != null \
				else target.get_global_transform_interpolated().origin + Vector3(0.0, 1.6, 0.0)
		_arm.position = Vector3.ZERO
	else:
		var base := target.get_global_transform_interpolated().origin
		var head := target.get_socket(&"head")
		var height := pivot_height
		if head != null:
			height = head.position.y - 0.12
		origin = base + Vector3(0.0, height, 0.0)
		_arm.position = Vector3(shoulder_offset, 0.0, 0.0)
	global_transform = Transform3D(basis, origin)


func _look_angles() -> Vector2:
	if use_live_look and target.controller != null and target.controller.is_local_player():
		var live := target.controller.live_look()
		if is_finite(live.x) and is_finite(live.y):
			return live
	return Vector2(target.look_yaw, target.look_pitch)


func _set_first_person(first: bool) -> void:
	if target != null and is_instance_valid(target) and target.visual.has_method("set_first_person"):
		target.visual.call("set_first_person", first)
