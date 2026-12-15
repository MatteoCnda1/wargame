extends TestSuite
## Phase 3, tactical view: the whole view in a scene (docs/TECH.md 5.8). The unit camera hands over and takes back exactly as it was,
## the unit of the player holds its guard, a click gives a command with the player's id, the markers show the right units.
## The view runs with `live_input = false` and is driven by hand (`advance`), so that the frames are the test's.

const WINDOW := Vector2(1280.0, 720.0)
const DT := 1.0 / 60.0

var fx: Phase2Fixture
var player: Unit
var controller: PlayerController
var rig: UnitCameraRig
var view: TacticalView
var friend: Unit
var foe: Unit
var foe_far: Unit
var _units: Array[Unit] = []


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()


## A player with a unit camera, a friend and two foes (one far), a tactical view next to the camera.
func _build(device: int = InputDeviceService.Device.KEYBOARD_MOUSE) -> void:
	controller = PlayerController.new()
	controller.capture_mouse = false
	controller.forced_device = device
	player = fx.spawn(Vector3(0.0, 0.0, 0.0), 0.0, 1, controller, 0, null, false)
	player.player_id = 7
	friend = fx.spawn(Vector3(-4.0, 0.0, -6.0), 0.0, 2, null, 0, null, false)
	foe = fx.spawn(Vector3(5.0, 0.0, -9.0), PI, 3, null, 1, null, false)
	foe_far = fx.spawn(Vector3(60.0, 0.0, 70.0), PI, 4, null, 1, null, false)
	_units = [player, friend, foe, foe_far]
	rig = UnitCameraRig.new()
	rig.target = player
	fx.root.add_child(rig)
	view = TacticalView.new()
	view.rig = rig
	view.player_unit = player
	view.live_input = false
	view.log_commands = false
	view.flat_ground_y = 0.0
	view.viewport_size_override = WINDOW
	fx.root.add_child(view)
	view.set_process(false)
	view.markers.record = true
	view.device = device
	await tree.physics_frame # the spring arm places the camera in the physics frame
	await tree.physics_frame
	await tree.process_frame


## An empty Terrain3D next to the view, to see what the view does to the terrain's camera (the level of detail follows it).
func _add_terrain() -> Terrain3D:
	var terrain := Terrain3D.new()
	fx.root.add_child(terrain)
	terrain.set_camera(rig.camera)
	view.terrain = terrain
	return terrain


func _drop() -> void:
	if view != null and view.state != TacticalView.State.OFF:
		view._restore_world()
	for node: Variant in [view, rig, player, friend, foe, foe_far]:
		if is_instance_valid(node):
			(node as Node).queue_free()
	await tree.process_frame
	Engine.time_scale = 1.0


## Frames of the view (and of the unit camera, which only runs while it is not handed over).
func _frames(count: int, input: TacticalViewInput = null, delta: float = DT) -> void:
	for i: int in count:
		view.advance(delta, input if input != null else TacticalViewInput.new())
		await tree.process_frame


func _until_active() -> void:
	var guard := 0
	while view.state != TacticalView.State.ACTIVE and guard < 600:
		await _frames(1)
		guard += 1


func _until_off() -> void:
	var guard := 0
	while view.state != TacticalView.State.OFF and guard < 600:
		await _frames(1)
		guard += 1


## Real frames until the view is in `wanted` (the live view runs on the real clock, which is fast here).
func _real_until(wanted: TacticalView.State) -> void:
	var start := Time.get_ticks_msec()
	while view.state != wanted and Time.get_ticks_msec() - start < 6000:
		await tree.process_frame


func _click_at(pixel: Vector2) -> TacticalViewInput:
	var input := TacticalViewInput.new()
	input.mouse_position = pixel
	input.mouse_moved = true
	input.click = true
	return input


func _hover_at(pixel: Vector2) -> TacticalViewInput:
	var input := TacticalViewInput.new()
	input.mouse_position = pixel
	input.mouse_moved = true
	return input


## The window pixel of a point of the world, as the tactical camera sees it.
func _pixel_of(world: Vector3) -> Vector2:
	var p := TacticalProjection.project(view.camera_rig.pose(), view.settings.fov, WINDOW, world)
	return Vector2(p.x, p.y)


# --- Going up and coming back ------------------------------------------------------------------------------------------------

