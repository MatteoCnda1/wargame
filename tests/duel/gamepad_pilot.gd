class_name GamepadPilot
extends Node
## Plays the duel through a SIMULATED gamepad: it injects joypad events with Input.parse_input_event,
## exactly what a real pad would send, and the real PlayerController, camera rig and duel AI do the
## rest. Used by the review video (tests/duel/gamepad_demo.tscn). No real pad is needed or read.
## It behaves like a person holding a pad: it turns with the right stick towards the opponent,
## walks with the left stick, and presses the triggers and buttons by the clock.
## Every tick it works out the wanted state of every axis and button, then sends only the changes.

const SWEEP_END: int = 150
const WALK_END: int = 330
const CYCLE: int = 420
const VIEW_TICKS: Array[int] = [1000, 1300]
const CROUCH_TICK: int = 1500
const DEVICE_ID: int = 0

@export var duel: DuelGreybox
@export var overlay: GamepadOverlay
@export var caption_label: Label
@export var settings: InputSettings

var tick: int = 0
var caption: String = ""
var _axes: Dictionary = {}
var _buttons: Dictionary = {}
var _want_axes: Dictionary = {}
var _want_buttons: Dictionary = {}


func _ready() -> void:
	if settings == null:
		settings = InputSettings.default()


func _physics_process(_delta: float) -> void:
	if duel == null or duel.player == null:
		return
	tick += 1
	_want_axes.clear()
	_want_buttons.clear()
	var player := duel.player
	var enemy := duel.dummy
	if player.is_dead or enemy.is_dead:
		caption = "(a fighter is down: the duel starts again)"
	else:
		_plan(player, enemy)
	_apply()
	if overlay != null:
		overlay.axes = _axes
		overlay.buttons = _buttons
	if caption_label != null and caption_label.text != caption:
		caption_label.text = caption


func _plan(player: Unit, enemy: Unit) -> void:
	var off := enemy.global_position - player.global_position
	var distance := Vector2(off.x, off.z).length()
	var yaw_error := wrapf(atan2(-off.x, -off.z) - player.look_yaw, -PI, PI)
	var move := Vector2.ZERO
	var look := Vector2.ZERO
	if tick < SWEEP_END:
		caption = "RIGHT STICK: camera"
		if tick < 45:
			look = Vector2(0.65, 0.0)
		elif tick < 90:
			look = Vector2(-0.65, 0.0)
		elif tick < 120:
			look = Vector2(0.0, -0.6)
		else:
			look = Vector2(0.0, 0.6)
	elif tick < WALK_END:
		look = _recentre(player, yaw_error)
		if tick < 210:
			caption = "LEFT STICK: half tilt = walking pace"
			move = Vector2(0.0, -0.5)
		elif tick < 270:
			caption = "LEFT STICK: full tilt = running pace"
			move = Vector2(0.0, -1.0)
		else:
			caption = "L3 (click left stick): sprint"
			move = Vector2(0.0, -1.0)
			_want_buttons[JOY_BUTTON_LEFT_STICK] = true
	else:
		look = _recentre(player, yaw_error)
		move = _fight(player, distance)
	_want_axes[JOY_AXIS_LEFT_X] = move.x
	_want_axes[JOY_AXIS_LEFT_Y] = move.y
	_want_axes[JOY_AXIS_RIGHT_X] = look.x
	_want_axes[JOY_AXIS_RIGHT_Y] = look.y


