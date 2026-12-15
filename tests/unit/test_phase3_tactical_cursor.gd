extends TestSuite
## Phase 3, tactical view: the cursor (mouse and stick), the command a click gives, the preferences and the actions of the view
## (docs/TECH.md 5.7). Pure logic: no scene.

const WINDOW := Vector2(1920.0, 1080.0)

var _settings: TacticalViewSettings


func before_all() -> void:
	_settings = TacticalViewSettings.default()


func _cursor(at: Vector2 = WINDOW * 0.5) -> TacticalCursor:
	var cursor := TacticalCursor.new()
	cursor.set_viewport_size(WINDOW)
	cursor.place(at)
	return cursor


func _hold(cursor: TacticalCursor, raw: Vector2, seconds: float, fps: float, magnet: bool = false, targets: PackedVector2Array = PackedVector2Array(), speed: float = 0.85) -> void:
	for i: int in int(round(seconds * fps)):
		cursor.push(raw, 1.0 / fps, _settings, speed, magnet, targets)


# --- The virtual cursor -------------------------------------------------------------------------------------------------------

func test_stick_dead_zone_is_radial() -> bool:
	var inner := _settings.get_cursor_stick().inner_deadzone
	var cursor := _cursor()
	_hold(cursor, Vector2(inner * 0.95, 0.0), 1.0, 60.0)
	check_eq(cursor.position, WINDOW * 0.5, "a stick under the dead zone does not move the cursor")
	# Radial: both axes are small, the length is not.
	_hold(cursor, Vector2(inner * 0.8, inner * 0.8), 1.0, 60.0)
	check(cursor.position != WINDOW * 0.5, "0.8 of the dead zone on each axis is past it (radial, not per axis)")
	var diagonal := _cursor()
	_hold(diagonal, Vector2(inner * 0.6, inner * 0.6), 1.0, 60.0)
	check_eq(diagonal.position, WINDOW * 0.5, "while 0.6 on each axis is still inside")
	return true


func test_stick_response_curve() -> bool:
	var profile := _settings.get_cursor_stick()
	var span := 1.0 - profile.outer_deadzone - profile.inner_deadzone
	var half := profile.inner_deadzone + span * 0.5
	var full := _cursor(Vector2(0.0, WINDOW.y * 0.5))
	_hold(full, Vector2(1.0, 0.0), 0.5, 60.0)
	var gentle := _cursor(Vector2(0.0, WINDOW.y * 0.5))
	_hold(gentle, Vector2(half, 0.0), 0.5, 60.0)
	var expected := pow(0.5, profile.response_exponent)
	check(absf(gentle.position.x / full.position.x - expected) < 0.01, "half way through the stick travel gives %.2f of the speed (%.3f)" % [expected, gentle.position.x / full.position.x])
	check(gentle.position.x < full.position.x * 0.5, "the curve is finer near the centre, as the other sticks")
	return true


func test_cursor_speed_is_a_preference_in_window_heights_per_second() -> bool:
	var cursor := _cursor(Vector2(0.0, WINDOW.y * 0.5))
	_hold(cursor, Vector2(1.0, 0.0), 1.0, 60.0, false, PackedVector2Array(), 0.5)
	check(absf(cursor.position.x - 0.5 * WINDOW.y) < 0.01, "0.5 window heights per second: %.1f px in a second" % cursor.position.x)
	var window := TacticalCursor.new()
	window.set_viewport_size(Vector2(2560.0, 1440.0))
	window.place(Vector2(0.0, 720.0))
	for i: int in 60:
		window.push(Vector2(1.0, 0.0), 1.0 / 60.0, _settings, 0.5, false, PackedVector2Array())
	check(absf(window.position.x - 0.5 * 1440.0) < 0.01, "and it scales with the window (%.1f px at 1440p)" % window.position.x)
	return true


func test_cursor_motion_is_the_same_at_any_frame_rate() -> bool:
	var raw := Vector2(0.7, -0.4)
	var reference := _cursor()
	_hold(reference, raw, 1.0, 60.0)
	for fps: float in [30.0, 144.0, 240.0]:
		var other := _cursor()
		_hold(other, raw, 1.0, fps)
		check(other.position.distance_to(reference.position) < 0.05, "%.0f fps: the same place (%.4f px apart)" % [fps, other.position.distance_to(reference.position)])
	return true


func test_cursor_stays_in_the_window() -> bool:
	var cursor := _cursor(Vector2(WINDOW.x - 5.0, 5.0))
	_hold(cursor, Vector2(1.0, -1.0), 2.0, 60.0)
	check(cursor.position == Vector2(WINDOW.x, 0.0), "stopped at the corner (%s)" % cursor.position)
	cursor.set_viewport_size(Vector2(800.0, 600.0))
	check(cursor.position == Vector2(800.0, 0.0), "a smaller window pulls it back in")
	cursor.place(Vector2(-50.0, 9999.0))
	check(cursor.position == Vector2(0.0, 600.0), "and so does a mouse outside")
	return true


