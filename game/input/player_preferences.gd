class_name PlayerPreferences
extends Resource
## What differs from one player to the next: mouse and stick sensitivity, inversion, field of view,
## camera distance and shoulder, hold or toggle for sprint and crouch, shake intensity.
## ONE Resource (game/data/input/player_preferences.tres), ONE access point:
##   var prefs := PlayerPreferences.current()      # the shared instance, loaded once
##   prefs.get_value(&"fov_third_person")          # read  (or prefs.fov_third_person)
##   prefs.set_value(&"fov_third_person", 90.0)    # write (clamped), emits `changed`
##   prefs.changed.connect(...)                    # the camera reacts at once, no scene restart
##   prefs.reset_to_defaults()
## Every reader looks at the values when it needs them or listens to `changed`, so a change is live.
## There is no menu and no file in user:// yet (phase 9: the options menu exposes these and saves
## them). Balance values of the game itself stay in the other .tres files.

enum HoldMode { HOLD, TOGGLE }

const DEFAULT_PATH: String = "res://game/data/input/player_preferences.tres"

static var _current: PlayerPreferences

@export_group("Mouse")
## Radians per pixel, horizontal and vertical.
@export var mouse_sensitivity_x: float = 0.0022:
	set(value):
		mouse_sensitivity_x = maxf(value, 0.0)
		emit_changed()
@export var mouse_sensitivity_y: float = 0.0022:
	set(value):
		mouse_sensitivity_y = maxf(value, 0.0)
		emit_changed()
## Mouse up looks down.
@export var mouse_invert_y: bool = false:
	set(value):
		mouse_invert_y = value
		emit_changed()

@export_group("Gamepad camera")
## Turning speed of the right stick at full deflection, degrees per second.
@export var stick_speed_yaw_degrees: float = 200.0:
	set(value):
		stick_speed_yaw_degrees = maxf(value, 0.0)
		emit_changed()
@export var stick_speed_pitch_degrees: float = 130.0:
	set(value):
		stick_speed_pitch_degrees = maxf(value, 0.0)
		emit_changed()
## Stick up looks down.
@export var stick_invert_y: bool = false:
	set(value):
		stick_invert_y = value
		emit_changed()

@export_group("Camera")
## Vertical field of view in degrees. The unit camera applies them over UnitCameraSettings.
@export var fov_third_person: float = 72.0:
	set(value):
		fov_third_person = clampf(value, 30.0, 140.0)
		emit_changed()
@export var fov_first_person: float = 85.0:
	set(value):
		fov_first_person = clampf(value, 30.0, 140.0)
		emit_changed()
## Third person: distance of the camera behind the unit (metres).
@export var camera_distance: float = 3.0:
	set(value):
		camera_distance = clampf(value, 0.5, 12.0)
		emit_changed()
## Third person: +1 = over the right shoulder, -1 = over the left.
@export_range(-1, 1, 2) var shoulder_side: int = 1:
	set(value):
		shoulder_side = -1 if value < 0 else 1
		emit_changed()
## Strength of the camera shake (0 = none, 1 = as designed), read by `UnitCameraRig._shake`.
@export_range(0.0, 2.0, 0.05) var camera_shake_intensity: float = 1.0:
	set(value):
		camera_shake_intensity = clampf(value, 0.0, 2.0)
		emit_changed()

@export_group("Aiming")
## The cross at the centre of the screen with a bow or a crossbow in the hands. On for now; the options menu (phase 9)
## lets the player switch it off.
@export var show_reticle: bool = true:
	set(value):
		show_reticle = value
		emit_changed()

@export_group("Tactical view")
## Speed of the virtual cursor (gamepad) at full tilt, in window heights per second.
@export_range(0.2, 3.0, 0.05) var tactical_cursor_speed: float = 0.85:
	set(value):
		tactical_cursor_speed = clampf(value, 0.2, 3.0)
		emit_changed()