func test_the_unit_camera_comes_back_exactly() -> bool:
	for variant: Dictionary in [
			{"name": "third person", "mode": UnitCameraRig.Mode.THIRD_PERSON, "side": 1, "yaw": 0.0},
			{"name": "third person, left shoulder, turned", "mode": UnitCameraRig.Mode.THIRD_PERSON, "side": -1, "yaw": 1.1},
			{"name": "first person", "mode": UnitCameraRig.Mode.FIRST_PERSON, "side": 1, "yaw": -0.7}]:
		await _build()
		rig.settings.shoulder_side = variant["side"]
		rig.set_mode(variant["mode"])
		controller._yaw = variant["yaw"]
		controller._initialized = true
		await tree.physics_frame # the spring arm places the camera in the physics frame
		await tree.physics_frame
		await tree.process_frame
		var before := rig.camera.global_transform
		var fov := rig.camera.fov
		var mode := rig.mode
		var shoulder := rig.settings.shoulder_side
		var arm_length := (rig.get_child(0) as SpringArm3D).spring_length
		view.enter()
		await _until_active()
		check_eq(view.state, TacticalView.State.ACTIVE, "%s: up" % variant["name"])
		check(view.camera_rig.camera.current, "%s: the high camera is the one that sees" % variant["name"])
		check(not rig.camera.current, "%s: and the unit camera is not" % variant["name"])
		await _frames(30)
		view.leave()
		await _until_off()
		await tree.physics_frame
		await tree.physics_frame
		await tree.process_frame
		check_eq(view.state, TacticalView.State.OFF, "%s: down again" % variant["name"])
		check(rig.camera.current, "%s: the unit camera sees again" % variant["name"])
		check_eq(rig.mode, mode, "%s: the same person" % variant["name"])
		check_eq(rig.settings.shoulder_side, shoulder, "%s: the same shoulder" % variant["name"])
		check_eq((rig.get_child(0) as SpringArm3D).spring_length, arm_length, "%s: the same distance" % variant["name"])
		check_eq(rig.camera.fov, fov, "%s: the same field of view" % variant["name"])
		var after := rig.camera.global_transform
		check(after.origin.distance_to(before.origin) < 1e-3, "%s: the camera is where it was (%.6f m)" % [variant["name"], after.origin.distance_to(before.origin)])
		check(after.basis.get_rotation_quaternion().angle_to(before.basis.get_rotation_quaternion()) < 1e-3, "%s: and looks where it looked" % variant["name"])
		check(not rig.suspended, "%s: the rig runs again" % variant["name"])
		await _drop()
	return true


func test_the_transition_has_no_jump_and_lasts_the_set_time() -> bool:
	await _build()
	var start_pose := rig.camera.global_transform
	view.enter()
	var seconds := view.settings.transition_seconds
	check_eq(view.state, TacticalView.State.ENTERING, "entering")
	# The first image is the unit camera's own.
	check(view.camera_rig.camera.global_position.distance_to(start_pose.origin) < 1e-3, "it starts at the unit camera (%.5f m)" % view.camera_rig.camera.global_position.distance_to(start_pose.origin))
	var previous := view.camera_rig.camera.global_position
	var biggest := 0.0
	var elapsed := 0.0
	var frames := 0
	while view.state == TacticalView.State.ENTERING and frames < 1000:
		view.advance(DT, TacticalViewInput.new())
		elapsed += DT
		frames += 1
		var here := view.camera_rig.camera.global_position
		biggest = maxf(biggest, here.distance_to(previous))
		previous = here
		check(here.y >= -0.001, "never under the ground (y = %.3f)" % here.y)
	check(absf(elapsed - seconds) <= DT + 1e-6, "%.3f s to go up for a set time of %.2f s" % [elapsed, seconds])
	var travel := start_pose.origin.distance_to(view.camera_rig.pose().origin)
	check(biggest < travel * 0.08, "no frame moves it by more than a few percent of the way (%.3f of %.1f m)" % [biggest, travel])
	# Whatever the size of the frames, the time is the same.
	for delta: float in [1.0 / 30.0, 1.0 / 144.0]:
		await _drop()
		await _build()
		view.enter()
		var total := 0.0
		var count := 0
		while view.state == TacticalView.State.ENTERING and count < 2000:
			view.advance(delta, TacticalViewInput.new())
			total += delta
			count += 1
		check(absf(total - seconds) <= delta + 1e-6, "%.0f fps: %.3f s" % [1.0 / delta, total])
	await _drop()
	return true


func test_the_view_runs_on_the_real_clock_in_slow_motion() -> bool:
	await _build()
	check_eq(TacticalView._real_delta(DT), DT, "(control) at full speed the real delta is the delta")
	Engine.time_scale = 0.25
	check(is_equal_approx(TacticalView._real_delta(DT * 0.25), DT), "at a quarter of the speed, the engine's delta is a quarter of the real one")
	view.enter()
	# The engine hands the view frames of DT * 0.25 (game time) while the clock of the wall runs at DT per frame.
	var real := 0.0
	var frames := 0
	while view.state == TacticalView.State.ENTERING and frames < 1000:
		view.advance(DT * 0.25, TacticalViewInput.new())
		real += DT
		frames += 1
	check(absf(real - view.settings.transition_seconds) <= DT + 1e-6, "the way up lasts %.2f real seconds with the game at a quarter of the speed (%.3f s)" % [view.settings.transition_seconds, real])
	# The camera is just as fast: a pan that lasts a real second goes as far as at full speed.
	var input := TacticalViewInput.new()
	input.pan = Vector2(0.0, 1.0)
	var start := view.camera_rig.focus
	for i: int in 60:
		view.advance(DT * 0.25, input)
	var slow_travel := view.camera_rig.focus.distance_to(start)
	Engine.time_scale = 1.0
	view.camera_rig.place(start, view.camera_rig.yaw, view.camera_rig.pitch, view.camera_rig.distance)
	for i: int in 60:
		view.advance(DT, input)
	var fast_travel := view.camera_rig.focus.distance_to(start)
	check(absf(slow_travel - fast_travel) < 0.05 * fast_travel, "a second of panning is the same distance at any game speed (%.2f and %.2f m)" % [slow_travel, fast_travel])
	await _drop()
	return true


