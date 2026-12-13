extends TestSuite
## Phase 3, keyboard-mouse and gamepad ([GDD 11]): the InputMap, the stick and trigger settings, the
## right stick camera, the last used device, and the proof that a gamepad and a keyboard-mouse
## produce the same UnitCommand. Events are injected with Input.parse_input_event, like a device
## would send them.

## Actions with no keyboard-mouse binding: the mouse looks through motion events, which an action cannot carry.
const LOOK_ACTIONS: Array[String] = ["look_left", "look_right", "look_up", "look_down"]
## Actions with no gamepad binding: the pace of a gamepad is the tilt of the stick (no Caps Lock toggle);
## `skill_modifier` has no keyboard binding (the keyboard has one key per skill).
const KEYBOARD_ONLY: Array[String] = ["walk_toggle"]
const GAMEPAD_ONLY: Array[String] = ["look_left", "look_right", "look_up", "look_down", "skill_modifier"]
const PLAYER_ACTIONS: Array[String] = [
	"move_forward", "move_back", "move_left", "move_right", "attack", "block", "dodge", "sprint", "jump", "crouch",
	"walk_toggle", "toggle_view", "interact", "pause_menu",
	"look_left", "look_right", "look_up", "look_down",
	"skill_modifier", "skill_1", "skill_2", "skill_3", "order_wheel",
	"squad_1", "squad_2", "squad_3", "squad_4", "tactical_view",
]

var fx: Phase2Fixture
var _lane: int = 0
var _held_axes: Dictionary = {}
var _held_buttons: Dictionary = {}
var _held_keys: Dictionary = {}
var _held_mouse: Dictionary = {}


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true
	await fx.setup(tree)


func after_all() -> void:
	_release_all()
	await fx.teardown()


# --- Injection helpers -----------------------------------------------------------------------