## Multiplier of the pan speed of the high camera (keys, left stick, edges of the window).
@export_range(0.25, 3.0, 0.05) var tactical_pan_speed: float = 1.0:
	set(value):
		tactical_pan_speed = clampf(value, 0.25, 3.0)
		emit_changed()
## Multiplier of the zoom speed (wheel notch and analog zoom).
@export_range(0.25, 3.0, 0.05) var tactical_zoom_speed: float = 1.0:
	set(value):
		tactical_zoom_speed = clampf(value, 0.25, 3.0)
		emit_changed()
## The view moves when the cursor touches the edge of the window.
@export var tactical_edge_scroll: bool = true:
	set(value):
		tactical_edge_scroll = value
		emit_changed()
## Gamepad: the virtual cursor is pulled lightly towards the units it passes over.
@export var tactical_cursor_magnet: bool = true:
	set(value):
		tactical_cursor_magnet = value
		emit_changed()
## Speed of the game during the tactical view (1 = real time, the default of GDD 14; below 1 = the optional slow motion,
## solo games only).
@export_range(0.1, 1.0, 0.05) var tactical_time_scale: float = 1.0:
	set(value):
		tactical_time_scale = clampf(value, 0.1, 1.0)
		emit_changed()

@export_group("Hold or toggle")
## Sprint and crouch: HOLD = while the button is down, TOGGLE = each press switches. Separate for
## the gamepad (usual habit for L3: toggle) and the keyboard (hold).
@export var sprint_mode_gamepad: HoldMode = HoldMode.TOGGLE:
	set(value):
		sprint_mode_gamepad = value
		emit_changed()
@export var sprint_mode_keyboard: HoldMode = HoldMode.HOLD:
	set(value):
		sprint_mode_keyboard = value
		emit_changed()
@export var crouch_mode_gamepad: HoldMode = HoldMode.TOGGLE:
	set(value):
		crouch_mode_gamepad = value
		emit_changed()
@export var crouch_mode_keyboard: HoldMode = HoldMode.HOLD:
	set(value):
		crouch_mode_keyboard = value
		emit_changed()


## The shared instance (loaded once, in memory).
static func current() -> PlayerPreferences:
	if _current == null:
		_current = load(DEFAULT_PATH) as PlayerPreferences
		if _current == null:
			push_warning("PlayerPreferences: %s missing, using the built-in defaults" % DEFAULT_PATH)
			_current = PlayerPreferences.new()
	return _current


## Names of every preference (what the options menu will list).
static func keys() -> Array[StringName]:
	var out: Array[StringName] = []
	for property: Dictionary in (PlayerPreferences as Script).get_script_property_list():
		if (int(property["usage"]) & PROPERTY_USAGE_STORAGE) != 0 and int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
			out.append(StringName(property["name"]))
	return out


func has_key(key: StringName) -> bool:
	return keys().has(key)


func get_value(key: StringName) -> Variant:
	if not has_key(key):
		push_warning("PlayerPreferences: unknown preference %s" % key)
		return null
	return get(key)


## False (and no change) for an unknown key or a value of the wrong type.
func set_value(key: StringName, value: Variant) -> bool:
	if not has_key(key):
		push_warning("PlayerPreferences: unknown preference %s" % key)
		return false
	if typeof(value) != typeof(get(key)) and not (typeof(value) == TYPE_INT and typeof(get(key)) == TYPE_FLOAT):
		push_warning("PlayerPreferences: %s expects a %s" % [key, type_string(typeof(get(key)))])
		return false
	set(key, value)
	return true


func reset_to_defaults() -> void:
	var defaults := PlayerPreferences.new()
	for key: StringName in keys():
		set(key, defaults.get(key))


func sprint_mode(device: int) -> HoldMode:
	return sprint_mode_gamepad if device == InputDeviceService.Device.GAMEPAD else sprint_mode_keyboard


func crouch_mode(device: int) -> HoldMode:
	return crouch_mode_gamepad if device == InputDeviceService.Device.GAMEPAD else crouch_mode_keyboard