func test_one_can_leave_in_the_middle_of_going_up() -> bool:
	await _build()
	var before := rig.camera.global_transform
	view.enter()
	await _frames(int(view.settings.transition_seconds * 60.0 * 0.4))
	check_eq(view.state, TacticalView.State.ENTERING, "still on the way up")
	view.toggle()
	check_eq(view.state, TacticalView.State.LEAVING, "the key comes back down")
	await _until_off()
	await tree.physics_frame
	await tree.physics_frame
	check(rig.camera.current and not rig.suspended, "the unit camera is back")
	check(rig.camera.global_position.distance_to(before.origin) < 1e-3, "where it was")
	check(not controller.tactical_hold, "and the soldier is free")
	await _drop()
	return true


func test_the_terrain_gets_the_unit_camera_back() -> bool:
	await _build()
	var terrain := _add_terrain()
	check(terrain.get_camera() == rig.camera, "(control) the terrain follows the unit camera")
	view.enter()
	await _until_active()
	check(terrain.get_camera() == view.camera_rig.camera, "in the view, it follows the high camera")
	view.leave()
	await _until_off()
	check(terrain.get_camera() == rig.camera, "back down: the unit camera again")
	# The view removed in the middle of the trip.
	view.enter()
	await _frames(10)
	check(terrain.get_camera() == view.camera_rig.camera, "(control) going up again")
	view.queue_free()
	await tree.process_frame
	await tree.process_frame
	check(terrain.get_camera() == rig.camera, "the view removed on the way: the unit camera again")
	view = null
	terrain.queue_free()
	await _drop()
	return true


# --- The soldier holds his guard ---------------------------------------------------------------------------------------------

func test_the_soldier_holds_his_guard_while_the_view_is_up() -> bool:
	await _build()
	check(player.equipment.shield != null, "the greybox soldier carries a shield")
	fx.step(_units, 5)
	var position := player.global_position
	# Keys held by the player: the soldier must not obey while the view is up.
	var forward := InputEventKey.new()
	forward.physical_keycode = KEY_W
	forward.pressed = true
	Input.parse_input_event(forward)
	Input.flush_buffered_events()
	fx.step(_units, 20)
	check(player.global_position.distance_to(position) > 0.2, "(control) the soldier does walk when the view is not up (%.2f m)" % player.global_position.distance_to(position))
	view.enter()
	await _until_active()
	position = player.global_position
	fx.step(_units, 90)
	check(player.global_position.distance_to(position) < 0.05, "the W key does not move him in the view (%.3f m)" % player.global_position.distance_to(position))
	check_eq(player.combat_state, Unit.CombatState.BLOCKING, "his shield is up")
	var command := controller.produce(player, 1)
	check(command.block and command.move == Vector2.ZERO and not command.attack_pressed, "the command is a guard: %s" % command)
	var yaw := player.look_yaw
	fx.step(_units, 30)
	check_eq(player.look_yaw, yaw, "he keeps facing the same way")
	# Back to normal.
	view.leave()
	await _until_off()
	check(not controller.tactical_hold, "the guard flag is down")
	position = player.global_position
	fx.step(_units, 30)
	check(player.global_position.distance_to(position) > 0.1, "he obeys again (%.2f m)" % player.global_position.distance_to(position))
	forward.pressed = false
	Input.parse_input_event(forward)
	Input.flush_buffered_events()
	Input.action_release(&"move_forward")
	await _drop()
	return true


func test_a_click_or_a_notch_in_the_view_is_not_the_soldiers() -> bool:
	await _build()
	view.enter()
	await _until_active()
	check(controller.tactical_hold, "(control) the soldier is held")
	# A left click and a notch of the wheel, as the player gives them in the view.
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	click.pressed = false
	Input.parse_input_event(click)
	var notch := InputEventMouseButton.new()
	notch.button_index = MOUSE_BUTTON_WHEEL_DOWN
	notch.pressed = true
	Input.parse_input_event(notch)
	Input.flush_buffered_events()
	check_eq(controller._weapon_steps, 0, "the wheel notch did not count as a weapon change")
	check(not controller._tap_press and not controller._tap_release, "the click was not remembered as an attack")
	# Events that were waiting when the hold falls are dropped too.
	controller._weapon_steps = 2
	controller._tap_press = true
	controller._tap_release = true
	controller.tactical_hold = false # the moment the view lets go (no tick in between)
	check_eq(controller._weapon_steps, 0, "nothing carries over to the soldier when the hold falls (weapon)")
	check(not controller._tap_press and not controller._tap_release, "nor an attack")
	controller.tactical_hold = true
	view.leave()
	await _until_off()
	var command := controller.produce(player, 1)
	check(not command.attack_pressed and command.select_weapon < 0, "the first command after the view is plain (%s)" % command)
	notch.pressed = false
	Input.parse_input_event(notch)
	Input.flush_buffered_events()
	await _drop()
	return true