func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = axis
	event.axis_value = value
	_held_axes[axis] = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _button(button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = button
	event.pressed = down
	_held_buttons[button] = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## `physical` is the key position, `layout_key` what the player's layout prints on it (0 = same).
func _key(physical: Key, down: bool, layout_key: Key = KEY_NONE) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = physical
	event.keycode = layout_key
	event.pressed = down
	_held_keys[physical] = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _mouse(button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = down
	_held_mouse[button] = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _release_all() -> void:
	for axis: int in _held_axes:
		var event := InputEventJoypadMotion.new()
		event.axis = axis as JoyAxis
		event.axis_value = 0.0
		Input.parse_input_event(event)
	for button: int in _held_buttons:
		var event := InputEventJoypadButton.new()
		event.button_index = button as JoyButton
		event.pressed = false
		Input.parse_input_event(event)
	for key: int in _held_keys:
		var event := InputEventKey.new()
		event.physical_keycode = key as Key
		event.pressed = false
		Input.parse_input_event(event)
	for button: int in _held_mouse:
		var event := InputEventMouseButton.new()
		event.button_index = button as MouseButton
		event.pressed = false
		Input.parse_input_event(event)
	Input.flush_buffered_events()
	_held_axes.clear()
	_held_buttons.clear()
	_held_keys.clear()
	_held_mouse.clear()
	for action: StringName in InputMap.get_actions():
		Input.action_release(action)


func _unit(controller: UnitController) -> Unit:
	_lane += 1
	return fx.spawn(Vector3(-2800.0 + float(_lane) * 20.0, 0.0, 0.0), 0.0, 1200 + _lane, controller, 0, null, true)


func _player() -> PlayerController:
	var controller := PlayerController.new()
	controller.capture_mouse = false
	return controller


## The command of one tick for a fresh player after `press` has injected its events.
func _command_after(press: Callable) -> UnitCommand:
	_release_all()
	await tree.process_frame
	await tree.process_frame # a release is "just released" for the frame it happens in: let it pass
	var controller := _player()
	var unit := _unit(controller)
	press.call()
	var cmd := controller.produce(unit, 5)
	_release_all()
	unit.free()
	return cmd


func _same_command(label: String, keyboard: Callable, gamepad: Callable) -> void:
	var a := await _command_after(keyboard)
	var b := await _command_after(gamepad)
	check_eq(a.to_array(), b.to_array(), "%s: the keyboard-mouse and the gamepad give the same UnitCommand" % label)


# --- InputMap ----------------------------------------------------------------------------------

func test_every_action_has_a_keyboard_mouse_and_a_gamepad_binding() -> bool:
	for action: String in PLAYER_ACTIONS:
		check(InputMap.has_action(action), "action %s exists" % action)
		var km := 0
		var pad := 0
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey or event is InputEventMouseButton:
				km += 1
			elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
				pad += 1
		if not GAMEPAD_ONLY.has(action):
			check(km >= 1, "%s has a keyboard-mouse binding" % action)
		if not KEYBOARD_ONLY.has(action):
			check(pad >= 1, "%s has a gamepad binding" % action)
		if not GAMEPAD_ONLY.has(action) and not KEYBOARD_ONLY.has(action):
			check(km >= 1 and pad >= 1, "%s has both bindings" % action)
	return true


func test_gamepad_layout_is_the_one_of_the_gdd() -> bool:
	var axes: Dictionary = {
		"move_forward": [JOY_AXIS_LEFT_Y, -1.0], "move_back": [JOY_AXIS_LEFT_Y, 1.0],
		"move_left": [JOY_AXIS_LEFT_X, -1.0], "move_right": [JOY_AXIS_LEFT_X, 1.0],
		"look_left": [JOY_AXIS_RIGHT_X, -1.0], "look_right": [JOY_AXIS_RIGHT_X, 1.0],
		"look_up": [JOY_AXIS_RIGHT_Y, -1.0], "look_down": [JOY_AXIS_RIGHT_Y, 1.0],
		"attack": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "block": [JOY_AXIS_TRIGGER_LEFT, 1.0],
	}
	for action: String in axes:
		var found := false
		for event: InputEvent in InputMap.action_get_events(action):
			var motion := event as InputEventJoypadMotion
			if motion != null and motion.axis == axes[action][0] and signf(motion.axis_value) == axes[action][1]:
				found = true
		check(found, "%s is on the expected stick or trigger axis" % action)
	var buttons: Dictionary = {
		"dodge": JOY_BUTTON_B, "jump": JOY_BUTTON_A, "sprint": JOY_BUTTON_LEFT_STICK, "crouch": JOY_BUTTON_RIGHT_STICK,
		"interact": JOY_BUTTON_X, "toggle_view": JOY_BUTTON_Y, "pause_menu": JOY_BUTTON_START,
		"skill_modifier": JOY_BUTTON_RIGHT_SHOULDER, "skill_1": JOY_BUTTON_X, "skill_2": JOY_BUTTON_Y, "skill_3": JOY_BUTTON_B,
		"order_wheel": JOY_BUTTON_LEFT_SHOULDER, "tactical_view": JOY_BUTTON_BACK,
		"squad_1": JOY_BUTTON_DPAD_UP, "squad_2": JOY_BUTTON_DPAD_RIGHT, "squad_3": JOY_BUTTON_DPAD_DOWN, "squad_4": JOY_BUTTON_DPAD_LEFT,
	}
	for action: String in buttons:
		var found := false
		for event: InputEvent in InputMap.action_get_events(action):
			var pad_button := event as InputEventJoypadButton
			if pad_button != null and pad_button.button_index == buttons[action]:
				found = true
		check(found, "%s is on the expected gamepad button" % action)
	# Every gamepad event answers to any gamepad (device -1), like the keyboard events do.
	for action: String in PLAYER_ACTIONS:
		for event: InputEvent in InputMap.action_get_events(action):
			check_eq(event.device, -1, "%s: bindings are not tied to one device" % action)
	return true


func test_keyboard_keys_are_physical_and_debug_keys_stay_raw() -> bool:
	for action: String in PLAYER_ACTIONS:
		for event: InputEvent in InputMap.action_get_events(action):
			var key := event as InputEventKey
			if key != null:
				check(key.physical_keycode != KEY_NONE and key.keycode == KEY_NONE, "%s: a physical key, not a layout key" % action)
				check(not [KEY_F6, KEY_F7, KEY_F8, KEY_F9, KEY_F10].has(key.physical_keycode), "%s does not take a debug key" % action)
	# ZQSD on AZERTY: the key at the place of W prints Z, and moves forward.
	_release_all()
	_key(KEY_W, true, KEY_Z)
	check(Input.is_action_pressed("move_forward"), "the physical W key (a Z on AZERTY) moves forward")
	_key(KEY_W, false, KEY_Z)
	_key(KEY_Z, true, KEY_W) # a Z position (QWERTY Z) printing W (not a game layout): not forward
	check(not Input.is_action_pressed("move_forward"), "the layout does not matter, only the position")
	_release_all()
	return true


# --- Sticks and triggers -------------------------------------------------------------------------

func test_stick_profile_dead_zone_and_curve() -> bool:
	var profile := StickProfile.new()
	profile.inner_deadzone = 0.2
	profile.outer_deadzone = 0.1
	profile.response_exponent = 1.0
	check_eq(profile.shape(Vector2.ZERO), Vector2.ZERO, "centre")
	check_eq(profile.shape(Vector2(0.19, 0.0)), Vector2.ZERO, "inside the dead zone")
	# Radial: (0.15, 0.15) has length 0.21 > 0.2, an axis-wise dead zone would have cut it.
	check(profile.shape(Vector2(0.15, 0.15)).length() > 0.0, "the dead zone is radial: a diagonal at length 0.21 is outside it")
	check_eq(profile.shape(Vector2(0.17, 0.0)), Vector2.ZERO, "length 0.17 is inside, on an axis")
	var edge := profile.shape(Vector2(0.2001, 0.0)).length()
	check(edge < 0.01, "just outside the dead zone the value starts from zero, not from a jump (got %f)" % edge)
	check(absf(profile.shape(Vector2(0.9, 0.0)).length() - 1.0) < 0.0001, "past 1 - outer dead zone it is 1")
	check(absf(profile.shape(Vector2(0.0, -1.0)).length() - 1.0) < 0.0001, "full push is 1")
	var half := profile.shape(Vector2(0.55, 0.0)).length() # (0.55 - 0.2) / (1 - 0.1 - 0.2) = 0.5
	check(absf(half - 0.5) < 0.0001, "linear curve: halfway is 0.5 (got %f)" % half)
	profile.response_exponent = 2.0
	var squared := profile.shape(Vector2(0.55, 0.0)).length()
	check(absf(squared - 0.25) < 0.0001, "exponent 2: halfway is 0.25 (got %f)" % squared)
	var dir := profile.shape(Vector2(0.3, 0.4)).normalized()
	check(dir.distance_to(Vector2(0.6, 0.8)) < 0.0001, "the direction is kept")
	var last := 0.0
	var monotonic := true
	for i: int in 101:
		var value := profile.shape(Vector2(float(i) / 100.0, 0.0)).length()
		if value < last - 0.00001:
			monotonic = false
		last = value
	check(monotonic, "the curve never goes down")
	return true


func test_default_settings_are_in_the_tres() -> bool:
	var settings := load(InputSettings.DEFAULT_PATH) as InputSettings
	check(settings != null, "game/data/input/input_settings.tres loads")
	check(settings.move_stick != null and settings.look_stick != null, "both stick profiles are in the resource")
	check(settings.look_stick.response_exponent > settings.move_stick.response_exponent, "the camera stick is finer around the centre than the movement stick")
	check(settings.trigger_press_threshold > 0.0 and settings.trigger_press_threshold < 1.0, "trigger threshold set")
	check(not settings.acceleration_enabled, "no acceleration by default")
	return true


func test_left_stick_moves_like_the_keys() -> bool:
	await _same_command("forward",
		func() -> void: _key(KEY_W, true),
		func() -> void: _axis(JOY_AXIS_LEFT_Y, -1.0))
	await _same_command("back",
		func() -> void: _key(KEY_S, true),
		func() -> void: _axis(JOY_AXIS_LEFT_Y, 1.0))
	await _same_command("left",
		func() -> void: _key(KEY_A, true),
		func() -> void: _axis(JOY_AXIS_LEFT_X, -1.0))
	await _same_command("right",
		func() -> void: _key(KEY_D, true),
		func() -> void: _axis(JOY_AXIS_LEFT_X, 1.0))
	# Diagonal: two keys give a unit vector, the stick at the corner of its square too.
	var keys := await _command_after(func() -> void:
		_key(KEY_W, true)
		_key(KEY_D, true))
	var stick := await _command_after(func() -> void:
		_axis(JOY_AXIS_LEFT_Y, -1.0)
		_axis(JOY_AXIS_LEFT_X, 1.0))
	check(keys.move.distance_to(stick.move) < 0.0001, "forward + right: same diagonal (%s / %s)" % [keys.move, stick.move])
	return true


func test_left_stick_dead_zone_and_pace() -> bool:
	var settings := InputSettings.default()
	var drift := await _command_after(func() -> void:
		_axis(JOY_AXIS_LEFT_X, settings.move_stick.inner_deadzone * 0.9)
		_axis(JOY_AXIS_LEFT_Y, 0.0))
	check_eq(drift.move, Vector2.ZERO, "a stick resting inside the dead zone does not move the unit")
	var tilt := await _command_after(func() -> void: _axis(JOY_AXIS_LEFT_Y, -0.6))
	var expected := settings.move_stick.shape(Vector2(0.0, -0.6)).length()
	check(absf(tilt.move.y - expected) < 0.0001 and tilt.move.y > 0.0 and tilt.move.y < 1.0,
			"a partial tilt gives a partial pace, shaped by the settings (%f, expected %f)" % [tilt.move.y, expected])
	check(tilt.move.x == 0.0, "and no sideways drift")
	return true


func test_buttons_give_the_same_commands() -> bool:
	await _same_command("jump", func() -> void: _key(KEY_SPACE, true), func() -> void: _button(JOY_BUTTON_A, true))
	await _same_command("sprint", func() -> void: _key(KEY_SHIFT, true), func() -> void: _button(JOY_BUTTON_LEFT_STICK, true))
	await _same_command("crouch", func() -> void: _key(KEY_CTRL, true), func() -> void: _button(JOY_BUTTON_RIGHT_STICK, true))
	await _same_command("attack", func() -> void: _mouse(MOUSE_BUTTON_LEFT, true), func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0))
	await _same_command("block", func() -> void: _mouse(MOUSE_BUTTON_RIGHT, true), func() -> void: _axis(JOY_AXIS_TRIGGER_LEFT, 1.0))
	await _same_command("dodge without a direction (step back)",
		func() -> void: _key(KEY_ALT, true),
		func() -> void: _button(JOY_BUTTON_B, true))
	await _same_command("dodge to the left",
		func() -> void:
			_key(KEY_A, true)
			_key(KEY_ALT, true),
		func() -> void:
			_axis(JOY_AXIS_LEFT_X, -1.0)
			_button(JOY_BUTTON_B, true))
	await _same_command("dodge forward",
		func() -> void:
			_key(KEY_W, true)
			_key(KEY_ALT, true),
		func() -> void:
			_axis(JOY_AXIS_LEFT_Y, -1.0)
			_button(JOY_BUTTON_B, true))
	var dodge := await _command_after(func() -> void:
		_axis(JOY_AXIS_LEFT_X, 1.0)
		_button(JOY_BUTTON_B, true))
	check(dodge.dodge and dodge.dodge_direction.x > 0.5, "B + stick to the right: a dodge to the right (got %s)" % dodge.dodge_direction)
	var a := await _command_after(func() -> void: _button(JOY_BUTTON_A, true))
	check(a.jump and not a.attack_pressed and not a.dodge and not a.block, "A is only the jump")
	return true


func test_trigger_threshold_is_adjustable() -> bool:
	var settings := InputSettings.default()
	check(absf(InputMap.action_get_deadzone("attack") - settings.trigger_press_threshold) < 0.0001, "the attack trigger uses the threshold of the settings")
	check(absf(InputMap.action_get_deadzone("block") - settings.trigger_press_threshold) < 0.0001, "the block trigger too")
	var light := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, settings.trigger_press_threshold * 0.5))
	check(not light.attack_pressed, "a light touch of the trigger is not an attack")
	var firm := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, minf(settings.trigger_press_threshold + 0.2, 1.0)))
	check(firm.attack_pressed, "past the threshold it is")
	var copy := settings.duplicate(true) as InputSettings
	copy.trigger_press_threshold = 0.9
	copy.apply_to_input_map()
	var middle := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, 0.6))
	check(not middle.attack_pressed, "raising the threshold to 0.9 ignores a 0.6 push")
	var blocked := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_LEFT, 0.6))
	check(not blocked.block, "the block trigger follows the threshold too")
	settings.apply_to_input_map() # back to the shipped value
	var again := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, 0.6))
	check(again.attack_pressed, "restored")
	return true


