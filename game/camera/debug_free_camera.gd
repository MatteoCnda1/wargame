class_name DebugFreeCamera
extends Camera3D
## Free-fly debug camera.
## Hold the right mouse button to look around. Movement uses physical key
## positions, so WASD on QWERTY is ZQSD on AZERTY. E / Q (A on AZERTY) move up / down.
## Mouse wheel changes the base speed.

@export var base_speed: float = 10.0
@export var fast_multiplier: float = 5.0
@export var slow_multiplier: float = 0.2
@export var mouse_sensitivity: float = 0.002
@export var min_speed: float = 1.0
@export var max_speed: float = 500.0
@export var wheel_speed_step: float = 1.25

@export_group("Physical keys")
@export var key_forward: Key = KEY_W
@export var key_back: Key = KEY_S
@export var key_left: Key = KEY_A
@export var key_right: Key = KEY_D
@export var key_up: Key = KEY_E
@export var key_down: Key = KEY_Q
@export var key_fast: Key = KEY_SHIFT
@export var key_slow: Key = KEY_CTRL

var _yaw: float = 0.0
var _pitch: float = 0.0


func _ready() -> void:
	_yaw = rotation.y
	_pitch = rotation.x


func _unhandled_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		_handle_mouse_button(button)
		return
	var motion := event as InputEventMouseMotion
	if motion != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= motion.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - motion.relative.y * mouse_sensitivity, -PI / 2.0 + 0.01, PI / 2.0 - 0.01)
		rotation = Vector3(_pitch, _yaw, 0.0)


func _process(delta: float) -> void:
	var input_dir := Vector3(
		_axis(key_right, key_left),
		_axis(key_up, key_down),
		_axis(key_back, key_forward))
	if input_dir == Vector3.ZERO:
		return
	var speed := base_speed
	if Input.is_physical_key_pressed(key_fast):
		speed *= fast_multiplier
	elif Input.is_physical_key_pressed(key_slow):
		speed *= slow_multiplier
	# Planar movement follows the view direction; up / down stays in world space.
	var move := global_basis * Vector3(input_dir.x, 0.0, input_dir.z) + Vector3.UP * input_dir.y
	global_position += move.normalized() * speed * delta


func _handle_mouse_button(button: InputEventMouseButton) -> void:
	match button.button_index:
		MOUSE_BUTTON_RIGHT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if button.pressed else Input.MOUSE_MODE_VISIBLE
		MOUSE_BUTTON_WHEEL_UP when button.pressed:
			base_speed = clampf(base_speed * wheel_speed_step, min_speed, max_speed)
		MOUSE_BUTTON_WHEEL_DOWN when button.pressed:
			base_speed = clampf(base_speed / wheel_speed_step, min_speed, max_speed)


func _axis(positive: Key, negative: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))
