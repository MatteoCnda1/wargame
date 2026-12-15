extends TestSuite
## Phase 3, tactical view: the maths of the high camera on a flat ground (docs/TECH.md 5.8). The same input gives the same
## motion at any frame rate, the speeds follow the distance, the zoom has bounds and keeps the point under the cursor.

var _settings: TacticalViewSettings


func before_all() -> void:
	_settings = TacticalViewSettings.default()


func _camera() -> TacticalCamera:
	var camera := TacticalCamera.new()
	camera.settings = _settings
	tree.root.add_child(camera)
	return camera


func _run(camera: TacticalCamera, input: TacticalCameraInput, seconds: float, fps: float) -> void:
	var frames := int(round(seconds * fps))
	for i: int in frames:
		camera.step(input, 1.0 / fps)


func _same_pose(a: TacticalCamera, b: TacticalCamera, tolerance: float, label: String) -> void:
	check(a.focus.distance_to(b.focus) < tolerance, "%s: the look point (%s against %s)" % [label, a.focus, b.focus])
	check(absf(a.yaw - b.yaw) < tolerance * 0.01, "%s: the yaw" % label)
	check(absf(a.pitch - b.pitch) < tolerance * 0.01, "%s: the pitch" % label)
	check(absf(a.distance - b.distance) < tolerance, "%s: the distance (%.4f against %.4f)" % [label, a.distance, b.distance])
	check(a.pose().origin.distance_to(b.pose().origin) < tolerance * 2.0, "%s: the position of the camera" % label)


func test_every_motion_is_the_same_at_30_and_at_144_frames_per_second() -> bool:
	var cases: Dictionary = {}
	var pan := TacticalCameraInput.new()
	pan.pan = Vector2(0.6, 0.8)
	cases["pan"] = pan
	var boost := TacticalCameraInput.new()
	boost.pan = Vector2(1.0, 0.0)
	boost.boost = true
	cases["pan with the boost"] = boost
	var edge := TacticalCameraInput.new()
	edge.edge_pan = Vector2(-0.5, 0.5)
	cases["edge scrolling"] = edge
	var rotate := TacticalCameraInput.new()
	rotate.rotate = 1.0
	cases["rotation"] = rotate
	var tilt := TacticalCameraInput.new()
	tilt.tilt = -1.0
	cases["tilt"] = tilt
	var analog := TacticalCameraInput.new()
	analog.zoom_axis = 0.7
	cases["analog zoom"] = analog
	for label: String in cases:
		var input: TacticalCameraInput = cases[label]
		var reference := _camera()
		reference.place(Vector3(10.0, 0.0, -20.0), 0.4, deg_to_rad(50.0), 60.0)
		_run(reference, input, 1.0, 60.0)
		for fps: float in [30.0, 144.0, 240.0]:
			var other := _camera()
			other.place(Vector3(10.0, 0.0, -20.0), 0.4, deg_to_rad(50.0), 60.0)
			_run(other, input, 1.0, fps)
			_same_pose(reference, other, 0.02, "%s at %.0f fps" % [label, fps])
			other.queue_free()
		reference.queue_free()
	return true


func test_wheel_zoom_is_the_same_at_any_frame_rate() -> bool:
	var results: Array[float] = []
	for fps: float in [30.0, 60.0, 144.0]:
		var camera := _camera()
		camera.place(Vector3.ZERO, 0.0, deg_to_rad(50.0), 100.0)
		var notch := TacticalCameraInput.new()
		notch.zoom_steps = 3.0
		camera.step(notch, 1.0 / fps)
		_run(camera, TacticalCameraInput.new(), 0.5 - 1.0 / fps, fps)
		results.append(camera.distance)
		check(absf(camera.wanted_distance - 100.0 * pow(_settings.wheel_step_factor, 3.0)) < 1e-3, "three notches ask for %.1f m" % camera.wanted_distance)
		camera.queue_free()
	check(absf(results[0] - results[1]) < 0.01 and absf(results[1] - results[2]) < 0.01, "the distance after the notches: %s" % [results])
	check(results[0] < 100.0 and results[0] > 100.0 * pow(_settings.wheel_step_factor, 3.0) - 0.01, "and it is on its way to the asked distance")
	return true