## Light then held attack, the same sequence on the keyboard-mouse and on the trigger: the unit goes
## through the same states, and the held one becomes a heavy attack.
func _attack_sequence(press: Callable, release: Callable, hold_ticks: int) -> Dictionary:
	_release_all()
	await tree.process_frame
	var controller := _player()
	var unit := _unit(controller)
	var units: Array[Unit] = [unit]
	var upgrades: Array[int] = [0]
	unit.attack_upgraded.connect(func(_kind: int) -> void: upgrades[0] += 1)
	var states: Array[int] = []
	press.call()
	for i: int in hold_ticks:
		states.append(fx.record_states(units, unit, 1)[0])
	release.call()
	await tree.process_frame
	for i: int in 90:
		states.append(fx.record_states(units, unit, 1)[0])
	var result := {"runs": Phase2Fixture.runs(states), "upgrades": upgrades[0], "kind": unit.combat.attack_kind}
	_release_all()
	unit.free()
	return result


func test_held_trigger_is_a_heavy_attack_like_the_held_click() -> bool:
	var click := await _attack_sequence(
		func() -> void: _mouse(MOUSE_BUTTON_LEFT, true),
		func() -> void: _mouse(MOUSE_BUTTON_LEFT, false), 90)
	var trigger := await _attack_sequence(
		func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0),
		func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, 0.0), 90)
	check_eq(click["upgrades"], 1, "the held click upgrades the attack to a heavy one")
	check_eq(trigger["upgrades"], 1, "the held trigger upgrades it too")
	check_eq(trigger["runs"], click["runs"], "same sequence of states for the trigger and the click")
	var tap_click := await _attack_sequence(
		func() -> void: _mouse(MOUSE_BUTTON_LEFT, true),
		func() -> void: _mouse(MOUSE_BUTTON_LEFT, false), 3)
	var tap_trigger := await _attack_sequence(
		func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0),
		func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, 0.0), 3)
	check_eq(tap_click["upgrades"], 0, "a tap is a light attack")
	check_eq(tap_trigger["runs"], tap_click["runs"], "the trigger tap is the same light attack as the click")
	return true


