class_name InputSettings
extends Resource
## Technical feel of the controls, for every device (docs/TECH.md 5.5). The default resource is
## game/data/input/input_settings.tres. Nothing here changes what a command means: the same
## UnitCommand comes out of a mouse and of a gamepad, only the way it is read differs.

const DEFAULT_PATH: String = "res://game/data/input/input_settings.tres"

static var _default: InputSettings

@export_group("Sticks")
## Left stick: movement. The length of the result is the pace (the unit scales its speed by it).
@export var move_stick: StickProfile
## Right stick: camera. A response curve above 1 gives a fine aim around the centre.
@export var look_stick: StickProfile

@export_group("Triggers")
## An analog trigger counts as pressed from this travel (0..1) and as released under
## `trigger_release_threshold` (lower: the gap is the hysteresis that keeps a held heavy attack or
## the guard steady when the reading wobbles around one value). The press threshold is also given to
## the InputMap for every action bound to a trigger axis (InputDeviceService.refresh_input_map).
@export_range(0.05, 0.95, 0.01) var trigger_press_threshold: float = 0.4:
	set(value):
		trigger_press_threshold = value
		emit_changed()
@export_range(0.0, 0.9, 0.01) var trigger_release_threshold: float = 0.3:
	set(value):
		trigger_release_threshold = value
		emit_changed()

@export_group("Camera acceleration")
## Optional acceleration of the right stick camera (OFF: the developer does not want it for now):
## after `acceleration_delay` seconds with the stick pushed past `acceleration_engage` (shaped
## length), the speed grows to `acceleration_max_multiplier` over `acceleration_ramp` seconds. Back
## below the threshold it drops at once. No aim assist. The turning speeds are player preferences
## (PlayerPreferences), not here.
@export var acceleration_enabled: bool = false
@export_range(0.1, 1.0, 0.01) var acceleration_engage: float = 0.9
@export var acceleration_delay: float = 0.2
@export var acceleration_ramp: float = 0.5
@export_range(1.0, 4.0, 0.05) var acceleration_max_multiplier: float = 1.6

@export_group("Last used device")
## A stick must be pushed this far (raw) to count as the player picking up the gamepad: a stick
## that drifts slightly does not flip the on-screen prompts.
@export_range(0.1, 1.0, 0.01) var gamepad_axis_switch: float = 0.5
## The mouse must move this many pixels in one event to count as the player using it.
@export var mouse_switch_distance: float = 3.0
## After a switch, the device cannot change again before this many seconds: a stick held while a
## key is tapped (F6 to F10 in the duel) would otherwise make the prompts flicker.
@export var device_switch_delay: float = 0.3


## The shared default resource (loaded once).
static func default() -> InputSettings:
	if _default == null:
		_default = load(DEFAULT_PATH) as InputSettings
		if _default == null:
			push_warning("InputSettings: %s missing, using built-in values" % DEFAULT_PATH)
			_default = InputSettings.new()
	return _default


func get_move_stick() -> StickProfile:
	if move_stick == null:
		move_stick = StickProfile.new()
	return move_stick


func get_look_stick() -> StickProfile:
	if look_stick == null:
		look_stick = StickProfile.new()
		look_stick.response_exponent = 2.0
	return look_stick


## Sets the press threshold of every action that has a trigger axis binding.
func apply_to_input_map() -> void:
	for action: StringName in InputMap.get_actions():
		for event: InputEvent in InputMap.action_get_events(action):
			var motion := event as InputEventJoypadMotion
			if motion != null and (motion.axis == JOY_AXIS_TRIGGER_LEFT or motion.axis == JOY_AXIS_TRIGGER_RIGHT):
				InputMap.action_set_deadzone(action, trigger_press_threshold)
				break
