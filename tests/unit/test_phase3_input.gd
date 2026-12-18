extends TestSuite
## Phase 3, keyboard-mouse and gamepad ([GDD 11]): the InputMap, the stick and trigger settings, the
## right stick camera, the last used device, and the proof that a gamepad and a keyboard-mouse
## produce the same UnitCommand. Events are injected with Input.parse_input_event, like a device
## would send them.

## Actions with no keyboard-mouse binding: the mouse looks through motion events, which an action cannot carry.
const LOOK_ACTIONS: Array[String] = ["look_left", "look_right", "look_up", "look_down"]
## Actions with no gamepad binding: the pace of a gamepad is the tilt of the stick (no Caps Lock toggle);
## `squad_5` (the d-pad has four directions);
## `skill_modifier` has no keyboard binding (the keyboard has one key per skill).
const KEYBOARD_ONLY: Array[String] = ["walk_toggle", "squad_5"]
const GAMEPAD_ONLY: Array[String] = ["look_left", "look_right", "look_up", "look_down", "skill_modifier"]
const PLAYER_ACTIONS: Array[String] = [
	"move_forward", "move_back", "move_left", "move_right", "attack", "block", "dodge", "sprint", "jump", "crouch",
	"walk_toggle", "toggle_view", "interact", "pause_menu",
	"look_left", "look_right", "look_up", "look_down",
	"skill_modifier", "skill_1", "skill_2", "skill_3", "order_wheel",
	"squad_1", "squad_2", "squad_3", "squad_4", "squad_5", "tactical_view",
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
func _command_after(press: Callable, settings: InputSettings = null, prefs: PlayerPreferences = null, device: int = -1) -> UnitCommand:
	_release_all()
	await tree.process_frame
	await tree.process_frame # a release is "just released" for the frame it happens in: let it pass
	var controller := _player()
	controller.input_settings = settings
	controller.preferences = prefs
	controller.forced_device = device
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
	check(settings.trigger_release_threshold < settings.trigger_press_threshold, "release is below press: that gap is the hysteresis")
	var light := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, settings.trigger_press_threshold * 0.5))
	check(not light.attack_pressed, "a light touch of the trigger is not an attack")
	var firm := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, minf(settings.trigger_press_threshold + 0.2, 1.0)))
	check(firm.attack_pressed, "past the threshold it is")
	var copy := settings.duplicate(true) as InputSettings
	copy.trigger_press_threshold = 0.9
	copy.trigger_release_threshold = 0.8
	var middle := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, 0.6), copy)
	check(not middle.attack_pressed, "raising the threshold to 0.9 ignores a 0.6 push")
	var blocked := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_LEFT, 0.6), copy)
	check(not blocked.block, "the block trigger follows the threshold too")
	var again := await _command_after(func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, 0.6))
	check(again.attack_pressed, "the shipped thresholds still count 0.6 as a press")
	return true


func test_trigger_hysteresis_on_the_command() -> bool:
	_release_all()
	await tree.process_frame
	var controller := _player()
	var unit := _unit(controller)
	var settings := InputSettings.default()
	var press := settings.trigger_press_threshold
	var release := settings.trigger_release_threshold
	var between := (press + release) * 0.5
	_axis(JOY_AXIS_TRIGGER_RIGHT, press + 0.05)
	var down := controller.produce(unit, 1)
	check(down.attack_pressed and not down.attack_released, "past the press threshold: pressed")
	_axis(JOY_AXIS_TRIGGER_RIGHT, between)
	var held := controller.produce(unit, 2)
	check(not held.attack_pressed and not held.attack_released, "between the two thresholds: still held, nothing new")
	_axis(JOY_AXIS_TRIGGER_RIGHT, press + 0.02)
	var wobble := controller.produce(unit, 3)
	check(not wobble.attack_pressed, "coming back over the press threshold is not a second press")
	_axis(JOY_AXIS_TRIGGER_RIGHT, release - 0.05)
	var up := controller.produce(unit, 4)
	check(up.attack_released and not up.attack_pressed, "under the release threshold: released")
	# Guard.
	_axis(JOY_AXIS_TRIGGER_LEFT, press + 0.05)
	check(controller.produce(unit, 5).block, "guard up")
	_axis(JOY_AXIS_TRIGGER_LEFT, between)
	check(controller.produce(unit, 6).block, "guard stays up between the thresholds")
	_axis(JOY_AXIS_TRIGGER_LEFT, release - 0.05)
	check(not controller.produce(unit, 7).block, "guard down under the release threshold")
	_release_all()
	unit.free()
	return true


## The unit's states when a trigger is held and its reading wobbles around the press threshold.
func _trigger_run(axis: JoyAxis, wobble: bool, ticks: int, release_at: int) -> Dictionary:
	_release_all()
	await tree.process_frame
	var controller := _player()
	var unit := _unit(controller)
	var units: Array[Unit] = [unit]
	var upgrades: Array[int] = [0]
	unit.attack_upgraded.connect(func(_kind: int) -> void: upgrades[0] += 1)
	var settings := InputSettings.default()
	var high := settings.trigger_press_threshold + 0.05
	var low := (settings.trigger_press_threshold + settings.trigger_release_threshold) * 0.5
	var states: Array[int] = []
	for i: int in ticks:
		var value := high
		if wobble:
			value = high if i % 2 == 0 else low
		if i >= release_at:
			value = 0.0
		_axis(axis, value)
		states.append(fx.record_states(units, unit, 1)[0])
	var result := {"runs": Phase2Fixture.runs(states), "upgrades": upgrades[0]}
	_release_all()
	unit.free()
	return result