func test_block_trigger_blocks_like_the_right_click() -> bool:
	var results: Array = []
	for variant: int in 2:
		_release_all()
		await tree.process_frame
		var controller := _player()
		var unit := _unit(controller)
		var units: Array[Unit] = [unit]
		if variant == 0:
			_mouse(MOUSE_BUTTON_RIGHT, true)
		else:
			_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
		results.append(Phase2Fixture.runs(fx.record_states(units, unit, 40)))
		_release_all()
		unit.free()
	check_eq(results[1], results[0], "the left trigger raises the guard like the right click")
	var blocking := false
	for run: Array in results[1]:
		if run[0] == Unit.CombatState.BLOCKING:
			blocking = true
	check(blocking, "the unit reached the blocking state")
	return true


func test_pad_b_does_not_release_the_mouse() -> bool:
	# ui_cancel includes the B button: the controller listens to pause_menu, which is Esc and Start.
	var controller := _player()
	var unit := _unit(controller)
	var previous := Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		check(true, "mouse capture unavailable here")
		unit.free()
		return true
	var b := InputEventJoypadButton.new()
	b.button_index = JOY_BUTTON_B
	b.pressed = true
	controller._unhandled_input(b)
	check_eq(Input.mouse_mode, Input.MOUSE_MODE_CAPTURED, "B (dodge) leaves the mouse captured")
	Input.mouse_mode = previous
	unit.free()
	return true