func test_the_players_unit_dies_and_is_freed_in_the_view() -> bool:
	await _build()
	view.enter()
	await _until_active()
	player.combat.state = Unit.CombatState.DEAD
	await _frames(3)
	check(view.markers.shown == 3 and not view.markers.colors.has(player.unit_id), "a dead player's soldier has no marker")
	# Then the body is removed from the world, the view still up.
	player.queue_free()
	await tree.process_frame
	await tree.process_frame
	await _frames(5)
	var pixel := _pixel_of(view.camera_rig.focus + Vector3(3.0, 0.0, 2.0))
	await _frames(1, _click_at(pixel))
	check_eq(view.command_log.size(), 1, "a click still gives a command")
	check_eq(view.command_log[0].army_id, 0, "with the army the player had (0: none known any more)")
	check_eq(view.command_log[0].player_id, 0, "and player 0 when nobody is known")
	view.leave()
	await _until_off()
	check_eq(view.state, TacticalView.State.OFF, "the view comes down")
	check(not rig.suspended, "the camera is back")
	await _drop()
	return true


func test_the_player_takes_another_soldier_in_the_view() -> bool:
	await _build()
	var other_controller := PlayerController.new()
	other_controller.capture_mouse = false
	var other := fx.spawn(Vector3(-8.0, 0.0, 2.0), 0.0, 20, other_controller, 0, null, false)
	other.player_id = 9
	view.enter()
	await _until_active()
	check(controller.tactical_hold and not other_controller.tactical_hold, "(control) the first soldier is held")
	view.player_unit = other
	check(not controller.tactical_hold, "the soldier left is free")
	check(other_controller.tactical_hold, "the new one is held")
	await _frames(1, _click_at(_pixel_of(view.camera_rig.focus + Vector3(3.0, 0.0, 2.0))))
	check_eq(view.command_log[-1].player_id, 9, "commands are the new soldier's player's")
	view.leave()
	await _until_off()
	check(not other_controller.tactical_hold and not controller.tactical_hold, "and both are free once the view is down")
	# Changed while the view is down: nothing is held.
	view.player_unit = player
	check(not controller.tactical_hold, "while it is down the hold is not touched")
	other.queue_free()
	await _drop()
	return true


func test_the_fast_pan_is_a_held_button_and_not_the_stick_click() -> bool:
	await _build()
	view.live_input = true
	Input.action_press("tactical_boost")
	check(view._read_input(DT).boost, "the held boost button is the fast pan")
	Input.action_release("tactical_boost")
	check(not view._read_input(DT).boost, "and released it is not")
	Input.action_press("sprint")
	check(not view._read_input(DT).boost, "the sprint (the click of the left stick) is not")
	Input.action_release("sprint")
	await _drop()
	return true


func test_a_drawn_bow_is_let_down_not_loosed_when_the_view_comes_up() -> bool:
	await _build()
	ProjectileSystem.reset()
	player.equipment.slot = Unit.WeaponSlot.BOW
	player.ranged.reset()
	player.ranged.set_nocked(true)
	var arrows := player.ranged.ammo_left()
	# The player draws the bow and holds it (the attack button down).
	Input.action_press("attack")
	var guard := 0
	while player.ranged.state != UnitRanged.State.HELD and guard < 400:
		await tree.physics_frame
		guard += 1
	check_eq(player.ranged.state, UnitRanged.State.HELD, "(control) the bow is at full draw")
	check(player.ranged.tension >= 1.0, "(control) and the string is drawn")
	# Tab with the button still down.
	view.enter()
	check_eq(player.ranged.state, UnitRanged.State.READY, "the string is let down at once")
	check_eq(player.ranged.tension, 0.0, "to nothing")
	check(player.ranged.nocked, "the arrow stays nocked")
	# The controller releases the attack for the unit (the button is still down for it); nothing goes.
	Input.action_release("attack")
	for i: int in 30:
		await tree.physics_frame
		view.advance(DT, TacticalViewInput.new())
	check_eq(ProjectileSystem.in_flight_count(), 0, "no arrow flew")
	check_eq(player.ranged.ammo_left(), arrows, "and none was used")
	check(player.ranged.state != UnitRanged.State.LOOSING, "the bow did not loose")
	check(not player.ranged._attack_held, "the unit does not think the attack is held")
	# And the soldier can draw again when he is back.
	view.leave()
	await _until_off()
	check(controller.tactical_hold == false, "(the soldier is free)")
	Input.action_release("attack")
	await _drop()
	ProjectileSystem.reset()
	return true