## The pilot's fighting routine: walks up to the opponent, then a fixed cycle of blows, guard and dodges.
func _fight(player: Unit, distance: float) -> Vector2:
	var move := Vector2.ZERO
	var phase := (tick - WALK_END) % CYCLE
	var busy := player.combat_state != Unit.CombatState.IDLE and player.combat_state != Unit.CombatState.BLOCKING
	caption = ""
	if distance > 1.9 and not busy:
		move = Vector2(0.0, -0.85)
		caption = "LEFT STICK: walk up to the opponent"
	elif distance < 1.1 and not busy:
		move = Vector2(0.0, 0.6)
	for view_tick: int in VIEW_TICKS:
		if tick >= view_tick and tick < view_tick + 6:
			_want_buttons[JOY_BUTTON_Y] = true
			caption = "Y: first / third person"
	if tick >= CROUCH_TICK and tick < CROUCH_TICK + 60:
		_want_buttons[JOY_BUTTON_RIGHT_STICK] = true
		caption = "R3 (click right stick): crouch"
		return Vector2.ZERO
	if phase < 100:
		if phase % 34 < 6:
			_want_axes[JOY_AXIS_TRIGGER_RIGHT] = 1.0
		caption = "RIGHT TRIGGER: tap = light attack (chain of three)"
	elif phase >= 120 and phase < 200:
		_want_axes[JOY_AXIS_TRIGGER_LEFT] = 1.0
		caption = "LEFT TRIGGER: block"
	elif phase >= 215 and phase < 222:
		_want_buttons[JOY_BUTTON_B] = true
		move = Vector2(-1.0, 0.0)
		caption = "B + left stick: dodge to the side"
	elif phase >= 250 and phase < 345:
		# A gradual squeeze, held past the heavy threshold, then released.
		_want_axes[JOY_AXIS_TRIGGER_RIGHT] = minf(1.0, 0.3 + float(phase - 250) * 0.05)
		caption = "RIGHT TRIGGER held: heavy attack"
	elif phase >= 360 and phase < 367:
		_want_buttons[JOY_BUTTON_B] = true
		move = Vector2(0.0, 1.0)
		caption = "B + stick back: dodge backwards"
	elif phase >= 395 and phase < 401:
		_want_buttons[JOY_BUTTON_A] = true
		caption = "A: jump"
	return move


## Right stick that turns the unit towards `yaw_error` (radians, positive = to the left), plus a pull
## of the view back to level. The stick value is the inverse of the dead zone and the curve, so that
## the turn is about what is needed in a quarter of a second. It is what a person does with a thumb.
func _recentre(player: Unit, yaw_error: float) -> Vector2:
	var result := Vector2.ZERO
	var profile := settings.get_look_stick()
	if absf(yaw_error) > deg_to_rad(1.5):
		var wanted := clampf(absf(yaw_error) * 4.0 / deg_to_rad(PlayerPreferences.current().stick_speed_yaw_degrees), 0.0, 1.0)
		var length := profile.inner_deadzone + pow(wanted, 1.0 / profile.response_exponent) * (1.0 - profile.outer_deadzone - profile.inner_deadzone)
		result.x = -signf(yaw_error) * clampf(length, 0.0, 1.0)
	if absf(player.look_pitch) > deg_to_rad(2.0):
		var wanted_pitch := clampf(absf(player.look_pitch) * 4.0 / deg_to_rad(PlayerPreferences.current().stick_speed_pitch_degrees), 0.0, 1.0)
		var length_pitch := profile.inner_deadzone + pow(wanted_pitch, 1.0 / profile.response_exponent) * (1.0 - profile.outer_deadzone - profile.inner_deadzone)
		result.y = signf(player.look_pitch) * clampf(length_pitch, 0.0, 1.0) # looking up: push the stick down
	return result


## Sends the events that bring the simulated pad to the wanted state.
func _apply() -> void:
	for axis: int in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		var value: float = _want_axes.get(axis, 0.0)
		if absf(float(_axes.get(axis, 0.0)) - value) > 0.0001:
			_axes[axis] = value
			var event := InputEventJoypadMotion.new()
			event.device = DEVICE_ID
			event.axis = axis as JoyAxis
			event.axis_value = value
			Input.parse_input_event(event)
	for button: int in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		var down: bool = _want_buttons.get(button, false)
		if bool(_buttons.get(button, false)) != down:
			_buttons[button] = down
			var event := InputEventJoypadButton.new()
			event.device = DEVICE_ID
			event.button_index = button as JoyButton
			event.pressed = down
			Input.parse_input_event(event)