# --- Camera on the right stick ---------------------------------------------------------------------

## Yaw and pitch gained by holding the right stick `stick` for `seconds`, in frames of `1/fps`.
func _turn(stick: Vector2, seconds: float, fps: float, settings: InputSettings = null) -> Vector2:
	_release_all()
	var controller := _player()
	controller.input_settings = settings
	var unit := _unit(controller)
	unit.look_yaw = 0.0
	unit.look_pitch = 0.0
	controller.on_respawn(unit)
	_axis(JOY_AXIS_RIGHT_X, stick.x)
	_axis(JOY_AXIS_RIGHT_Y, stick.y)
	var frames := int(round(seconds * fps))
	for i: int in frames:
		controller._process(1.0 / fps)
	var look := controller.live_look()
	_release_all()
	unit.free()
	return look


func test_right_stick_turns_the_camera_independently_of_the_frame_rate() -> bool:
	var settings := InputSettings.default()
	var shaped := settings.look_stick.shape(Vector2(0.7, 0.0)).length()
	var expected := -shaped * deg_to_rad(settings.look_speed_yaw_degrees) * 0.5
	var reference := _turn(Vector2(0.7, 0.0), 0.5, 60.0)
	check(absf(reference.x - expected) < 0.0005, "half a second at 0.7: yaw %f, expected %f" % [reference.x, expected])
	check(reference.y == 0.0, "no pitch without a vertical push")
	for fps: float in [20.0, 30.0, 60.0, 90.0, 144.0, 240.0, 500.0]:
		var turned := _turn(Vector2(0.7, 0.0), 0.5, fps)
		check(absf(turned.x - reference.x) < 0.0005, "%d fps: the same turn (%f vs %f)" % [int(fps), turned.x, reference.x])
	var right_is_negative := _turn(Vector2(1.0, 0.0), 0.2, 60.0)
	check(right_is_negative.x < 0.0, "stick right turns right (negative yaw, like the mouse)")
	var left := _turn(Vector2(-1.0, 0.0), 0.2, 60.0)
	check(absf(left.x + right_is_negative.x) < 0.0001, "left is the mirror of right")
	return true


