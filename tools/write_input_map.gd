extends SceneTree
## Writes the [input] section of project.godot: the single source of the default bindings
## (keyboard-mouse and gamepad, GDD 11). Run it after changing the table:
##   godot --headless --path . --script res://tools/write_input_map.gd
## Keyboard keys are PHYSICAL keys (ZQSD on AZERTY = WASD on QWERTY). Gamepad names are Xbox's.
## Debug keys (F6 to F10, and F12 for the overlay) are not actions: they stay raw keys in the debug scenes.

const KM := "km"
const PAD := "pad"

# action: [keyboard-mouse binding, gamepad binding(s), dead zone]
# Keyboard-mouse: ["key", Key] or ["mouse", MouseButton]. Gamepad: ["button", JoyButton] or
# ["axis", JoyAxis, direction]. Several bindings per side are allowed (arrays of arrays).
func _table() -> Dictionary:
	return {
		# --- Movement and camera -----------------------------------------------------------
		"move_forward": [[["key", KEY_W]], [["axis", JOY_AXIS_LEFT_Y, -1.0]], 0.05],
		"move_back": [[["key", KEY_S]], [["axis", JOY_AXIS_LEFT_Y, 1.0]], 0.05],
		"move_left": [[["key", KEY_A]], [["axis", JOY_AXIS_LEFT_X, -1.0]], 0.05],
		"move_right": [[["key", KEY_D]], [["axis", JOY_AXIS_LEFT_X, 1.0]], 0.05],
		# The mouse looks through raw motion events, which an action cannot carry: no
		# keyboard-mouse binding here (see test_input_devices, LOOK_ACTIONS).
		"look_left": [[], [["axis", JOY_AXIS_RIGHT_X, -1.0]], 0.05],
		"look_right": [[], [["axis", JOY_AXIS_RIGHT_X, 1.0]], 0.05],
		"look_up": [[], [["axis", JOY_AXIS_RIGHT_Y, -1.0]], 0.05],
		"look_down": [[], [["axis", JOY_AXIS_RIGHT_Y, 1.0]], 0.05],
		# --- Combat ------------------------------------------------------------------------
		"attack": [[["mouse", MOUSE_BUTTON_LEFT]], [["axis", JOY_AXIS_TRIGGER_RIGHT, 1.0]], 0.4],
		"block": [[["mouse", MOUSE_BUTTON_RIGHT]], [["axis", JOY_AXIS_TRIGGER_LEFT, 1.0]], 0.4],
		"dodge": [[["key", KEY_ALT]], [["button", JOY_BUTTON_B]], 0.2],
		# In a bind (docs/TECH.md 5.13): the three choices. They share the physical buttons of the attack (force: you press on), the dodge (break: you
		# step back) and the jump (disengage: the step that changes the line) because those mean nothing while the blades are bound; each is its own
		# action, so each is remapped alone.
		"bind_force": [[["mouse", MOUSE_BUTTON_LEFT]], [["axis", JOY_AXIS_TRIGGER_RIGHT, 1.0]], 0.4],
		"bind_disengage": [[["key", KEY_SPACE]], [["button", JOY_BUTTON_A]], 0.2],
		"bind_break": [[["key", KEY_ALT]], [["button", JOY_BUTTON_B]], 0.2],
		# --- Body --------------------------------------------------------------------------
		"jump": [[["key", KEY_SPACE]], [["button", JOY_BUTTON_A]], 0.2],
		"sprint": [[["key", KEY_SHIFT]], [["button", JOY_BUTTON_LEFT_STICK]], 0.2],
		"crouch": [[["key", KEY_CTRL]], [["button", JOY_BUTTON_RIGHT_STICK]], 0.2],
		# On the gamepad the pace is the tilt of the stick: no toggle (see test_input_devices).
		"walk_toggle": [[["key", KEY_CAPSLOCK]], [], 0.2],
		"toggle_view": [[["key", KEY_V]], [["button", JOY_BUTTON_Y]], 0.2],
		"interact": [[["key", KEY_E]], [["button", JOY_BUTTON_X]], 0.2],
		# Weapon change: sword and shield, bow, crossbow, in that order. The keys 1 to 7 are the orders' (GDD 11), so the
		# keyboard uses the mouse wheel (down = next, up = previous); the d-pad alone is the squads', so the gamepad
		# uses RB + d-pad (the same modifier as the skills: the controller reads `weapon_*` from the d-pad only while
		# `skill_modifier` is held).
		"weapon_next": [[["mouse", MOUSE_BUTTON_WHEEL_DOWN]], [["button", JOY_BUTTON_DPAD_RIGHT]], 0.2],
		"weapon_prev": [[["mouse", MOUSE_BUTTON_WHEEL_UP]], [["button", JOY_BUTTON_DPAD_LEFT]], 0.2],
		"pause_menu": [[["key", KEY_ESCAPE]], [["button", JOY_BUTTON_START]], 0.2],
		# --- Menus (docs/TECH.md 5.14): the engine's defaults leave the gamepad buttons out of these two in this project, so
		# they are listed in full here (a binding made at run time is lost when the settings are reloaded). In play A is the
		# jump and B the dodge; the menus only read them while a control has the focus or the tree is paused.
		"ui_accept": [[["key", KEY_ENTER], ["key", KEY_KP_ENTER], ["key", KEY_SPACE]], [["button", JOY_BUTTON_A]], 0.5],
		"ui_cancel": [[["key", KEY_ESCAPE]], [["button", JOY_BUTTON_B]], 0.5],
		# --- Future features: declared, no game code yet -------------------------------------
		# Skills: on the gamepad, hold the right bumper then X, Y or B (the controller will have to
		# ignore interact / toggle_view / dodge while the modifier is held).
		"skill_modifier": [[], [["button", JOY_BUTTON_RIGHT_SHOULDER]], 0.2],
		"skill_1": [[["key", KEY_Q]], [["button", JOY_BUTTON_X]], 0.2],
		"skill_2": [[["key", KEY_R]], [["button", JOY_BUTTON_Y]], 0.2],
		"skill_3": [[["key", KEY_F]], [["button", JOY_BUTTON_B]], 0.2],
		# Order wheel: hold, then choose with the mouse or the right stick.
		"order_wheel": [[["key", KEY_C]], [["button", JOY_BUTTON_LEFT_SHOULDER]], 0.2],
		# Squads: F1 to F4 and the d-pad (clockwise from up), F5 on the keyboard only.
		"squad_1": [[["key", KEY_F1]], [["button", JOY_BUTTON_DPAD_UP]], 0.2],
		"squad_2": [[["key", KEY_F2]], [["button", JOY_BUTTON_DPAD_RIGHT]], 0.2],
		"squad_3": [[["key", KEY_F3]], [["button", JOY_BUTTON_DPAD_DOWN]], 0.2],
		"squad_4": [[["key", KEY_F4]], [["button", JOY_BUTTON_DPAD_LEFT]], 0.2],
		# A fifth squad (GDD 11): the d-pad has four directions, so F5 is keyboard only.
		"squad_5": [[["key", KEY_F5]], [], 0.2],
		"tactical_view": [[["key", KEY_TAB]], [["button", JOY_BUTTON_BACK]], 0.2],
		# --- Tactical view (docs/TECH.md 5.8). The left stick and WASD pan the camera (move_*), the right stick is the
		# cursor (look_*), and the fast pan is its own held button (tactical_boost: Shift / B), not the left stick's click, which
		# cannot be held while the stick is tilted. Wheel notches are counted from events, not polled: the wheel has its
		# own actions, apart from the analog zoom of the triggers and of PageUp / PageDown. Rotating and tilting have
		# keys only: the gamepad turns the view with the orbit button (RB) held and the right stick.
		"tactical_click": [[["mouse", MOUSE_BUTTON_LEFT]], [["button", JOY_BUTTON_A]], 0.2],
		"tactical_zoom_in": [[["key", KEY_PAGEUP]], [["axis", JOY_AXIS_TRIGGER_RIGHT, 1.0]], 0.4],
		"tactical_zoom_out": [[["key", KEY_PAGEDOWN]], [["axis", JOY_AXIS_TRIGGER_LEFT, 1.0]], 0.4],
		"tactical_wheel_in": [[["mouse", MOUSE_BUTTON_WHEEL_UP]], [], 0.2],
		"tactical_wheel_out": [[["mouse", MOUSE_BUTTON_WHEEL_DOWN]], [], 0.2],
		"tactical_rotate_left": [[["key", KEY_Q]], [], 0.2],
		"tactical_rotate_right": [[["key", KEY_E]], [], 0.2],
		"tactical_tilt_up": [[["key", KEY_HOME]], [], 0.2],
		"tactical_tilt_down": [[["key", KEY_END]], [], 0.2],
		"tactical_orbit": [[["mouse", MOUSE_BUTTON_MIDDLE]], [["button", JOY_BUTTON_RIGHT_SHOULDER]], 0.2],
		"tactical_boost": [[["key", KEY_SHIFT]], [["button", JOY_BUTTON_B]], 0.2],
	}