func test_a_wobbling_trigger_does_not_break_the_heavy_attack_or_the_guard() -> bool:
	var steady := await _trigger_run(JOY_AXIS_TRIGGER_RIGHT, false, 200, 90)
	var wobbling := await _trigger_run(JOY_AXIS_TRIGGER_RIGHT, true, 200, 90)
	check_eq(steady["upgrades"], 1, "a steady held trigger is a heavy attack")
	check_eq(wobbling["upgrades"], 1, "a trigger wobbling around the threshold is still one heavy attack")
	check_eq(wobbling["runs"], steady["runs"], "and the unit goes through the very same states")
	var guard_steady := await _trigger_run(JOY_AXIS_TRIGGER_LEFT, false, 60, 1000)
	var guard_wobbling := await _trigger_run(JOY_AXIS_TRIGGER_LEFT, true, 60, 1000)
	check_eq(guard_wobbling["runs"], guard_steady["runs"], "the guard does not flicker when the reading wobbles")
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
func _turn(stick: Vector2, seconds: float, fps: float, settings: InputSettings = null, prefs: PlayerPreferences = null) -> Vector2:
	_release_all()
	var controller := _player()
	controller.input_settings = settings
	controller.preferences = prefs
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
	var expected := -shaped * deg_to_rad(PlayerPreferences.current().stick_speed_yaw_degrees) * 0.5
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
	var inverted := PlayerPreferences.new()
	inverted.stick_invert_y = true
	var flipped := _turn(Vector2(0.0, -1.0), 0.3, 60.0, null, inverted)
	check(flipped.y < 0.0, "invert Y: stick up looks down")
	return true


func test_right_stick_dead_zone_and_separate_sensitivity() -> bool:
	var settings := InputSettings.default()
	var drift := _turn(Vector2(settings.look_stick.inner_deadzone * 0.9, 0.0), 1.0, 60.0)
	check_eq(drift, Vector2.ZERO, "a resting stick does not turn the camera")
	# The sensitivity of the stick is its own: changing the mouse sensitivity does not change it.
	var plain := _turn(Vector2(1.0, 0.0), 0.2, 60.0)
	var mouse_fast := PlayerPreferences.new()
	mouse_fast.mouse_sensitivity_x = 0.02
	mouse_fast.mouse_sensitivity_y = 0.02
	var again := _turn(Vector2(1.0, 0.0), 0.2, 60.0, null, mouse_fast)
	check_eq(again, plain, "the stick turn does not depend on the mouse sensitivity")
	var slow := PlayerPreferences.new()
	slow.stick_speed_yaw_degrees = PlayerPreferences.current().stick_speed_yaw_degrees * 0.5
	var halved := _turn(Vector2(1.0, 0.0), 0.2, 60.0, null, slow)
	check(absf(halved.x * 2.0 - plain.x) < 0.0005, "the camera speed of the stick is a preference")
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
	var prefs := PlayerPreferences.new()
	prefs.stick_speed_yaw_degrees = 90.0 # slow enough that 2x for a second does not wrap around
	var plain := _turn(Vector2(1.0, 0.0), 0.6, 60.0, settings, prefs)
	settings.acceleration_enabled = true
	settings.acceleration_delay = 0.1
	settings.acceleration_ramp = 0.2
	settings.acceleration_max_multiplier = 2.0
	var boosted := _turn(Vector2(1.0, 0.0), 0.6, 60.0, settings, prefs)
	check(absf(boosted.x) > absf(plain.x) * 1.3, "held at full tilt, the turn speeds up (%f vs %f)" % [boosted.x, plain.x])
	check(absf(boosted.x) < absf(plain.x) * 2.0, "but never beyond the maximum multiplier")
	var flick_boosted := _turn(Vector2(1.0, 0.0), 0.1, 60.0, settings, prefs)
	settings.acceleration_enabled = false
	var flick_off := _turn(Vector2(1.0, 0.0), 0.1, 60.0, settings, prefs)
	settings.acceleration_enabled = true
	check(absf(flick_boosted.x - flick_off.x) < 0.0001, "no acceleration before the delay: a short flick is exact")
	var gentle := _turn(Vector2(0.5, 0.0), 0.6, 60.0, settings, prefs)
	settings.acceleration_enabled = false
	var gentle_plain := _turn(Vector2(0.5, 0.0), 0.6, 60.0, settings, prefs)
	settings.acceleration_enabled = true
	check(absf(gentle.x - gentle_plain.x) < 0.0001, "a gentle push below the engage level is not accelerated")
	for fps: float in [30.0, 240.0]:
		var other := _turn(Vector2(1.0, 0.0), 0.6, fps, settings, prefs)
		check(absf(other.x - boosted.x) / absf(boosted.x) < 0.03, "acceleration is frame-rate independent at %d fps (%f vs %f)" % [int(fps), other.x, boosted.x])
	return true


# --- Last used device ------------------------------------------------------------------------------

func _pad_button(button: JoyButton, id: int, down: bool = true) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.device = id
	event.button_index = button
	event.pressed = down
	return event


func _key_event(code: Key = KEY_W) -> InputEventKey:
	var event := InputEventKey.new()
	event.pressed = true
	event.physical_keycode = code
	return event