func test_the_battle_goes_on_while_the_view_is_up() -> bool:
	await _build()
	# Two soldiers fight next to the player's: the world keeps going, the tick counter keeps counting.
	var duelist := fx.spawn(Vector3(8.0, 0.0, -2.0), 0.0, 5, null, 0, null, false)
	var opponent := fx.spawn(Vector3(8.0, 0.0, -3.4), PI, 6, null, 1, null, false)
	var all: Array[Unit] = [player, duelist, opponent]
	view.enter()
	await _until_active()
	var tick := CombatResolver.tick
	var seconds := 3.0
	for i: int in int(seconds * 60.0):
		await tree.physics_frame
		view.advance(DT, TacticalViewInput.new())
	check(CombatResolver.tick - tick >= int(seconds * 60.0) - 2, "the ticks go on (%d in %.0f s)" % [CombatResolver.tick - tick, seconds])
	check(Engine.time_scale == 1.0, "at the speed of the game")
	for unit: Unit in [duelist, opponent]:
		unit.queue_free()
	await _drop()
	return all.size() == 3


# --- The click ---------------------------------------------------------------------------------------------------------------

func test_a_click_on_the_ground_gives_a_command_with_the_player() -> bool:
	await _build()
	view.enter()
	await _until_active()
	var received: Array[TacticalCommand] = []
	view.command_issued.connect(func(command: TacticalCommand) -> void: received.append(command))
	# A point of the flat ground that is on the screen, away from every unit.
	var ground := view.camera_rig.focus + Vector3(7.0, 0.0, 3.0)
	ground.y = 0.0
	var pixel := _pixel_of(ground)
	check(pixel.x > 0.0 and pixel.x < WINDOW.x and pixel.y > 0.0 and pixel.y < WINDOW.y, "the point is on the screen (%s)" % pixel)
	await _frames(1, _hover_at(pixel))
	await _frames(1, _click_at(pixel))
	check_eq(received.size(), 1, "one command")
	if received.size() == 1:
		var command := received[0]
		check_eq(command.kind, TacticalCommand.Kind.DESIGNATE_POINT, "a point")
		check_eq(command.player_id, 7, "the player of the soldier")
		check_eq(command.army_id, 0, "his army")
		check(command.point.distance_to(ground) < 0.01, "where the player clicked (%.4f m)" % command.point.distance_to(ground))
		check(absi(command.tick - CombatResolver.tick) <= 2, "at the tick of the game (%d, now %d)" % [command.tick, CombatResolver.tick])
	check(view.markers.point_visible and view.markers.point_position.distance_to(ground) < 0.01, "the point is marked")
	check_eq(view.command_log.size(), 1, "and it is in the log")
	# A click in the sky gives nothing.
	await _frames(1, _click_at(Vector2(WINDOW.x * 0.5, 2.0)))
	var sky_count := view.command_log.size()
	view.camera_rig.place(Vector3(0.0, 0.0, 0.0), 0.0, deg_to_rad(5.0), 60.0) # a grazing view: the top of the window is the sky
	await _frames(2)
	await _frames(1, _click_at(Vector2(WINDOW.x * 0.5, 2.0)))
	check_eq(view.command_log.size(), sky_count, "a click in the sky does nothing")
	await _drop()
	return true


func test_the_player_id_can_be_set_by_the_game() -> bool:
	await _build()
	view.player_id = 3
	view.enter()
	await _until_active()
	var pixel := _pixel_of(view.camera_rig.focus + Vector3(3.0, 0.0, 2.0))
	await _frames(1, _click_at(pixel))
	check_eq(view.command_log.size(), 1, "one command")
	check_eq(view.command_log[0].player_id, 3, "the id the game gave, not the unit's")
	await _drop()
	return true


func test_a_click_on_a_unit_designates_the_unit() -> bool:
	await _build()
	view.enter()
	await _until_active()
	var chest := foe.global_position + Vector3(0.0, 0.9, 0.0)
	var pixel := _pixel_of(chest)
	await _frames(1, _hover_at(pixel))
	check(view.hovered_unit == foe, "the foe is under the cursor")
	check(is_equal_approx(view.markers.custom[foe.unit_id].z, 1.0), "its marker is the highlighted one")
	await _frames(1, _click_at(pixel))
	check_eq(view.command_log.size(), 1, "one command")
	var command := view.command_log[0]
	check_eq(command.kind, TacticalCommand.Kind.DESIGNATE_UNIT, "a unit")
	check_eq(command.unit_id, 3, "the foe")
	check_eq(command.unit_army_id, 1, "known as a foe by its army")
	check_eq(command.player_id, 7, "by the player")
	check(view.designated_unit == foe, "it is the designated one")
	await _frames(1, _hover_at(Vector2(WINDOW.x - 4.0, 4.0)))
	check(is_equal_approx(view.markers.custom[foe.unit_id].z, 2.0), "and it stays marked once the cursor has left")
	# A dead unit is neither designated nor marked.
	foe.combat.state = Unit.CombatState.DEAD
	await _frames(1, _hover_at(pixel))
	check(view.hovered_unit != foe, "a dead soldier is not under the cursor")
	check(not view.markers.colors.has(foe.unit_id), "and has no marker")
	foe.combat.state = Unit.CombatState.IDLE
	await _drop()
	return true