func _initialize() -> void:
	var table := _table()
	# Drop every existing action first (a renamed action must not linger).
	for setting: Dictionary in ProjectSettings.get_property_list():
		var setting_name: String = setting.get("name", "")
		if setting_name.begins_with("input/") and not setting_name.begins_with("input/ui_"):
			ProjectSettings.set_setting(setting_name, null)
	for action: String in table:
		var entry: Array = table[action]
		var events: Array = []
		for binding: Array in (entry[0] as Array) + (entry[1] as Array):
			events.append(_event(binding))
		ProjectSettings.set_setting("input/" + action, {"deadzone": entry[2], "events": events})
	# ProjectSettings.save() would rewrite the whole file from the loaded state and drop sections
	# the engine does not keep (shader globals, ...): write the [input] section into a scratch file
	# and swap only that section in project.godot.
	var scratch := "user://input_section.godot"
	var err := ProjectSettings.save_custom(scratch)
	if err != OK:
		push_error("save_custom failed: %d" % err)
		quit(1)
		return
	var written := FileAccess.get_file_as_string(scratch)
	var start := written.find("[input]")
	if start < 0:
		push_error("no [input] section written")
		quit(1)
		return
	var end := written.find("\n[", start + 1)
	var section := written.substr(start, end - start if end >= 0 else -1).strip_edges(false, true) + "\n"
	var path := ProjectSettings.globalize_path("res://project.godot")
	var text := FileAccess.get_file_as_string(path)
	var old_start := text.find("\n[input]\n")
	if text.is_empty() or old_start < 0:
		push_error("project.godot is unreadable or has no [input] section: nothing written")
		quit(1)
		return
	old_start += 1
	var old_end := text.find("\n[", old_start + 1)
	var rebuilt := text.substr(0, old_start) + section
	if old_end >= 0:
		rebuilt += text.substr(old_end)
	# Write next to the real file then rename: an interrupted run cannot leave a half-written project.godot.
	var temp_path := path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_error("cannot write %s (error %d)" % [temp_path, FileAccess.get_open_error()])
		quit(1)
		return
	file.store_string(rebuilt)
	file.close()
	var rename_error := DirAccess.rename_absolute(temp_path, path)
	if rename_error != OK:
		push_error("cannot replace project.godot (error %d), the new text is in %s" % [rename_error, temp_path])
		quit(1)
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(scratch))
	print("Wrote %d actions into project.godot" % table.size())
	quit(0)


func _event(binding: Array) -> InputEvent:
	match binding[0]:
		"key":
			var key := InputEventKey.new()
			key.device = -1
			key.physical_keycode = binding[1] as Key
			return key
		"mouse":
			var click := InputEventMouseButton.new()
			click.device = -1
			click.button_index = binding[1] as MouseButton
			click.pressed = true
			return click
		"button":
			var button := InputEventJoypadButton.new()
			button.device = -1
			button.button_index = binding[1] as JoyButton
			button.pressed = true
			return button
		"axis":
			var axis := InputEventJoypadMotion.new()
			axis.device = -1
			axis.axis = binding[1] as JoyAxis
			axis.axis_value = binding[2]
			return axis
	return null
