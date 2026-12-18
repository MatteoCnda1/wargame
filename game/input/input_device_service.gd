class_name InputDeviceService
extends Node
## Remembers which kind of device the player used last and tells the rest of the game when it
## changes. Registered as the `InputDevices` autoload. Presentation only (on-screen key prompts in
## phase 9, menus): nothing in the simulation reads it, so it can never change a UnitCommand.
##
## Any key, mouse button or real mouse motion = keyboard and mouse. Any gamepad button, or a stick
## or trigger pushed past `InputSettings.gamepad_axis_switch` = gamepad. The events are read before
## the UI gets them (`_input`), so a focused menu does not hide them.

enum Device { KEYBOARD_MOUSE, GAMEPAD }

signal device_changed(device: Device)
## The game window gained or lost the focus (a gamepad keeps sending while the window is behind another).
signal focus_changed(focused: bool)

var last_device: Device = Device.KEYBOARD_MOUSE
## Id of the gamepad that was used last (-1 until one was used).
var last_gamepad_id: int = -1
var settings: InputSettings
## False while another window has the focus: the player controller then ignores every input, so a
## unit does not walk around during an alt-tab because a stick was left pushed.
var window_focused: bool = true
## Tests: a fake clock in milliseconds (-1 = the real one).
var clock_msec_override: int = -1
var _last_switch_msec: int = -1000000000


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if settings == null:
		settings = InputSettings.default()
	refresh_input_map()
	if not settings.changed.is_connected(refresh_input_map):
		settings.changed.connect(refresh_input_map)
	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)


func _input(event: InputEvent) -> void:
	note_event(event)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		set_window_focused(what == NOTIFICATION_APPLICATION_FOCUS_IN)


func set_window_focused(focused: bool) -> void:
	if focused == window_focused:
		return
	window_focused = focused
	focus_changed.emit(focused)


## Gives the trigger threshold of the settings to the InputMap for every trigger action. Called at
## start, whenever the settings change, and by whoever changes the bindings (the future rebinding
## screen): the InputMap has no signal for that.
func refresh_input_map() -> void:
	if settings != null:
		settings.apply_to_input_map()


## Looks at one event and switches the device if it says so. Public so that tests and replays can
## feed it directly.
func note_event(event: InputEvent) -> void:
	var cfg := settings if settings != null else InputSettings.default()
	var key := event as InputEventKey
	if key != null:
		if key.pressed and not key.echo:
			_set_device(Device.KEYBOARD_MOUSE)
		return
	var click := event as InputEventMouseButton
	if click != null:
		if click.pressed:
			_set_device(Device.KEYBOARD_MOUSE)
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		if motion.screen_relative.length() >= cfg.mouse_switch_distance:
			_set_device(Device.KEYBOARD_MOUSE)
		return
	var pad_button := event as InputEventJoypadButton
	if pad_button != null:
		if pad_button.pressed:
			last_gamepad_id = pad_button.device
			_set_device(Device.GAMEPAD)
		return
	var pad_axis := event as InputEventJoypadMotion
	if pad_axis != null and absf(pad_axis.axis_value) >= cfg.gamepad_axis_switch:
		last_gamepad_id = pad_axis.device
		_set_device(Device.GAMEPAD)


func is_gamepad() -> bool:
	return last_device == Device.GAMEPAD


func _now() -> int:
	return clock_msec_override if clock_msec_override >= 0 else Time.get_ticks_msec()


func _set_device(device: Device, force: bool = false) -> void:
	if device == last_device:
		return
	var cfg := settings if settings != null else InputSettings.default()
	var now := _now()
	if not force and now - _last_switch_msec < int(cfg.device_switch_delay * 1000.0):
		return # just switched: ignore the flicker
	_last_switch_msec = now
	last_device = device
	device_changed.emit(device)


## The gamepad that was in use is unplugged: back to the keyboard and mouse (the prompts follow).
func _on_joy_connection_changed(id: int, connected: bool) -> void:
	if not connected and last_device == Device.GAMEPAD and id == last_gamepad_id:
		last_gamepad_id = -1
		_set_device(Device.KEYBOARD_MOUSE, true)