# --- The magnet ---------------------------------------------------------------------------------------------------------------

func test_magnet_pulls_lightly_and_only_while_the_stick_is_pushed() -> bool:
	var start := Vector2(960.0, 540.0)
	var target := PackedVector2Array([start + Vector2(0.0, -24.0)])
	# The stick pushed to the right, a unit just above the path: the cursor ends nearer to the unit with the magnet.
	var plain := _cursor(start)
	_hold(plain, Vector2(0.3, 0.0), 0.4, 60.0, false, target)
	var pulled := _cursor(start)
	_hold(pulled, Vector2(0.3, 0.0), 0.4, 60.0, true, target)
	check(pulled.position.distance_to(target[0]) < plain.position.distance_to(target[0]), "with the magnet the cursor is nearer the unit (%.1f against %.1f px)" % [pulled.position.distance_to(target[0]), plain.position.distance_to(target[0])])
	check_eq(pulled.magnet_index, 0, "the unit under the magnet is known")
	# It is light: it lingers (slower than without) but does not snap onto the unit.
	check(pulled.position.x < plain.position.x, "the cursor lingers near the unit (%.1f px against %.1f)" % [pulled.position.x, plain.position.x])
	check(pulled.position.distance_to(target[0]) > 2.0, "and it does not snap onto it")
	# At rest nothing pulls.
	var resting := _cursor(start)
	_hold(resting, Vector2.ZERO, 1.0, 60.0, true, target)
	check_eq(resting.position, start, "a stick at rest: the cursor stays where it is")
	# The player can always leave: pushed hard away, the cursor goes away.
	var leaving := _cursor(target[0])
	_hold(leaving, Vector2(-1.0, 0.0), 0.5, 60.0, true, target)
	check(leaving.position.x < target[0].x - 100.0, "pushed away, it leaves the unit (%.1f px away)" % (target[0].x - leaving.position.x))
	# Outside the radius the magnet is off.
	var far := _cursor(start)
	var far_target := PackedVector2Array([start + Vector2(0.0, -_settings.magnet_radius_px * 2.0)])
	_hold(far, Vector2(0.3, 0.0), 0.2, 60.0, true, far_target)
	check_eq(far.magnet_index, -1, "no unit within the radius: no magnet")
	return true


# --- Edge scrolling -----------------------------------------------------------------------------------------------------------

func test_edge_scrolling() -> bool:
	var margin := 14.0
	var cursor := _cursor()
	check_eq(cursor.edge_pan(margin), Vector2.ZERO, "the middle of the window pans nothing")
	cursor.place(Vector2(0.0, WINDOW.y * 0.5))
	check_eq(cursor.edge_pan(margin), Vector2(-1.0, 0.0), "the left edge: full speed to the left")
	cursor.place(Vector2(WINDOW.x, WINDOW.y * 0.5))
	check_eq(cursor.edge_pan(margin), Vector2(1.0, 0.0), "the right edge")
	cursor.place(Vector2(WINDOW.x * 0.5, 0.0))
	check_eq(cursor.edge_pan(margin), Vector2(0.0, 1.0), "the top edge pushes forward")
	cursor.place(Vector2(WINDOW.x * 0.5, WINDOW.y))
	check_eq(cursor.edge_pan(margin), Vector2(0.0, -1.0), "the bottom edge pulls back")
	cursor.place(Vector2(margin * 0.5, WINDOW.y * 0.5))
	check(absf(cursor.edge_pan(margin).x + 0.5) < 1e-5, "half way into the margin: half speed")
	cursor.place(Vector2(0.0, 0.0))
	check(absf(cursor.edge_pan(margin).length() - 1.0) < 1e-5, "a corner is not faster than an edge")
	check_eq(cursor.edge_pan(0.0), Vector2.ZERO, "no margin, no scrolling")
	return true


# --- Projection ---------------------------------------------------------------------------------------------------------------

func test_a_point_projected_then_cast_comes_back() -> bool:
	var pose := Transform3D(Basis.from_euler(Vector3(-0.9, 0.4, 0.0)), Vector3(20.0, 50.0, 30.0))
	for i: int in 20:
		var screen := Vector2(fmod(float(i) * 91.0, WINDOW.x), fmod(float(i) * 53.0, WINDOW.y))
		var ray := TacticalProjection.ray_direction(pose, 55.0, WINDOW, screen)
		var world := pose.origin + ray * (10.0 + float(i) * 7.0)
		var back := TacticalProjection.project(pose, 55.0, WINDOW, world)
		check(Vector2(back.x, back.y).distance_to(screen) < 0.01, "%s goes back to its pixel (%.4f px off)" % [screen, Vector2(back.x, back.y).distance_to(screen)])
	check(is_nan(TacticalProjection.project(pose, 55.0, WINDOW, pose.origin - pose.basis.z * -5.0).x), "a point behind the camera has no pixel")
	return true