func test_device_service_signals_the_switch() -> bool:
	var service := InputDeviceService.new()
	service.settings = InputSettings.default()
	var seen: Array[int] = []
	service.device_changed.connect(func(device: int) -> void: seen.append(device))
	var clock := 100000
	service.clock_msec_override = clock
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "starts on the keyboard and mouse")
	service.note_event(_key_event())
	check(seen.is_empty(), "a key on the keyboard changes nothing")
	var drift := InputEventJoypadMotion.new()
	drift.axis = JOY_AXIS_LEFT_X
	drift.axis_value = 0.1
	service.note_event(drift)
	check(seen.is_empty(), "a drifting stick is not the player picking up the gamepad")
	service.note_event(_pad_button(JOY_BUTTON_A, 3))
	check_eq(seen, [InputDeviceService.Device.GAMEPAD], "a gamepad button: device_changed(GAMEPAD), once")
	check_eq(service.last_gamepad_id, 3, "the gamepad that was used is remembered")
	clock += 1000
	service.clock_msec_override = clock
	service.note_event(_pad_button(JOY_BUTTON_A, 3))
	var push := InputEventJoypadMotion.new()
	push.axis = JOY_AXIS_RIGHT_X
	push.axis_value = 1.0
	service.note_event(push)
	check_eq(seen.size(), 1, "more gamepad input: no new signal")
	var small_move := InputEventMouseMotion.new()
	small_move.relative = Vector2(1.0, 0.0)
	small_move.screen_relative = Vector2(1.0, 0.0)
	service.note_event(small_move)
	check_eq(service.last_device, InputDeviceService.Device.GAMEPAD, "a one pixel mouse jitter does not count")
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(25.0, -4.0)
	move.screen_relative = Vector2(25.0, -4.0)
	service.note_event(move)
	check_eq(seen, [InputDeviceService.Device.GAMEPAD, InputDeviceService.Device.KEYBOARD_MOUSE], "a real mouse movement: back to the keyboard and mouse")
	clock += 1000
	service.clock_msec_override = clock
	service.note_event(_pad_button(JOY_BUTTON_A, 3))
	service.note_event(_pad_button(JOY_BUTTON_A, 3, false))
	check_eq(service.last_device, InputDeviceService.Device.GAMEPAD, "releasing a button is not a use of any device")
	service.note_event(_key_event())
	check_eq(service.last_device, InputDeviceService.Device.GAMEPAD, "a key right after the switch: ignored (delay)")
	clock += 1000
	service.clock_msec_override = clock
	service.note_event(_key_event())
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "a key press switches back, after the delay")
	# The distance is in pixels of the screen: the stretch of the window (`relative` is in its units) turns a jitter into a big move, or the reverse.
	clock += 1000
	service.clock_msec_override = clock
	service.note_event(_pad_button(JOY_BUTTON_A, 3))
	check_eq(service.last_device, InputDeviceService.Device.GAMEPAD, "the pad again")
	clock += 1000
	service.clock_msec_override = clock
	var stretched := InputEventMouseMotion.new()
	stretched.relative = Vector2(8.0, 0.0)
	stretched.screen_relative = Vector2(1.0, 0.0)
	service.note_event(stretched)
	check_eq(service.last_device, InputDeviceService.Device.GAMEPAD, "a jitter of one screen pixel is a jitter even when the stretch makes it 8 units")
	var shrunk := InputEventMouseMotion.new()
	shrunk.relative = Vector2(1.0, 0.0)
	shrunk.screen_relative = Vector2(8.0, 0.0)
	service.note_event(shrunk)
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "and a real move of 8 screen pixels counts even when the stretch makes it 1 unit")
	clock += 1000
	service.clock_msec_override = clock
	service.note_event(_pad_button(JOY_BUTTON_A, 3))
	clock += 1000
	service.clock_msec_override = clock
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	service.note_event(click)
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "a click is the keyboard and mouse")
	clock += 1000
	service.clock_msec_override = clock
	service.note_event(_pad_button(JOY_BUTTON_A, 3))
	service._on_joy_connection_changed(3, false)
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "unplugging the gamepad in use goes back to the keyboard and mouse, at once")
	service.free()
	return true


func test_device_switch_delay_stops_the_flicker() -> bool:
	# A stick held (events keep coming) while F6 to F10 are tapped: the prompts must not flicker.
	var service := InputDeviceService.new()
	service.settings = InputSettings.default()
	var seen: Array[int] = []
	service.device_changed.connect(func(device: int) -> void: seen.append(device))
	var start := 500000
	service.clock_msec_override = start
	service.note_event(_pad_button(JOY_BUTTON_A, 0))
	var delay_ms := int(service.settings.device_switch_delay * 1000.0)
	check(delay_ms >= 200, "the delay is a setting of the resource (%d ms)" % delay_ms)
	for step: int in 10:
		service.clock_msec_override = start + (step + 1) * (delay_ms / 4)
		service.note_event(_key_event(KEY_F6))
		var push := InputEventJoypadMotion.new()
		push.axis = JOY_AXIS_LEFT_X
		push.axis_value = 0.9
		service.note_event(push)
	var switches_in_a_second := seen.size()
	check(switches_in_a_second <= 1 + 10 * (delay_ms / 4) / delay_ms + 1, "at most one switch per delay (%d switches in %d ms)" % [switches_in_a_second, 10 * (delay_ms / 4)])
	check(seen.size() < 20, "far fewer than one switch per event")
	service.free()
	return true


func test_device_autoload_follows_the_real_events() -> bool:
	var service := tree.root.get_node_or_null("InputDevices") as InputDeviceService
	check(service != null, "the InputDevices autoload is registered")
	if service == null:
		return true
	_release_all()
	var clock := 900000000
	service.clock_msec_override = clock
	var seen: Array[int] = []
	var listener := func(device: int) -> void: seen.append(device)
	service.device_changed.connect(listener)
	_key(KEY_W, true)
	await tree.process_frame
	_key(KEY_W, false)
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "a key event reaches the service")
	clock += 1000
	service.clock_msec_override = clock
	var start := seen.size()
	_button(JOY_BUTTON_A, true)
	await tree.process_frame
	_button(JOY_BUTTON_A, false)
	check_eq(service.last_device, InputDeviceService.Device.GAMEPAD, "a gamepad button event reaches the service")
	check_eq(seen.size(), start + 1, "device_changed was emitted once for the switch")
	check_eq(seen[seen.size() - 1], InputDeviceService.Device.GAMEPAD, "with the new device")
	clock += 1000
	service.clock_msec_override = clock
	_key(KEY_W, true)
	await tree.process_frame
	_key(KEY_W, false)
	check_eq(service.last_device, InputDeviceService.Device.KEYBOARD_MOUSE, "a key event brings it back")
	service.device_changed.disconnect(listener)
	service.clock_msec_override = -1
	_release_all()
	return true