func test_pan_speed_is_proportional_to_the_distance() -> bool:
	var travelled: Array[float] = []
	for distance: float in [20.0, 40.0, 80.0]:
		var camera := _camera()
		camera.place(Vector3.ZERO, 0.0, deg_to_rad(50.0), distance)
		var input := TacticalCameraInput.new()
		input.pan = Vector2(0.0, 1.0)
		_run(camera, input, 2.0, 60.0)
		travelled.append(camera.focus.distance_to(Vector3.ZERO))
		camera.queue_free()
	check(absf(travelled[1] / travelled[0] - 2.0) < 0.02 and absf(travelled[2] / travelled[1] - 2.0) < 0.02, "twice the distance, twice the way (%s)" % [travelled])
	# At rest the speed is the setting.
	var camera := _camera()
	camera.place(Vector3.ZERO, 0.0, deg_to_rad(50.0), 50.0)
	var input := TacticalCameraInput.new()
	input.pan = Vector2(0.0, 1.0)
	_run(camera, input, 3.0, 60.0)
	var before := camera.focus
	_run(camera, input, 1.0, 60.0)
	var speed := camera.focus.distance_to(before)
	check(absf(speed - _settings.pan_speed_per_distance * 50.0) < 0.2, "settled speed is %.1f m/s per the settings (%.2f)" % [_settings.pan_speed_per_distance * 50.0, speed])
	var boost := TacticalCameraInput.new()
	boost.pan = Vector2(0.0, 1.0)
	boost.boost = true
	_run(camera, boost, 3.0, 60.0)
	before = camera.focus
	_run(camera, boost, 1.0, 60.0)
	check(absf(camera.focus.distance_to(before) - speed * _settings.pan_boost) < 0.5, "the boost multiplies it by %.1f" % _settings.pan_boost)
	camera.queue_free()
	return true


func test_pan_follows_the_view_direction() -> bool:
	var camera := _camera()
	camera.place(Vector3.ZERO, deg_to_rad(90.0), deg_to_rad(50.0), 40.0) # yaw 90: looking towards -X
	var input := TacticalCameraInput.new()
	input.pan = Vector2(0.0, 1.0)
	_run(camera, input, 1.0, 60.0)
	check(camera.focus.x < -5.0 and absf(camera.focus.z) < 0.01, "forward goes where the camera looks (%s)" % camera.focus)
	camera.place(Vector3.ZERO, 0.0, deg_to_rad(50.0), 40.0)
	input.pan = Vector2(1.0, 0.0)
	_run(camera, input, 1.0, 60.0)
	check(camera.focus.x > 5.0 and absf(camera.focus.z) < 0.01, "right goes to the right of the view (%s)" % camera.focus)
	camera.queue_free()
	return true


func test_zoom_stays_within_its_bounds() -> bool:
	var camera := _camera()
	camera.place(Vector3.ZERO, 0.0, deg_to_rad(50.0), 50.0)
	var in_hard := TacticalCameraInput.new()
	in_hard.zoom_axis = 1.0
	in_hard.zoom_steps = 50.0
	_run(camera, in_hard, 3.0, 60.0)
	check(camera.distance >= _settings.distance_min - 1e-4 and camera.wanted_distance == _settings.distance_min, "zoomed in as far as the minimum (%.3f)" % camera.distance)
	var out_hard := TacticalCameraInput.new()
	out_hard.zoom_axis = -1.0
	out_hard.zoom_steps = -50.0
	_run(camera, out_hard, 8.0, 60.0)
	check(camera.distance <= _settings.distance_max + 1e-4 and camera.wanted_distance == _settings.distance_max, "and out as far as the maximum (%.3f)" % camera.distance)
	var tilt := TacticalCameraInput.new()
	tilt.tilt = 1.0
	_run(camera, tilt, 10.0, 60.0)
	check(is_equal_approx(camera.pitch, deg_to_rad(_settings.pitch_max_degrees)), "the tilt stops at the highest angle")
	tilt.tilt = -1.0
	_run(camera, tilt, 10.0, 60.0)
	check(is_equal_approx(camera.pitch, deg_to_rad(_settings.pitch_min_degrees)), "and at the lowest")
	camera.queue_free()
	return true


func test_orbit_turns_and_tilts_by_the_given_angle() -> bool:
	var camera := _camera()
	camera.place(Vector3.ZERO, 0.0, deg_to_rad(50.0), 50.0)
	var input := TacticalCameraInput.new()
	input.orbit = Vector2(0.3, -0.1)
	camera.step(input, 1.0 / 60.0)
	check(absf(camera.yaw - 0.3) < 1e-6 and absf(camera.pitch - (deg_to_rad(50.0) - 0.1)) < 1e-6, "the orbit adds its angles")
	var turn := TacticalCameraInput.new()
	turn.orbit = Vector2(PI, 0.0)
	camera.step(turn, 1.0 / 60.0)
	check(absf(camera.yaw) <= PI + 1e-6, "the yaw stays within -PI..PI (%.3f)" % camera.yaw)
	camera.queue_free()
	return true