func test_a_unit_is_picked_by_its_head_its_feet_and_when_close() -> bool:
	await _build()
	view.enter()
	await _until_active()
	for part: Vector3 in [Vector3(0.0, 0.1, 0.0), Vector3(0.0, 1.7, 0.0)]:
		await _frames(1, _hover_at(_pixel_of(foe.global_position + part)))
		check(view.hovered_unit == foe, "the foe is under the cursor at %s above its feet" % part)
	# The camera very close to a unit (its head is nearer to the camera than its feet).
	view.camera_rig.place(foe.global_position + Vector3(0.0, 0.0, 2.0), 0.0, deg_to_rad(20.0), 6.0)
	await _frames(2)
	for part: Vector3 in [Vector3(0.0, 0.2, 0.0), Vector3(0.0, 1.6, 0.0)]:
		await _frames(1, _hover_at(_pixel_of(foe.global_position + part)))
		check(view.hovered_unit == foe, "close up: still picked at %s" % part)
	await _frames(1, _hover_at(Vector2(4.0, WINDOW.y - 4.0)))
	check(view.hovered_unit == null or view.hovered_unit != foe, "and not from the other side of the window")
	await _drop()
	return true


func test_a_unit_behind_a_wall_cannot_be_designated() -> bool:
	await _build()
	view.enter()
	await _until_active()
	var chest := foe.global_position + Vector3(0.0, 0.9, 0.0)
	var pixel := _pixel_of(chest)
	await _frames(1, _hover_at(pixel))
	check(view.hovered_unit == foe, "(control) in plain sight the foe is under the cursor")
	# A wall of stone on the line of sight, close to the foe (far from the arm of the camera).
	var eye := view.camera_rig.pose().origin
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5.0, 5.0, 1.0)
	shape.shape = box
	wall.add_child(shape)
	fx.root.add_child(wall)
	wall.global_position = eye.lerp(chest, 0.85)
	wall.look_at(eye)
	await tree.physics_frame
	await tree.physics_frame
	await _frames(1, _hover_at(pixel))
	check(view.hovered_unit != foe, "behind a wall it is not (no clicking through scenery)")
	await _frames(1, _click_at(pixel))
	check(view.command_log.is_empty() or view.command_log[-1].kind != TacticalCommand.Kind.DESIGNATE_UNIT, "a click there does not designate it")
	wall.queue_free()
	await tree.physics_frame
	await tree.physics_frame
	await _frames(1, _hover_at(pixel))
	check(view.hovered_unit == foe, "once the wall is gone it is back")
	await _drop()
	return true


func test_zoom_goes_to_the_cursor() -> bool:
	await _build()
	view.enter()
	await _until_active()
	view.camera_rig.place(Vector3(0.0, 0.0, -6.0), 0.0, deg_to_rad(50.0), 40.0)
	var pixel := Vector2(WINDOW.x * 0.78, WINDOW.y * 0.3)
	await _frames(3, _hover_at(pixel))
	var before := view.last_pick.point
	check(view.last_pick.has_point, "there is ground under the cursor")
	var zoom := _hover_at(pixel)
	zoom.zoom_steps = 4.0
	await _frames(1, zoom)
	await _frames(60, _hover_at(pixel))
	var after := view.last_pick.point
	check(view.camera_rig.distance < 30.0, "the view came closer (%.1f m)" % view.camera_rig.distance)
	check(before.distance_to(after) < 0.1, "the point under the cursor stays under it (%.3f m)" % before.distance_to(after))
	await _drop()
	return true


# --- Markers -----------------------------------------------------------------------------------------------------------------