func test_input_map_follows_the_settings_and_can_be_refreshed() -> bool:
	var settings := InputSettings.default().duplicate(true) as InputSettings
	var service := InputDeviceService.new()
	service.settings = settings
	tree.root.add_child(service)
	check(absf(InputMap.action_get_deadzone("attack") - settings.trigger_press_threshold) < 0.0001, "applied at start")
	settings.trigger_press_threshold = 0.65
	check(absf(InputMap.action_get_deadzone("attack") - 0.65) < 0.0001, "a change of the settings reaches the InputMap at once")
	check(absf(InputMap.action_get_deadzone("block") - 0.65) < 0.0001, "for the block trigger too")
	check(absf(InputMap.action_get_deadzone("dodge") - 0.2) < 0.0001, "and not for actions without a trigger axis")
	InputMap.action_set_deadzone("attack", 0.1) # what a rebinding screen would leave behind
	service.refresh_input_map()
	check(absf(InputMap.action_get_deadzone("attack") - 0.65) < 0.0001, "refresh_input_map puts it back after a change of bindings")
	service.free()
	InputSettings.default().apply_to_input_map()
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
	check(cmd.interact, "X is `interact`: the pulse of the command (picking up stuck arrows, phase 2b)")
	cmd.interact = false
	check_eq(cmd.to_array().slice(2), UnitCommand.new().to_array().slice(2), "orders, squads and tactical view change nothing in the command yet")
	return true


# --- Player preferences ----------------------------------------------------------------------------

const EXPECTED_PREFERENCES: Array[StringName] = [
	&"mouse_sensitivity_x", &"mouse_sensitivity_y", &"mouse_invert_y", &"stick_speed_yaw_degrees", &"stick_speed_pitch_degrees",
	&"stick_invert_y", &"fov_third_person", &"fov_first_person", &"camera_distance", &"shoulder_side", &"camera_shake_intensity",
	&"sprint_mode_gamepad", &"sprint_mode_keyboard", &"crouch_mode_gamepad", &"crouch_mode_keyboard",
	&"show_reticle",
	&"tactical_cursor_speed", &"tactical_pan_speed", &"tactical_zoom_speed", &"tactical_edge_scroll", &"tactical_cursor_magnet",
	&"tactical_time_scale",
]


func test_preferences_resource_and_its_single_interface() -> bool:
	var prefs := load(PlayerPreferences.DEFAULT_PATH) as PlayerPreferences
	check(prefs != null, "game/data/input/player_preferences.tres loads")
	var keys := PlayerPreferences.keys()
	for key: StringName in EXPECTED_PREFERENCES:
		check(keys.has(key), "preference %s exists" % key)
	check_eq(keys.size(), EXPECTED_PREFERENCES.size(), "and nothing else (the options menu lists keys())")
	# Defaults.
	check_eq(prefs.mouse_sensitivity_x, 0.0022, "mouse x default")
	check_eq(prefs.mouse_sensitivity_y, 0.0022, "mouse y default")
	check(not prefs.mouse_invert_y and not prefs.stick_invert_y, "no inversion by default")
	check_eq(prefs.stick_speed_yaw_degrees, 200.0, "stick yaw speed")
	check_eq(prefs.stick_speed_pitch_degrees, 130.0, "stick pitch speed")
	check_eq(prefs.fov_third_person, 72.0, "third person fov")
	check_eq(prefs.fov_first_person, 85.0, "first person fov")
	check_eq(prefs.camera_distance, 3.0, "camera distance")
	check_eq(prefs.shoulder_side, 1, "right shoulder")
	check_eq(prefs.camera_shake_intensity, 1.0, "shake intensity")
	check_eq(prefs.sprint_mode_gamepad, PlayerPreferences.HoldMode.TOGGLE, "sprint toggles on the gamepad")
	check_eq(prefs.crouch_mode_gamepad, PlayerPreferences.HoldMode.TOGGLE, "crouch toggles on the gamepad")
	check_eq(prefs.sprint_mode_keyboard, PlayerPreferences.HoldMode.HOLD, "sprint is held on the keyboard")
	check_eq(prefs.crouch_mode_keyboard, PlayerPreferences.HoldMode.HOLD, "crouch is held on the keyboard")
	# The defaults of the .tres are the defaults of the script.
	var fresh := PlayerPreferences.new()
	for key: StringName in keys:
		check_eq(prefs.get_value(key), fresh.get_value(key), "%s: the .tres and the built-in default agree" % key)
	# The camera defaults are those of the camera resource (one design, two files).
	var camera_settings := load("res://game/data/camera/unit_camera.tres") as UnitCameraSettings
	check_eq(prefs.fov_third_person, camera_settings.fov, "third person fov = unit_camera.tres")
	check_eq(prefs.fov_first_person, camera_settings.first_person_fov, "first person fov = unit_camera.tres")
	check_eq(prefs.camera_distance, camera_settings.arm_length, "distance = unit_camera.tres")
	check_eq(prefs.shoulder_side, camera_settings.shoulder_side, "shoulder = unit_camera.tres")
	check(PlayerPreferences.current() == PlayerPreferences.current(), "current() is one shared instance")
	# Read, write, signal.
	var changes: Array[int] = [0]
	fresh.changed.connect(func() -> void: changes[0] += 1)
	check(fresh.set_value(&"fov_third_person", 90.0), "set_value accepts a known key")
	check_eq(fresh.get_value(&"fov_third_person"), 90.0, "get_value reads it back")
	check(changes[0] >= 1, "and `changed` was emitted")
	check(not fresh.set_value(&"no_such_preference", 1), "an unknown key is refused")
	check(not fresh.set_value(&"fov_third_person", "wide"), "a wrong type is refused")
	check_eq(fresh.get_value(&"fov_third_person"), 90.0, "a refused write changes nothing")
	fresh.set_value(&"fov_third_person", 5.0)
	check_eq(fresh.fov_third_person, 30.0, "values are clamped (fov at least 30)")
	fresh.set_value(&"shoulder_side", -7)
	check_eq(fresh.shoulder_side, -1, "the shoulder is -1 or 1")
	fresh.set_value(&"camera_distance", 500.0)
	check(fresh.camera_distance <= 12.0, "distance is clamped")
	fresh.reset_to_defaults()
	check_eq(fresh.fov_third_person, 72.0, "reset_to_defaults")
	check_eq(fresh.shoulder_side, 1, "reset puts the shoulder back")
	return true