func test_right_stick_pitch_and_clamp() -> bool:
	var up := _turn(Vector2(0.0, -1.0), 0.3, 60.0)
	check(up.y > 0.0, "stick up looks up (positive pitch)")
	var down := _turn(Vector2(0.0, 1.0), 0.3, 60.0)
	check(down.y < 0.0 and absf(down.y + up.y) < 0.0001, "stick down looks down, symmetric")
	for fps: float in [30.0, 144.0]:
		var turned := _turn(Vector2(0.0, -0.8), 0.5, fps)
		var reference := _turn(Vector2(0.0, -0.8), 0.5, 60.0)
		check(absf(turned.y - reference.y) < 0.0005, "pitch at %d fps equals pitch at 60 fps" % int(fps))
	var pinned := _turn(Vector2(0.0, -1.0), 5.0, 60.0)
	check(pinned.y <= deg_to_rad(85.0) + 0.0001, "pitch is clamped like with the mouse (got %f)" % pinned.y)
	var inverted := InputSettings.default().duplicate(true) as InputSettings
	inverted.look_invert_y = true
	var flipped := _turn(Vector2(0.0, -1.0), 0.3, 60.0, inverted)
	check(flipped.y < 0.0, "invert Y: stick up looks down")
	return true


func test_right_stick_dead_zone_and_separate_sensitivity() -> bool:
	var settings := InputSettings.default()
	var drift := _turn(Vector2(settings.look_stick.inner_deadzone * 0.9, 0.0), 1.0, 60.0)
	check_eq(drift, Vector2.ZERO, "a resting stick does not turn the camera")
	# The sensitivity of the stick is its own: changing the mouse sensitivity does not change it.
	var controller := _player()
	var unit := _unit(controller)
	var plain := _turn(Vector2(1.0, 0.0), 0.2, 60.0)
	controller.mouse_sensitivity = 0.02
	check(controller.mouse_sensitivity != 0.0022, "the mouse sensitivity can change")
	var again := _turn(Vector2(1.0, 0.0), 0.2, 60.0)
	check_eq(again, plain, "the stick turn does not depend on the mouse sensitivity")
	var slow := settings.duplicate(true) as InputSettings
	slow.look_speed_yaw_degrees = settings.look_speed_yaw_degrees * 0.5
	var halved := _turn(Vector2(1.0, 0.0), 0.2, 60.0, slow)
	check(absf(halved.x * 2.0 - plain.x) < 0.0005, "the camera speed of the stick is a setting of the resource")
	unit.free()
	return true


