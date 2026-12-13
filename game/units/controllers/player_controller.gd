class_name PlayerController
extends UnitController
## Reads the InputMap (physical keys and gamepad, see GDD 11) and the mouse, and produces one command
## per tick. The same command comes out of every device (docs/TECH.md 5.5).
## Actions: move_forward/back/left/right, look_left/right/up/down (right stick), attack, block,
## dodge, sprint, jump, crouch, walk_toggle (Caps Lock: switches between the run gait and the walk
## gait; on a gamepad the tilt of the stick sets the pace), toggle_view (camera), pause_menu.

@export var mouse_sensitivity: float = 0.0022
@export var max_pitch_degrees: float = 85.0
## Capture the mouse on start (ignored when running headless).
@export var capture_mouse: bool = true
## Sticks, triggers and camera speed of the gamepad. Null = game/data/input/input_settings.tres.
@export var input_settings: InputSettings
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
var _stick_look := StickLook.new()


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
	_stick_look.reset()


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
	# Esc or the gamepad's Start (never ui_cancel: it includes the B button, which is the dodge).
	if event.is_action_pressed("pause_menu"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			return
		if event is InputEventJoypadButton and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _can_capture_mouse():
			_recapture_mouse() # a gamepad player has no click to give the game back
			return
	var button := event as InputEventMouseButton
	if button != null and button.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _can_capture_mouse():
		_recapture_mouse()


func _can_capture_mouse() -> bool:
	return capture_mouse and DisplayServer.get_name() != "headless"


func _recapture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_swallow_attack = true
	get_viewport().set_input_as_handled()


## True when the unit may be driven: no menu, mouse captured (always true when headless).
func _is_active() -> bool:
	return not menu_open and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name() == "headless")


func _settings() -> InputSettings:
	return input_settings if input_settings != null else InputSettings.default()


## Right stick: turns the camera. Speed times the frame time, so the turn does not depend on the
## frame rate. Runs every frame (like the mouse) and not at the 60 Hz tick: the camera reads the
## result at once (`live_look`) and the tick samples it into the command.
func _process(delta: float) -> void:
	if not _initialized:
		return
	var raw := Vector2.ZERO
	if _is_active():
		raw = Input.get_vector("look_left", "look_right", "look_up", "look_down", 0.0)
	var turn := _stick_look.step(raw, delta, _settings())
	if turn == Vector2.ZERO:
		return
	_yaw = wrapf(_yaw + turn.x, -PI, PI)
	var limit := deg_to_rad(max_pitch_degrees)
	_pitch = clampf(_pitch + turn.y, -limit, limit)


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
	if not _is_active():
		# Menu / released mouse (Esc): the unit stands still. A button held at that moment is
		# released for the unit too, otherwise a light attack would keep charging into a heavy one.
		cmd.attack_released = _attack_down
		_attack_down = false
		return cmd
	# Raw stick (no action dead zone), then the dead zone and the curve of the settings. A key gives
	# a vector of length 1, which the curve leaves alone.
	cmd.move = _settings().get_move_stick().shape(Input.get_vector("move_left", "move_right", "move_back", "move_forward", 0.0))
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