func test_mouse_preferences_split_axes_and_inversion() -> bool:
	var controller := _player()
	var unit := _unit(controller)
	var previous := Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		check(true, "mouse capture unavailable here")
		unit.free()
		return true
	var prefs := PlayerPreferences.new()
	prefs.mouse_sensitivity_x = 0.004
	prefs.mouse_sensitivity_y = 0.001
	controller.preferences = prefs
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(50.0, -50.0)
	controller._unhandled_input(motion)
	var cmd := controller.produce(unit, 0)
	check(absf(cmd.look_yaw + 50.0 * 0.004) < 0.0001, "horizontal sensitivity is its own (yaw %f)" % cmd.look_yaw)
	check(absf(cmd.look_pitch - 50.0 * 0.001) < 0.0001, "vertical sensitivity is its own (pitch %f)" % cmd.look_pitch)
	prefs.mouse_invert_y = true # live: the same controller, no restart
	var before := controller.live_look().y
	controller._unhandled_input(motion)
	check(controller.live_look().y < before, "inverted mouse: moving it up now looks down, at once")
	Input.mouse_mode = previous
	unit.free()
	return true


func test_sprint_and_crouch_hold_or_toggle_per_device() -> bool:
	var prefs := PlayerPreferences.new()
	for device: int in [InputDeviceService.Device.GAMEPAD, InputDeviceService.Device.KEYBOARD_MOUSE]:
		var toggles := device == InputDeviceService.Device.GAMEPAD
		_release_all()
		await tree.process_frame
		var controller := _player()
		controller.preferences = prefs
		controller.forced_device = device
		var unit := _unit(controller)
		var label := "pad" if toggles else "keyboard"
		_axis(JOY_AXIS_LEFT_Y, -1.0)
		_button(JOY_BUTTON_LEFT_STICK, true)
		_button(JOY_BUTTON_RIGHT_STICK, true)
		var pressed := controller.produce(unit, 1)
		check(pressed.sprint and pressed.crouch, "%s: down = sprint and crouch" % label)
		_button(JOY_BUTTON_LEFT_STICK, false)
		_button(JOY_BUTTON_RIGHT_STICK, false)
		var released := controller.produce(unit, 2)
		check_eq(released.sprint, toggles, "%s: after release the sprint %s" % [label, "stays on (toggle)" if toggles else "stops (hold)"])
		check_eq(released.crouch, toggles, "%s: after release the crouch %s" % [label, "stays on (toggle)" if toggles else "stops (hold)"])
		if toggles:
			_button(JOY_BUTTON_LEFT_STICK, true)
			_button(JOY_BUTTON_RIGHT_STICK, true)
			var again := controller.produce(unit, 3)
			check(not again.sprint and not again.crouch, "pad: pressing again switches them off")
			_button(JOY_BUTTON_LEFT_STICK, false)
			_button(JOY_BUTTON_RIGHT_STICK, false)
			controller.produce(unit, 4)
			# Calling twice in the same frame never toggles twice.
			_button(JOY_BUTTON_LEFT_STICK, true)
			var first := controller.produce(unit, 5)
			var second := controller.produce(unit, 6)
			check(first.sprint and second.sprint, "the same press read twice does not toggle twice")
			_button(JOY_BUTTON_LEFT_STICK, false)
			# A toggled sprint ends when the player stops moving.
			controller.produce(unit, 7)
			_axis(JOY_AXIS_LEFT_Y, 0.0)
			var stopped := controller.produce(unit, 8)
			check(not stopped.sprint, "a toggled sprint ends when the stick comes back to the centre")
			_axis(JOY_AXIS_LEFT_Y, -1.0)
			check(not controller.produce(unit, 9).sprint, "and does not start again by itself")
		unit.free()
	# Changing the mode while playing is live.
	_release_all()
	await tree.process_frame
	var live := _player()
	live.preferences = prefs
	live.forced_device = InputDeviceService.Device.KEYBOARD_MOUSE
	var live_unit := _unit(live)
	prefs.sprint_mode_keyboard = PlayerPreferences.HoldMode.TOGGLE
	_key(KEY_W, true)
	_key(KEY_SHIFT, true)
	live.produce(live_unit, 1)
	_key(KEY_SHIFT, false)
	check(live.produce(live_unit, 2).sprint, "keyboard sprint set to toggle in the preferences: it toggles, no restart")
	_release_all()
	live_unit.free()
	return true