func test_a_frame_projects_like_the_single_call() -> bool:
	var pose := Transform3D(Basis.from_euler(Vector3(-0.7, -0.5, 0.0)), Vector3(-12.0, 30.0, 18.0))
	var frame := TacticalProjection.Frame.new(pose, 55.0, WINDOW)
	var worst := 0.0
	for i: int in 200:
		var world := Vector3(fmod(float(i) * 7.3, 60.0) - 30.0, fmod(float(i) * 1.7, 4.0), fmod(float(i) * 3.1, 60.0) - 30.0)
		var one := TacticalProjection.project(pose, 55.0, WINDOW, world)
		var many := frame.project(world)
		if is_nan(one.x):
			check(is_nan(many.x), "behind the camera in both")
		else:
			worst = maxf(worst, Vector3(one.x - many.x, one.y - many.y, one.z - many.z).length())
	check(worst < 1e-3, "the same pixel and depth as the single call (worst %.6f)" % worst)
	check(absf(frame.focal - WINDOW.y * 0.5 / tan(deg_to_rad(55.0) * 0.5)) < 1e-6, "the focal length in pixels")
	return true


# --- The command ---------------------------------------------------------------------------------------------------------------

func test_the_command_carries_the_player_and_survives_the_wire() -> bool:
	var point := TacticalCommand.designate_point(3, 1, 777, Vector3(12.5, 20.25, -40.0))
	check_eq(point.player_id, 3, "the player")
	check_eq(point.army_id, 1, "the army")
	check_eq(point.kind, TacticalCommand.Kind.DESIGNATE_POINT, "a point")
	var copy := TacticalCommand.from_array(point.to_array())
	check(copy != null and copy.to_array() == point.to_array(), "to_array / from_array round trip")
	check_eq(copy.point, Vector3(12.5, 20.25, -40.0), "the point is kept as it was")
	# Through JSON, as a replay file would.
	var through_json := TacticalCommand.from_array(JSON.parse_string(JSON.stringify(point.to_array())) as Array)
	check(through_json != null and through_json.to_array() == point.to_array(), "and through JSON")
	check(TacticalCommand.from_array([]) == null, "an empty array is refused")
	check(TacticalCommand.from_array(point.to_array().slice(0, 8)) == null, "a short one too")
	var bad_kind := point.to_array()
	bad_kind[0] = 9
	check(TacticalCommand.from_array(bad_kind) == null, "a kind that does not exist")
	var not_finite := point.to_array()
	not_finite[4] = NAN
	check(TacticalCommand.from_array(not_finite) == null, "a point that is not finite")
	var wrong_type := point.to_array()
	wrong_type[2] = "3"
	check(TacticalCommand.from_array(wrong_type) == null, "a player that is a string")
	check(point.describe().contains("player 3"), "the log line says the player")
	return true


func test_a_unit_command_names_the_unit() -> bool:
	var fixture := Phase2Fixture.new()
	fixture.greybox = true
	await fixture.setup(tree)
	var enemy := fixture.spawn(Vector3(4.0, 0.0, -6.0), 0.0, 9, null, 1)
	var command := TacticalCommand.designate_unit(2, 0, 55, enemy)
	check_eq(command.kind, TacticalCommand.Kind.DESIGNATE_UNIT, "a unit")
	check_eq(command.unit_id, 9, "its id")
	check_eq(command.unit_army_id, 1, "its army (so that orders know a friend from a foe)")
	check_eq(command.player_id, 2, "and the player who designated it")
	check(command.point.distance_to(enemy.global_position) < 1e-6, "and where it stood")
	var copy := TacticalCommand.from_array(command.to_array())
	check(copy != null and copy.unit_id == 9 and copy.unit_army_id == 1, "the wire keeps them")
	await fixture.teardown()
	return true


# --- Preferences and actions ------------------------------------------------------------------------------------------------------

