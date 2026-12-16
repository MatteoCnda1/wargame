class_name MenuDriver
extends RefCounted
## Plays the menus the way a player does, with the events a pad or a keyboard sends, into a viewport: no screen, no device.
## Used by the menu tests (tests/unit/test_phase7_menus_*.gd) and by the review film (tests/ui/menus_film.gd).

const JOY_A: int = JOY_BUTTON_A
const JOY_B: int = JOY_BUTTON_B
const JOY_START: int = JOY_BUTTON_START
const JOY_UP: int = JOY_BUTTON_DPAD_UP
const JOY_DOWN: int = JOY_BUTTON_DPAD_DOWN
const JOY_LEFT: int = JOY_BUTTON_DPAD_LEFT
const JOY_RIGHT: int = JOY_BUTTON_DPAD_RIGHT

var viewport: Viewport
var tree: SceneTree


func _init(target: Viewport, scene_tree: SceneTree) -> void:
	viewport = target
	tree = scene_tree


## Every helper waits one frame after its events: the layout of a screen that just opened is only computed then, and the
## focus moves by the controls' rectangles. One press and release of a gamepad button.
func pad(button: int) -> void:
	var down := InputEventJoypadButton.new()
	down.device = 0
	down.button_index = button as JoyButton
	down.pressed = true
	viewport.push_input(down)
	var up := InputEventJoypadButton.new()
	up.device = 0
	up.button_index = button as JoyButton
	up.pressed = false
	viewport.push_input(up)
	await tree.process_frame


## One press and release of a key (physical and logical key the same, like the InputMap's own bindings).
func key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		viewport.push_input(event)
	await tree.process_frame


func text_key(character: String) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.unicode = character.unicode_at(0)
		event.keycode = (KEY_0 + int(character)) as Key
		event.physical_keycode = event.keycode
		event.pressed = pressed
		viewport.push_input(event)
	await tree.process_frame


func click(at: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at
		event.global_position = at
		event.pressed = pressed
		viewport.push_input(event)
	await tree.process_frame


func focus_owner() -> Control:
	return viewport.gui_get_focus_owner()


## Presses `direction` (a JOY_* d-pad button) until `target` has the focus, at most `limit` times. Returns whether it got there.
func walk_to(target: Control, direction: int, limit: int = 24) -> bool:
	for i: int in limit:
		if focus_owner() == target:
			return true
		await pad(direction)
	return focus_owner() == target


## Every control of `screen` that can have the focus is reached by the four directions from the first one, and the way back
## (B) is emitted. Returns the controls it could not reach (empty = all reachable).
static func unreachable(screen: MenuScreen, viewport_node: Viewport, scene_tree: SceneTree) -> Array[Control]:
	var driver := MenuDriver.new(viewport_node, scene_tree)
	screen.focus_first()
	var all := screen.focusable_controls()
	var seen: Dictionary = {}
	var start := driver.focus_owner()
	var frontier: Array[Control] = []
	if start != null:
		frontier.append(start)
	# Breadth first over the real focus graph: from each reached control press each direction and see where the focus lands.
	var guard: int = 0
	while not frontier.is_empty() and guard < 400:
		guard += 1
		var current: Control = frontier.pop_front()
		if current == null or seen.has(current):
			continue
		seen[current] = true
		for direction: int in [JOY_UP, JOY_DOWN, JOY_LEFT, JOY_RIGHT]:
			current.grab_focus()
			var before := driver.focus_owner()
			await driver.pad(direction)
			var after := driver.focus_owner()
			if after != null and after != before and not seen.has(after):
				frontier.append(after)
	var missing: Array[Control] = []
	for control: Control in all:
		if not seen.has(control):
			missing.append(control)
	return missing