func test_gamepad_modes_follow_the_last_used_device() -> bool:
	var prefs := PlayerPreferences.new()
	var service := tree.root.get_node("InputDevices") as InputDeviceService
	service.clock_msec_override = 800000000
	service.last_device = InputDeviceService.Device.GAMEPAD
	_release_all()
	await tree.process_frame
	var controller := _player()
	controller.preferences = prefs
	var unit := _unit(controller)
	_axis(JOY_AXIS_LEFT_Y, -1.0)
	_button(JOY_BUTTON_LEFT_STICK, true)
	controller.produce(unit, 1)
	_button(JOY_BUTTON_LEFT_STICK, false)
	check(controller.produce(unit, 2).sprint, "the last used device is the gamepad: toggle")
	service.last_device = InputDeviceService.Device.KEYBOARD_MOUSE
	service.clock_msec_override = -1
	_release_all()
	unit.free()
	return true


func test_small_stick_tilt_dodges_and_sprints_in_the_right_direction() -> bool:
	var settings := InputSettings.default()
	var small := settings.move_stick.inner_deadzone + 0.07 # just out of the dead zone: shaped length about 0.1
	var shaped := settings.move_stick.shape(Vector2(small, 0.0)).length()
	check(shaped > 0.0 and shaped < 0.2, "the test tilt is a small one (shaped %f)" % shaped)
	var dodge := await _command_after(func() -> void:
		_axis(JOY_AXIS_LEFT_X, -small)
		_button(JOY_BUTTON_B, true))
	check(dodge.dodge and dodge.dodge_direction.is_equal_approx(Vector2(-1.0, 0.0)), "B + a small push left: a dodge to the left, not a step back (got %s)" % dodge.dodge_direction)
	var diagonal := await _command_after(func() -> void:
		_axis(JOY_AXIS_LEFT_X, small)
		_axis(JOY_AXIS_LEFT_Y, -small)
		_button(JOY_BUTTON_B, true))
	check(absf(diagonal.dodge_direction.length() - 1.0) < 0.0001 and diagonal.dodge_direction.x > 0.0 and diagonal.dodge_direction.y > 0.0, "a small diagonal gives a unit direction")
	var back := await _command_after(func() -> void: _button(JOY_BUTTON_B, true))
	check(back.dodge and back.dodge_direction == Vector2.ZERO, "no push: no direction, the unit steps back")
	var held_prefs := PlayerPreferences.new()
	held_prefs.sprint_mode_gamepad = PlayerPreferences.HoldMode.HOLD
	var sprint := await _command_after(func() -> void:
		_axis(JOY_AXIS_LEFT_Y, -small)
		_button(JOY_BUTTON_LEFT_STICK, true), null, held_prefs, InputDeviceService.Device.GAMEPAD)
	check(sprint.sprint and absf(sprint.move.length() - 1.0) < 0.0001 and sprint.move.y > 0.0, "sprinting with a small tilt: full speed forward (got %s)" % sprint.move)
	var walking := await _command_after(func() -> void: _axis(JOY_AXIS_LEFT_Y, -small))
	check(walking.move.length() < 0.2, "without sprint the small tilt stays a small pace")
	var keys := await _command_after(func() -> void:
		_key(KEY_W, true)
		_key(KEY_SHIFT, true), null, held_prefs, InputDeviceService.Device.KEYBOARD_MOUSE)
	check_eq(keys.move, Vector2(0.0, 1.0), "the keyboard sprint is unchanged")
	return true


# --- Window focus, mouse capture ------------------------------------------------------------------

func test_the_gamepad_is_ignored_while_the_window_has_no_focus() -> bool:
	var service := tree.root.get_node("InputDevices") as InputDeviceService
	var focus_events: Array[bool] = []
	var listener := func(focused: bool) -> void: focus_events.append(focused)
	service.focus_changed.connect(listener)
	_release_all()
	await tree.process_frame
	var controller := _player()
	var unit := _unit(controller)
	_axis(JOY_AXIS_LEFT_Y, -1.0)
	_axis(JOY_AXIS_RIGHT_X, 1.0)
	_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	check(controller.produce(unit, 1).move.y > 0.5, "with the focus the stick moves the unit")
	service._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not service.window_focused, "the service knows the focus is gone")
	var yaw_before := controller.live_look().x
	for i: int in 30:
		controller._process(1.0 / 60.0)
	check_eq(controller.live_look().x, yaw_before, "no camera turn during an alt-tab")
	var away := controller.produce(unit, 2)
	check(away.move == Vector2.ZERO and not away.attack_pressed and not away.sprint, "no movement and no new action during an alt-tab")
	check(away.attack_released, "a held attack is released for the unit")
	service._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(service.window_focused, "focus back")
	check(controller.produce(unit, 3).move.y > 0.5, "and the unit answers again")
	check_eq(focus_events, [false, true], "focus_changed was emitted for both")
	service.focus_changed.disconnect(listener)
	_release_all()
	unit.free()
	return true


func test_the_gamepad_works_when_the_mouse_is_not_captured() -> bool:
	var previous := Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var controller := _player() # capture_mouse = false
	var unit := _unit(controller)
	_release_all()
	_axis(JOY_AXIS_LEFT_Y, -1.0)
	_button(JOY_BUTTON_A, true)
	_axis(JOY_AXIS_RIGHT_X, 1.0)
	var cmd := controller.produce(unit, 1)
	check(cmd.move.y > 0.5 and cmd.jump, "capture_mouse off: the gamepad drives the unit with the mouse released")
	var yaw := controller.live_look().x
	for i: int in 20:
		controller._process(1.0 / 60.0)
	check(controller.live_look().x < yaw, "and the right stick turns the camera")
	Input.mouse_mode = previous
	_release_all()
	unit.free()
	return true


# --- Camera preferences, live -----------------------------------------------------------------------

