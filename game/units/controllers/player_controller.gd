class_name PlayerController
extends UnitController
## Reads the InputMap (physical keys, see GDD 11) and the mouse, and produces one command per tick.
## Actions: move_forward/back/left/right, attack, block, dodge, sprint, jump, crouch,
## walk_toggle (Caps Lock: switches between the run gait and the walk gait), toggle_view (camera).

@export var mouse_sensitivity: float = 0.0022
@export var max_pitch_degrees: float = 85.0
## Capture the mouse on start (ignored when running headless).
@export var capture_mouse: bool = true
## A menu (or a test) sets it: the unit stands still and every held button is released.
var menu_open: bool = false

var _yaw: float = 0.0
var _pitch: float = 0.0
var _initialized: bool = false
var _walk_mode: bool = false
## The attack button was reported as pressed and not yet as released.
var _attack_down: bool = false
## The click that gave the mouse back to the game is not an attack: ignored until released.
var _swallow_attack: bool = false


func on_attached(unit: Unit) -> void:
	_yaw = unit.look_yaw
	_pitch = unit.look_pitch
	_initialized = true
	if capture_mouse and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func on_detached(_unit: Unit) -> void:
	_initialized = false
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Back on its feet with a new facing: the mouse angles start from it, and a button held at the time
## of death is not a press.
func on_respawn(unit: Unit) -> void:
	_yaw = unit.look_yaw
	_pitch = unit.look_pitch
	_attack_down = false


func is_local_player() -> bool:
	return true


func live_look() -> Vector2:
	return Vector2(_yaw, _pitch) if _initialized else Vector2(NAN, NAN)


func _unhandled_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw = wrapf(_yaw - motion.relative.x * mouse_sensitivity, -PI, PI)
		var limit := deg_to_rad(max_pitch_degrees)
		_pitch = clampf(_pitch - motion.relative.y * mouse_sensitivity, -limit, limit)
		return
	if event.is_action_pressed("ui_cancel") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	var button := event as InputEventMouseButton
	if button != null and button.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE \
			and capture_mouse and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_swallow_attack = true
		get_viewport().set_input_as_handled()


func produce(unit: Unit, tick: int) -> UnitCommand:
	if not _initialized:
		_yaw = unit.look_yaw
		_pitch = unit.look_pitch
		_initialized = true
	if Input.is_action_just_pressed("walk_toggle"):
		_walk_mode = not _walk_mode
	var cmd := UnitCommand.new()
	cmd.tick = tick
	cmd.look_yaw = _yaw
	cmd.look_pitch = _pitch
	var captured := not menu_open and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name() == "headless")
	if not captured:
		# Menu / released mouse (Esc): the unit stands still. A button held at that moment is
		# released for the unit too, otherwise a light attack would keep charging into a heavy one.
		cmd.attack_released = _attack_down
		_attack_down = false
		return cmd
	cmd.move = Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	cmd.run = not _walk_mode
	cmd.sprint = Input.is_action_pressed("sprint")
	cmd.crouch = Input.is_action_pressed("crouch")
	cmd.jump = Input.is_action_just_pressed("jump")
	if _swallow_attack and not Input.is_action_pressed("attack"):
		_swallow_attack = false
	cmd.attack_pressed = Input.is_action_just_pressed("attack") and not _swallow_attack
	cmd.attack_released = Input.is_action_just_released("attack") \
			or (_attack_down and not cmd.attack_pressed and not Input.is_action_pressed("attack"))
	if cmd.attack_pressed:
		_attack_down = true
	if cmd.attack_released:
		_attack_down = false
	cmd.block = Input.is_action_pressed("block")
	if Input.is_action_just_pressed("dodge"):
		cmd.dodge = true
		cmd.dodge_direction = cmd.move # no direction held = step back
	return cmd