## Zooming with the cursor on a ground point leaves that point under the cursor (on flat ground this is exact).
func test_zoom_keeps_the_point_under_the_cursor() -> bool:
	var size := Vector2(1600.0, 900.0)
	var screen := Vector2(1100.0, 300.0)
	var results: Array[float] = []
	for fps: float in [30.0, 144.0]:
		var camera := _camera()
		camera.place(Vector3(5.0, 0.0, 5.0), 0.7, deg_to_rad(50.0), 90.0)
		var before := MapPicker.pick(camera.pose(), _settings.fov, size, screen, null, [], null, _settings, 0.0)
		check(before.has_point, "the cursor is on the ground")
		var input := TacticalCameraInput.new()
		input.anchor_valid = true
		input.anchor = before.point
		input.zoom_steps = 4.0
		camera.step(input, 1.0 / fps)
		input.zoom_steps = 0.0
		for i: int in int(fps):
			camera.step(input, 1.0 / fps)
		var after := MapPicker.pick(camera.pose(), _settings.fov, size, screen, null, [], null, _settings, 0.0)
		results.append(before.point.distance_to(after.point))
		check(camera.distance < 60.0, "and it zoomed in (%.1f m)" % camera.distance)
		camera.queue_free()
	check(results[0] < 0.01 and results[1] < 0.01, "the ground point under the cursor moved by %s m only" % [results])
	# Without the option, the same zoom slides the view under the cursor.
	var plain := _settings.duplicate() as TacticalViewSettings
	plain.zoom_to_cursor = false
	var camera := TacticalCamera.new()
	camera.settings = plain
	tree.root.add_child(camera)
	camera.place(Vector3(5.0, 0.0, 5.0), 0.7, deg_to_rad(50.0), 90.0)
	var start := MapPicker.pick(camera.pose(), plain.fov, size, screen, null, [], null, plain, 0.0)
	var input := TacticalCameraInput.new()
	input.anchor_valid = true
	input.anchor = start.point
	input.zoom_steps = 4.0
	camera.step(input, 1.0 / 60.0)
	for i: int in 60:
		camera.step(TacticalCameraInput.new(), 1.0 / 60.0)
	var end := MapPicker.pick(camera.pose(), plain.fov, size, screen, null, [], null, plain, 0.0)
	check(start.point.distance_to(end.point) > 5.0, "zoom_to_cursor off: the point moves (%.1f m)" % start.point.distance_to(end.point))
	camera.queue_free()
	return true


func test_the_camera_looks_at_the_look_point() -> bool:
	var camera := _camera()
	for yaw: float in [0.0, 1.2, -2.5]:
		for pitch: float in [12.0, 55.0, 84.0]:
			camera.place(Vector3(3.0, 0.0, -7.0), yaw, deg_to_rad(pitch), 33.0)
			var pose := camera.pose()
			var to_focus := (camera.focus - pose.origin).normalized()
			check((-pose.basis.z).angle_to(to_focus) < 1e-4, "yaw %.1f pitch %.0f: the view axis goes through the look point" % [yaw, pitch])
			check(absf(pose.origin.distance_to(camera.focus) - 33.0) < 1e-3, "at the asked distance")
			check(pose.origin.y > 0.0, "above the ground")
	camera.queue_free()
	return true


func test_the_ground_clearance_holds_on_flat_ground_at_the_lowest_angle() -> bool:
	var camera := _camera()
	camera.place(Vector3.ZERO, 0.0, deg_to_rad(_settings.pitch_min_degrees), _settings.distance_min)
	# 8 m at 10 degrees is 1.39 m of height: the camera is lifted to the clearance, and still looks at the point.
	check(camera.pose().origin.y >= _settings.ground_clearance - 1e-4, "lifted to the clearance (%.3f m)" % camera.pose().origin.y)
	var to_focus := (camera.focus - camera.pose().origin).normalized()
	check((-camera.pose().basis.z).angle_to(to_focus) < 1e-4, "and aimed at the look point from there")
	camera.queue_free()
	return true