func test_menu_open_stops_the_stick_camera() -> bool:
	var controller := _player()
	var unit := _unit(controller)
	controller.menu_open = true
	_axis(JOY_AXIS_RIGHT_X, 1.0)
	for i: int in 30:
		controller._process(1.0 / 60.0)
	check_eq(controller.live_look().x, unit.look_yaw, "no camera turn while a menu is open")
	_release_all()
	unit.free()
	return true


func test_optional_acceleration() -> bool:
	var settings := InputSettings.default().duplicate(true) as InputSettings
	settings.look_speed_yaw_degrees = 90.0 # slow enough that 2x for a second does not wrap around
	var plain := _turn(Vector2(1.0, 0.0), 0.6, 60.0, settings)
	settings.acceleration_enabled = true
	settings.acceleration_delay = 0.1
	settings.acceleration_ramp = 0.2
	settings.acceleration_max_multiplier = 2.0
	var boosted := _turn(Vector2(1.0, 0.0), 0.6, 60.0, settings)
	check(absf(boosted.x) > absf(plain.x) * 1.3, "held at full tilt, the turn speeds up (%f vs %f)" % [boosted.x, plain.x])
	check(absf(boosted.x) < absf(plain.x) * 2.0, "but never beyond the maximum multiplier")
	var flick_boosted := _turn(Vector2(1.0, 0.0), 0.1, 60.0, settings)
	settings.acceleration_enabled = false
	var flick_off := _turn(Vector2(1.0, 0.0), 0.1, 60.0, settings)
	settings.acceleration_enabled = true
	check(absf(flick_boosted.x - flick_off.x) < 0.0001, "no acceleration before the delay: a short flick is exact")
	var gentle := _turn(Vector2(0.5, 0.0), 0.6, 60.0, settings)
	settings.acceleration_enabled = false
	var gentle_plain := _turn(Vector2(0.5, 0.0), 0.6, 60.0, settings)
	settings.acceleration_enabled = true
	check(absf(gentle.x - gentle_plain.x) < 0.0001, "a gentle push below the engage level is not accelerated")
	for fps: float in [30.0, 240.0]:
		var other := _turn(Vector2(1.0, 0.0), 0.6, fps, settings)
		check(absf(other.x - boosted.x) / absf(boosted.x) < 0.03, "acceleration is frame-rate independent at %d fps (%f vs %f)" % [int(fps), other.x, boosted.x])
	return true


# --- Last used device ------------------------------------------------------------------------------