func test_the_camera_follows_the_preferences_live() -> bool:
	var prefs := PlayerPreferences.current()
	prefs.reset_to_defaults()
	var rig := UnitCameraRig.new()
	tree.root.add_child(rig)
	check_eq(rig.camera.fov, 72.0, "default third person fov")
	check_eq(rig.settings.arm_length, 3.0, "default distance")
	check_eq(rig.settings.shoulder_side, 1, "default shoulder")
	prefs.fov_third_person = 100.0
	check_eq(rig.camera.fov, 100.0, "the field of view changes at once")
	prefs.camera_distance = 6.0
	check_eq(rig.settings.arm_length, 6.0, "the distance changes at once")
	prefs.shoulder_side = -1
	check_eq(rig.settings.shoulder_side, -1, "the shoulder changes at once")
	prefs.fov_first_person = 60.0
	check_eq(rig.camera.fov, 100.0, "the first person fov does not touch the third person view")
	rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON)
	check_eq(rig.camera.fov, 60.0, "the first person view uses its own")
	prefs.fov_first_person = 95.0
	check_eq(rig.camera.fov, 95.0, "and follows live too")
	# The shared camera resource on disk is not touched.
	var disk := load("res://game/data/camera/unit_camera.tres") as UnitCameraSettings
	check_eq(disk.fov, 72.0, "unit_camera.tres keeps its own values (the rig works on a copy)")
	check_eq(disk.arm_length, 3.0, "also its distance")
	rig.queue_free()
	# A rig given its own settings keeps them.
	var custom := (load("res://game/data/camera/unit_camera.tres") as UnitCameraSettings).duplicate() as UnitCameraSettings
	custom.shoulder_side = -1
	custom.arm_length = 4.5
	var own := UnitCameraRig.new()
	own.settings = custom
	tree.root.add_child(own)
	prefs.camera_distance = 8.0
	check_eq(own.settings.arm_length, 4.5, "a rig built with its own settings ignores the preferences")
	own.queue_free()
	prefs.reset_to_defaults()
	await tree.process_frame
	return true


# --- Bindings added by the review --------------------------------------------------------------------

func test_squad_5_is_f5_on_the_keyboard_and_the_overlay_left_f3() -> bool:
	var squad_5 := InputMap.action_get_events("squad_5")
	check_eq(squad_5.size(), 1, "squad_5 has one binding")
	check_eq((squad_5[0] as InputEventKey).physical_keycode, KEY_F5, "F5, keyboard only (the d-pad has four directions)")
	var f3 := InputMap.action_get_events("squad_3")[0] as InputEventKey
	check_eq(f3.physical_keycode, KEY_F3, "squad_3 keeps F3")
	var overlay := DebugOverlay.new()
	check_eq(overlay.toggle_key, KEY_F12, "the performance overlay moved to F12")
	overlay.free()
	return true


func test_write_input_map_is_idempotent_and_safe() -> bool:
	var path := ProjectSettings.globalize_path("res://project.godot")
	var before := FileAccess.get_file_as_string(path)
	check(before.contains("\n[input]\n"), "project.godot has its [input] section")
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tools/write_input_map.gd"], output, true)
	check_eq(code, 0, "the tool runs")
	var after := FileAccess.get_file_as_string(path)
	check(after == before, "running it again gives the very same project.godot")
	check(not FileAccess.file_exists(path + ".tmp"), "no temporary file is left behind")
	return true


# --- Phase 2b: the bow and the crossbow on the player's inputs ---------------------------------

## A bow in the hands, a trigger held (steady or wobbling over the press threshold, under it but above the release one)
## and let go at `release_at`: the states of the bow, the highest tension and the arrows loosed.
func _bow_trigger_run(wobble: bool, ticks: int, release_at: int) -> Dictionary:
	_release_all()
	await tree.process_frame
	ProjectileSystem.reset()
	var controller := _player()
	var unit := _unit(controller)
	unit.equipment.slot = Unit.WeaponSlot.BOW
	unit.ranged.reset()
	unit.ranged.set_nocked(true)
	var units: Array[Unit] = [unit]
	var loosed: Array[int] = [0]
	unit.projectile_loosed.connect(func(_index: int, _tension: float, _muzzle: Vector3, _velocity: Vector3) -> void: loosed[0] += 1)
	var settings := InputSettings.default()
	var high := settings.trigger_press_threshold + 0.05
	var low := (settings.trigger_press_threshold + settings.trigger_release_threshold) * 0.5
	var states: Array[int] = []
	var peak := 0.0
	for i: int in ticks:
		var value := high
		if wobble:
			value = high if i % 2 == 0 else low
		if i >= release_at:
			value = 0.0
		_axis(JOY_AXIS_TRIGGER_RIGHT, value)
		fx.step(units, 1)
		states.append(unit.ranged.state)
		peak = maxf(peak, unit.ranged.tension)
	var result := {"runs": Phase2Fixture.runs(states), "peak": peak, "loosed": loosed[0], "ammo": unit.ranged.ammo_left()}
	_release_all()
	unit.free()
	ProjectileSystem.reset()
	return result


func test_a_wobbling_trigger_keeps_the_draw_of_the_bow() -> bool:
	var steady := await _bow_trigger_run(false, 220, 130)
	var wobbling := await _bow_trigger_run(true, 220, 130)
	check_eq(steady["loosed"], 1, "a steady trigger draws the bow and looses one arrow when let go")
	check(steady["peak"] >= 0.99, "the bow went to full tension (%.2f)" % steady["peak"])
	check_eq(wobbling["loosed"], 1, "a trigger wobbling around the threshold still looses exactly one arrow")
	check(wobbling["peak"] >= 0.99, "and the draw is not undone by the wobble (peak %.2f)" % wobbling["peak"])
	check_eq(wobbling["runs"], steady["runs"], "the bow goes through the very same states")
	check_eq(wobbling["ammo"], steady["ammo"], "and spends the same ammunition")
	return true