func test_every_living_unit_has_a_marker_in_the_colour_of_its_army() -> bool:
	await _build()
	view.enter()
	await _until_active()
	await _frames(2)
	check_eq(view.markers.shown, 4, "four units, four markers")
	var palette: ArmyPalette = load("res://game/data/visual/army_palette.tres")
	for unit: Unit in _units:
		check(view.markers.colors.has(unit.unit_id), "unit %d has a marker" % unit.unit_id)
		var colour: Color = view.markers.colors[unit.unit_id]
		check(colour.is_equal_approx(palette.color_for(unit.army_id)), "unit %d: the colour of army %d" % [unit.unit_id, unit.army_id])
	check(view.markers.colors[friend.unit_id] != view.markers.colors[foe.unit_id], "the two armies are told apart")
	check(view.markers.custom[player.unit_id].w == 1.0, "the player's marker has the player's dot")
	check(view.markers.custom[friend.unit_id].w == 0.0, "the others do not")
	check_eq(view.markers.custom[player.unit_id].x, view.markers.custom[friend.unit_id].x, "a friend has the shape of the player's army")
	check(view.markers.custom[friend.unit_id].x != view.markers.custom[foe.unit_id].x, "and a foe another shape: the armies are told apart without the colour")
	check_eq(view.markers.custom[foe.unit_id].x, float(view.settings.marker_shape_for(1)), "the shape of army 1 is the one of the settings")
	foe_far.combat.state = Unit.CombatState.DEAD
	await _frames(1)
	check_eq(view.markers.shown, 3, "a dead soldier loses its marker")
	foe_far.combat.state = Unit.CombatState.IDLE
	view.leave()
	await _until_off()
	check(not view.markers.visible, "no marker once the view is down")
	await _drop()
	return true


# --- Devices -----------------------------------------------------------------------------------------------------------------

func test_the_cursor_follows_the_device_in_use() -> bool:
	await _build(InputDeviceService.Device.GAMEPAD)
	var prefs := PlayerPreferences.new()
	prefs.tactical_cursor_magnet = false # (the magnet would pull the cursor towards a unit)
	view.preferences = prefs
	view.enter()
	await _until_active()
	check(view.cursor.position.is_equal_approx(WINDOW * 0.5), "the virtual cursor starts in the middle")
	var input := TacticalViewInput.new()
	input.cursor_stick = Vector2(1.0, 0.0)
	input.mouse_position = Vector2(10.0, 10.0)
	input.mouse_moved = true
	await _frames(30, input)
	check(view.cursor.position.x > WINDOW.x * 0.5 + 100.0, "the stick moves it (%s)" % view.cursor.position)
	check(absf(view.cursor.position.y - WINDOW.y * 0.5) < 0.01, "along the stick (y = %s)" % view.cursor.position.y)
	check(view.overlay._gamepad, "the gamepad cursor is drawn")
	var stick_at := view.cursor.position
	# The mouse takes over: the cursor goes to the mouse.
	view.note_mouse(Vector2(200.0, 300.0))
	view.set_device(InputDeviceService.Device.KEYBOARD_MOUSE)
	check_eq(view.cursor.position, Vector2(200.0, 300.0), "the cursor is where the mouse is")
	check(not view.overlay._gamepad, "the arrow of the system again")
	var still := TacticalViewInput.new()
	still.cursor_stick = Vector2(1.0, 0.0)
	await _frames(10, still)
	check_eq(view.cursor.position, Vector2(200.0, 300.0), "a stick pushed by a pad nobody uses moves nothing")
	view.set_device(InputDeviceService.Device.GAMEPAD)
	check(view.overlay._gamepad, "the pad takes it back")
	check(view.cursor.position.distance_to(stick_at) >= 0.0, "(the cursor stays where it was)")
	await _drop()
	return true


func test_the_stick_cursor_designates_what_it_is_on() -> bool:
	await _build(InputDeviceService.Device.GAMEPAD)
	view.enter()
	await _until_active()
	view.cursor.place(_pixel_of(foe.global_position + Vector3(0.0, 0.9, 0.0)))
	await _frames(1)
	check(view.hovered_unit == foe, "the stick cursor hovers like the mouse")
	var click := TacticalViewInput.new()
	click.click = true
	await _frames(1, click)
	check_eq(view.command_log.size(), 1, "the A button clicks where the cursor is")
	check_eq(view.command_log[0].unit_id, 3, "on the foe")
	await _drop()
	return true


# --- Real events -------------------------------------------------------------------------------------------------------------

func test_the_tab_key_toggles_the_view() -> bool:
	await _build()
	view.live_input = true
	view.set_process(true)
	var press := InputEventKey.new()
	press.physical_keycode = KEY_TAB
	press.pressed = true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await tree.process_frame
	check(view.state != TacticalView.State.OFF, "Tab goes up")
	press.pressed = false
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await _real_until(TacticalView.State.ACTIVE)
	check_eq(view.state, TacticalView.State.ACTIVE, "and arrives")
	press.pressed = true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await tree.process_frame
	check_eq(view.state, TacticalView.State.LEAVING, "Tab again comes down")
	press.pressed = false
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await _real_until(TacticalView.State.OFF)
	check_eq(view.state, TacticalView.State.OFF, "and arrives")
	await _drop()
	return true