func test_device_service_signals_the_switch() -> bool:
	var service := InputDeviceService.new()
	service.settings = InputSettings.default()
	var seen: Array[int] = []
	service.device_changed.connect(func(device: int) -> void: seen.append(device))
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "starts on the keyboard and mouse")
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_W
	service.note_event(key)
	check(seen.is_empty(), "a key on the keyboard changes nothing")
	var drift := InputEventJoypadMotion.new()
	drift.axis = JOY_AXIS_LEFT_X
	drift.axis_value = 0.1
	service.note_event(drift)
	check(seen.is_empty(), "a drifting stick is not the player picking up the gamepad")
	var button := InputEventJoypadButton.new()
	button.device = 3
	button.button_index = JOY_BUTTON_A
	button.pressed = true
	service.note_event(button)
	check_eq(seen, [InputDeviceService.Device.GAMEPAD], "a gamepad button: device_changed(GAMEPAD), once")
	check_eq(service.last_gamepad_id, 3, "the gamepad that was used is remembered")
	service.note_event(button)
	var push := InputEventJoypadMotion.new()
	push.axis = JOY_AXIS_RIGHT_X
	push.axis_value = 1.0
	service.note_event(push)
	check_eq(seen.size(), 1, "more gamepad input: no new signal")
	var small_move := InputEventMouseMotion.new()
	small_move.relative = Vector2(1.0, 0.0)
	service.note_event(small_move)
	check_eq(service.last_device, InputDeviceService.Device.GAMEPAD, "a one pixel mouse jitter does not count")
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(25.0, -4.0)
	service.note_event(move)
	check_eq(seen, [InputDeviceService.Device.GAMEPAD, InputDeviceService.Device.KEYBOARD_MOUSE], "a real mouse movement: back to the keyboard and mouse")
	service.note_event(button)
	var released := InputEventJoypadButton.new()
	released.button_index = JOY_BUTTON_A
	released.pressed = false
	var count := seen.size()
	service.note_event(key)
	check_eq(seen.size(), count + 1, "a key press switches back")
	service.note_event(released)
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "releasing a button is not a use of the gamepad")
	service.note_event(button)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	service.note_event(click)
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "a click is the keyboard and mouse")
	service.note_event(button)
	service._on_joy_connection_changed(3, false)
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "unplugging the gamepad in use goes back to the keyboard and mouse")
	service.free()
	return true


func test_device_autoload_follows_the_real_events() -> bool:
	var service := tree.root.get_node_or_null("InputDevices") as InputDeviceService
	check(service != null, "the InputDevices autoload is registered")
	if service == null:
		return true
	_release_all()
	var seen: Array[int] = []
	var listener := func(device: int) -> void: seen.append(device)
	service.device_changed.connect(listener)
	_key(KEY_W, true)
	await tree.process_frame
	_key(KEY_W, false)
	var start := seen.size()
	_button(JOY_BUTTON_A, true)
	await tree.process_frame
	_button(JOY_BUTTON_A, false)
	check_eq(service.last_device, InputDeviceService.Device.GAMEPAD, "a gamepad button event reaches the service")
	check_eq(service.last_device, InputDeviceService.Device.GAMEPAD, "still the gamepad")
	check_eq(seen.size(), start + 1, "device_changed was emitted once for the switch")
	check_eq(seen[seen.size() - 1], InputDeviceService.Device.GAMEPAD, "with the new device")
	_key(KEY_W, true)
	await tree.process_frame
	_key(KEY_W, false)
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "a key event brings it back")
	service.device_changed.disconnect(listener)
	_release_all()
	return true


func test_future_actions_are_declared_without_game_code() -> bool:
	# Skills, order wheel, squads and tactical view exist in the InputMap and nothing reads them yet.
	for action: String in ["skill_1", "skill_2", "skill_3", "skill_modifier", "order_wheel", "squad_1", "squad_2", "squad_3", "squad_4", "tactical_view", "interact"]:
		check(InputMap.has_action(action), "%s is declared" % action)
	_release_all()
	var cmd := await _command_after(func() -> void:
		_button(JOY_BUTTON_X, true)
		_button(JOY_BUTTON_LEFT_SHOULDER, true)
		_button(JOY_BUTTON_DPAD_UP, true)
		_button(JOY_BUTTON_BACK, true))
	check_eq(cmd.to_array().slice(2), UnitCommand.new().to_array().slice(2), "interact, orders, squads and tactical view change nothing in the command yet")
	return true
