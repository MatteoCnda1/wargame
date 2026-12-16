class_name UiInput
extends RefCounted
## Makes sure the interface actions answer the gamepad (docs/TECH.md 5.12): A confirms (`ui_accept`) and B goes back
## (`ui_cancel`). The engine's defaults are not always loaded with the gamepad buttons (headless runs, projects that
## redefine the actions), and the project never lists `ui_*` in its input table (`write_input_map.gd`). In play these
## two buttons are `jump` and `dodge`: they only reach the interface while a menu holds the focus or has the tree paused.


## Adds the missing gamepad buttons to the interface actions. Safe to call any number of times.
static func ensure() -> void:
	_ensure_button(&"ui_accept", JOY_BUTTON_A)
	_ensure_button(&"ui_cancel", JOY_BUTTON_B)


static func _ensure_button(action: StringName, button: JoyButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for event: InputEvent in InputMap.action_get_events(action):
		var pad := event as InputEventJoypadButton
		if pad != null and pad.button_index == button:
			return
	var added := InputEventJoypadButton.new()
	added.button_index = button
	added.pressed = true
	InputMap.action_add_event(action, added)