func test_the_command_carries_the_weapon_and_interact_fields() -> bool:
	var cmd := UnitCommand.new()
	cmd.select_weapon = Unit.WeaponSlot.CROSSBOW
	cmd.interact = true
	var copy := UnitCommand.from_array(cmd.to_array())
	check_eq(copy.select_weapon, Unit.WeaponSlot.CROSSBOW, "select_weapon survives the array round trip")
	check(copy.interact, "interact survives it too")
	check_eq(copy.to_array(), cmd.to_array(), "the whole command is the same")
	check_eq(UnitCommand.new().select_weapon, -1, "no weapon change by default")
	cmd.select_weapon = 9
	cmd.sanitize()
	check_eq(cmd.select_weapon, 2, "an out-of-range slot is clamped")
	return true


func test_the_wheel_and_the_dpad_with_rb_change_the_weapon() -> bool:
	var down := await _command_after(func() -> void: _mouse(MOUSE_BUTTON_WHEEL_DOWN, true))
	check_eq(down.select_weapon, Unit.WeaponSlot.BOW, "wheel down: next weapon (sword -> bow)")
	var up := await _command_after(func() -> void: _mouse(MOUSE_BUTTON_WHEEL_UP, true))
	check_eq(up.select_weapon, Unit.WeaponSlot.CROSSBOW, "wheel up: previous weapon wraps (sword -> crossbow)")
	var pad := await _command_after(func() -> void:
		_button(JOY_BUTTON_RIGHT_SHOULDER, true)
		_button(JOY_BUTTON_DPAD_RIGHT, true))
	check_eq(pad.select_weapon, Unit.WeaponSlot.BOW, "RB + d-pad right: next weapon")
	var back := await _command_after(func() -> void:
		_button(JOY_BUTTON_RIGHT_SHOULDER, true)
		_button(JOY_BUTTON_DPAD_LEFT, true))
	check_eq(back.select_weapon, Unit.WeaponSlot.CROSSBOW, "RB + d-pad left: previous weapon")
	var squads := await _command_after(func() -> void: _button(JOY_BUTTON_DPAD_RIGHT, true))
	check_eq(squads.select_weapon, -1, "the d-pad alone is the squads': no weapon change")
	var none := await _command_after(func() -> void: pass)
	check_eq(none.select_weapon, -1, "nothing pressed, nothing changes")
	var interact := await _command_after(func() -> void: _key(KEY_E, true))
	check(interact.interact, "E is interact")
	var pad_interact := await _command_after(func() -> void: _button(JOY_BUTTON_X, true))
	check(pad_interact.interact, "X is interact")
	return true


# --- The choices of a bind (docs/TECH.md 5.13) ------------------------------------------------------------------------------------

## The command of a fighter in a bind after `press` has injected its events.
func _bound_command(press: Callable, bound: bool = true) -> UnitCommand:
	_release_all()
	await tree.process_frame
	await tree.process_frame
	var controller := _player()
	var unit := _unit(controller)
	if bound:
		unit.combat.state = Unit.CombatState.BOUND
	press.call()
	var cmd := controller.produce(unit, 5)
	_release_all()
	unit.combat.state = Unit.CombatState.IDLE
	unit.free()
	return cmd


func test_the_three_choices_of_a_bind_are_on_the_keyboard_and_the_mouse() -> bool:
	for action: String in ["bind_force", "bind_disengage", "bind_break"]:
		check(InputMap.has_action(action), "%s is an action of the InputMap (remappable like the others)" % action)
	var force := await _bound_command(func() -> void: _mouse(MOUSE_BUTTON_LEFT, true))
	check_eq(force.bind_choice, Bind.Choice.FORCE, "the left button forces (the button of the blow: one presses on)")
	var disengage := await _bound_command(func() -> void: _key(KEY_SPACE, true))
	check_eq(disengage.bind_choice, Bind.Choice.DISENGAGE, "space disengages (the button of the jump)")
	var break_off := await _bound_command(func() -> void: _key(KEY_ALT, true))
	check_eq(break_off.bind_choice, Bind.Choice.BREAK, "alt breaks (the button of the dodge)")
	var nothing := await _bound_command(func() -> void: pass)
	check_eq(nothing.bind_choice, 0, "no press, no choice")
	return true


func test_the_three_choices_of_a_bind_are_on_the_gamepad() -> bool:
	var settings := InputSettings.default()
	var force := await _bound_command(func() -> void: _axis(JOY_AXIS_TRIGGER_RIGHT, settings.trigger_press_threshold + 0.1))
	check_eq(force.bind_choice, Bind.Choice.FORCE, "the right trigger forces")
	var disengage := await _bound_command(func() -> void: _button(JOY_BUTTON_A, true))
	check_eq(disengage.bind_choice, Bind.Choice.DISENGAGE, "A disengages")
	var break_off := await _bound_command(func() -> void: _button(JOY_BUTTON_B, true))
	check_eq(break_off.bind_choice, Bind.Choice.BREAK, "B breaks")
	return true


func test_in_a_bind_the_buttons_of_the_blow_the_dodge_and_the_jump_make_no_blow_dodge_or_jump() -> bool:
	var pressed := await _bound_command(func() -> void:
		_mouse(MOUSE_BUTTON_LEFT, true)
		_key(KEY_SPACE, true)
		_key(KEY_ALT, true))
	check(not pressed.attack_pressed and not pressed.jump and not pressed.dodge, "the same buttons choose, they do not strike, jump or dodge")
	check_eq(pressed.bind_choice, Bind.Choice.FORCE, "force comes first when several are pressed together (deterministic)")
	var free_jump := await _bound_command(func() -> void: _key(KEY_SPACE, true), false)
	check(free_jump.jump and free_jump.bind_choice == 0, "out of a bind the same button jumps and chooses nothing")
	var free_attack := await _bound_command(func() -> void: _mouse(MOUSE_BUTTON_LEFT, true), false)
	check(free_attack.attack_pressed and free_attack.bind_choice == 0, "and the left button strikes")
	return true