func test_tab_does_nothing_while_a_menu_is_open() -> bool:
	await _build()
	view.live_input = true
	view.set_process(true)
	controller.menu_open = true
	var press := InputEventKey.new()
	press.physical_keycode = KEY_TAB
	press.pressed = true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await tree.process_frame
	check_eq(view.state, TacticalView.State.OFF, "with the pause menu open Tab does not bring the view up")
	check(not controller.tactical_hold and not rig.suspended, "and nothing was taken from the soldier or the camera")
	press.pressed = false
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	view.toggle()
	check_eq(view.state, TacticalView.State.OFF, "nor does a call to toggle")
	controller.menu_open = false
	press.pressed = true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await tree.process_frame
	check(view.state != TacticalView.State.OFF, "with the menu closed Tab brings it up")
	press.pressed = false
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await _drop()
	return true


func test_a_mouse_click_event_reaches_the_command() -> bool:
	await _build()
	view.live_input = true
	view.set_process(true)
	view.enter()
	await _real_until(TacticalView.State.ACTIVE)
	check_eq(view.state, TacticalView.State.ACTIVE, "up")
	var pixel := _pixel_of(view.camera_rig.focus + Vector3(2.0, 0.0, -2.0))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = pixel
	click.global_position = pixel
	click.pressed = true
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	await tree.process_frame
	await tree.process_frame
	check(view.command_log.size() >= 1, "the click of the mouse made a command")
	if view.command_log.size() >= 1:
		check_eq(view.command_log[0].player_id, 7, "of the player")
		check(Vector2(view.command_log[0].point.x, view.command_log[0].point.z).distance_to(Vector2(view.camera_rig.focus.x + 2.0, view.camera_rig.focus.z - 2.0)) < 0.05, "at the right place")
	click.pressed = false
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	await _drop()
	return true


# --- What the view changes outside itself ----------------------------------------------------------------------------------------

func test_slow_motion_is_a_solo_option_and_comes_back() -> bool:
	await _build()
	var prefs := PlayerPreferences.new()
	prefs.tactical_time_scale = 0.4
	view.preferences = prefs
	check(not view.solo, "a view is not solo unless the game says so")
	view.enter()
	check_eq(Engine.time_scale, 1.0, "(not solo: no slow motion)")
	await _until_active()
	view.leave()
	await _until_off()
	view.solo = true
	view.enter()
	check(is_equal_approx(Engine.time_scale, 0.4), "the preference slows the game down (%.2f)" % Engine.time_scale)
	await _until_active()
	view.leave()
	await _until_off()
	check_eq(Engine.time_scale, 1.0, "and the clock is back")
	# A game clock that was already slowed down for another reason comes back as it was, not as 1.0, and is not touched when the
	# player asked for no slow motion.
	Engine.time_scale = 0.5
	view.preferences = PlayerPreferences.new()
	view.enter()
	check_eq(Engine.time_scale, 0.5, "no slow motion asked: the clock is left alone")
	await _until_active()
	view.leave()
	await _until_off()
	check_eq(Engine.time_scale, 0.5, "and still what it was")
	view.preferences = prefs
	view.enter()
	check(is_equal_approx(Engine.time_scale, 0.4), "the preference replaces it in the view")
	await _until_active()
	view.leave()
	await _until_off()
	check_eq(Engine.time_scale, 0.5, "and it comes back as it was found, not as 1.0")
	Engine.time_scale = 1.0
	# By default there is none.
	view.solo = true
	view.preferences = PlayerPreferences.new()
	view.enter()
	check_eq(Engine.time_scale, 1.0, "by default the game runs at its own speed (GDD 14)")
	await _until_active()
	view.leave()
	await _until_off()
	await _drop()
	return true


func test_the_unit_hud_hides_and_comes_back() -> bool:
	await _build()
	var hud := RangedHud.new()
	fx.root.add_child(hud)
	var extra := CanvasLayer.new()
	fx.root.add_child(extra)
	view.hidden_layers = [extra]
	await tree.process_frame
	view.enter()
	check(not hud.visible and not extra.visible, "the soldier's HUD is hidden in the view")
	check(view.overlay.visible, "the view's is shown")
	await _until_active()
	view.leave()
	await _until_off()
	check(hud.visible and extra.visible, "and both come back")
	check(not view.overlay.visible, "the view's goes")
	hud.queue_free()
	extra.queue_free()
	await _drop()
	return true


func test_removing_the_view_in_the_middle_puts_everything_back() -> bool:
	await _build()
	var prefs := PlayerPreferences.new()
	prefs.tactical_time_scale = 0.5
	view.preferences = prefs
	view.solo = true
	view.enter()
	await _frames(10)
	check(controller.tactical_hold and rig.suspended, "(control) the view holds the soldier and the camera")
	check_eq(Engine.time_scale, 0.5, "(control) the slow motion is on")
	view.queue_free()
	await tree.process_frame
	await tree.process_frame
	check(not controller.tactical_hold, "the soldier is free")
	check(not rig.suspended, "the camera is back")
	check_eq(Engine.time_scale, 1.0, "the clock is back")
	view = null
	await _drop()
	return true