func test_preferences_of_the_view() -> bool:
	var prefs := PlayerPreferences.new()
	check_eq(prefs.tactical_cursor_speed, 0.85, "cursor speed default")
	check_eq(prefs.tactical_pan_speed, 1.0, "pan speed default")
	check_eq(prefs.tactical_zoom_speed, 1.0, "zoom speed default")
	check(prefs.tactical_edge_scroll, "edge scrolling on")
	check(prefs.tactical_cursor_magnet, "magnet on")
	check_eq(prefs.tactical_time_scale, 1.0, "real time (GDD 14), the slow motion is the option")
	check(prefs.set_value(&"tactical_time_scale", 0.05), "set_value accepts the slow motion")
	check_eq(prefs.tactical_time_scale, 0.1, "and clamps it (never slower than a tenth)")
	prefs.set_value(&"tactical_cursor_speed", 99.0)
	check_eq(prefs.tactical_cursor_speed, 3.0, "the cursor speed is clamped")
	var changes: Array[int] = [0]
	prefs.changed.connect(func() -> void: changes[0] += 1)
	prefs.set_value(&"tactical_edge_scroll", false)
	check(changes[0] >= 1 and not prefs.tactical_edge_scroll, "a change is announced (the view follows it live)")
	var shipped := load(PlayerPreferences.DEFAULT_PATH) as PlayerPreferences
	check_eq(shipped.tactical_cursor_speed, 0.85, "the .tres has the same values")
	return true


func test_actions_of_the_view() -> bool:
	# Every action has a binding on the keyboard-mouse side, and on the gamepad side except the ones documented in write_input_map.gd.
	var without_gamepad: Array[String] = ["tactical_wheel_in", "tactical_wheel_out", "tactical_rotate_left", "tactical_rotate_right", "tactical_tilt_up", "tactical_tilt_down"]
	for action: String in ["tactical_view", "tactical_click", "tactical_zoom_in", "tactical_zoom_out", "tactical_wheel_in", "tactical_wheel_out",
			"tactical_rotate_left", "tactical_rotate_right", "tactical_tilt_up", "tactical_tilt_down", "tactical_orbit", "tactical_boost"]:
		check(InputMap.has_action(action), "action %s exists" % action)
		var keyboard := 0
		var pad := 0
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey or event is InputEventMouseButton:
				keyboard += 1
			elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
				pad += 1
			check_eq(event.device, -1, "%s: not tied to one device" % action)
		check(keyboard >= 1, "%s has a keyboard-mouse binding" % action)
		check(pad >= 1 or without_gamepad.has(action), "%s has a gamepad binding (or is a documented exception)" % action)
	# Triggers zoom, the wheel has its own actions (counted from events), A clicks, RB orbits.
	var axes := {"tactical_zoom_in": JOY_AXIS_TRIGGER_RIGHT, "tactical_zoom_out": JOY_AXIS_TRIGGER_LEFT}
	for action: String in axes:
		var found := false
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventJoypadMotion and (event as InputEventJoypadMotion).axis == axes[action]:
				found = true
		check(found, "%s is on its trigger" % action)
	var buttons := {"tactical_click": JOY_BUTTON_A, "tactical_orbit": JOY_BUTTON_RIGHT_SHOULDER, "tactical_boost": JOY_BUTTON_B, "tactical_view": JOY_BUTTON_BACK}
	for action: String in buttons:
		var found := false
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == buttons[action]:
				found = true
		check(found, "%s is on its gamepad button" % action)
	return true


func test_every_army_has_its_own_marker_shape() -> bool:
	var seen := {}
	for army: int in 5:
		var shape := _settings.marker_shape_for(army)
		check(not seen.has(shape), "army %d has a shape no other of the five has (%d)" % [army, shape])
		check(shape >= 0 and shape <= 4, "and one the shader draws")
		seen[shape] = true
	check_eq(_settings.marker_shape_for(7), _settings.marker_shape_for(2), "a sixth army and beyond wrap round")
	check_eq(_settings.marker_shape_for(-1), _settings.marker_shape_for(4), "and so does a negative id")
	check(_settings.ring_outline_width > 0.0, "the rings have a dark outline")
	return true


func test_settings_resource_is_complete() -> bool:
	var shipped := load(TacticalViewSettings.DEFAULT_PATH) as TacticalViewSettings
	check(shipped != null, "game/data/camera/tactical_view.tres loads")
	var fresh := TacticalViewSettings.new()
	for property: Dictionary in (TacticalViewSettings as Script).get_script_property_list():
		if (int(property["usage"]) & PROPERTY_USAGE_STORAGE) == 0 or (int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0:
			continue
		var key: String = property["name"]
		if key == "cursor_stick":
			continue
		check_eq(shipped.get(key), fresh.get(key), "%s: the .tres and the built-in default agree" % key)
	check(shipped.cursor_stick != null and shipped.cursor_stick.inner_deadzone > 0.0, "the cursor has its dead zone in the .tres")
	check(shipped.distance_min < shipped.start_distance and shipped.start_distance < shipped.distance_max, "the start distance is inside the zoom range")
	check(shipped.pitch_min_degrees < shipped.start_pitch_degrees and shipped.start_pitch_degrees < shipped.pitch_max_degrees, "and so is the start angle")
	return true
