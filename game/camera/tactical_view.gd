class_name TacticalView
extends Node
## The tactical view (docs/TECH.md 5.7): a high camera over the battle, in which a click designates a point of the map or a unit.
## It puts a scene together from parts that each do one thing and can be tested on their own:
##   TacticalCamera    the camera (orbit, zoom, pan, never under the ground or in the scenery)
##   TacticalCursor    the mouse's or the virtual cursor's position, the edge scrolling, the magnet
##   MapPicker         the ground and the unit under the cursor
##   TacticalCommand   what a click says, with the player's id: the form the `orders` work will consume
##   TacticalMarkers   markers on units, the unit under the cursor, the designated point
##   TacticalOverlay   the cursor of the gamepad, the keys, the last command
## The battle goes on in real time (GDD 14). The unit of the player stands still with its guard up (`PlayerController.tactical_hold`)
## until the soldier AI can play it. The view reads the simulation and never writes to it: it only sets that flag, and the
## optional slow motion (a preference, solo only) through `Engine.time_scale`, which keeps the number and the order of the ticks.

enum State { OFF, ENTERING, ACTIVE, LEAVING }

signal state_changed(state: State)
signal command_issued(command: TacticalCommand)
signal hovered_changed(unit: Unit)

@export var settings: TacticalViewSettings
## Null follows PlayerPreferences.current().
@export var preferences: PlayerPreferences
## The unit camera that hands over and takes back (its view comes back exactly as it was).
@export var rig: UnitCameraRig
## The unit of the player. Changed while the view is up (the player takes another soldier), the hold passes from the old
## controller to the new one.
@export var player_unit: Unit:
	set(value):
		if value == player_unit:
			return
		var old := _player_controller()
		player_unit = value
		if state != State.OFF:
			if old != null:
				old.tactical_hold = false
			var controller := _player_controller()
			if controller != null:
				controller.tactical_hold = true
## Null: the first Terrain3D found in the scene.
@export var terrain: Terrain3D
## The player that gives the commands. -1: the player of `player_unit`.
@export var player_id: int = -1
## Read the keyboard, the mouse and the gamepad. Off: a test or a replay calls `advance` with its own `TacticalViewInput`.
@export var live_input: bool = true
## Write each command to the console.
@export var log_commands: bool = true
## Canvas layers hidden while the view is up (the HUD of the unit); a RangedHud next to the view is hidden as well.
@export var hidden_layers: Array[CanvasLayer] = []
## The ground of a scene with no terrain (a flat floor): the plane y = this. NAN: y = 0 without a terrain, none with one.
@export var flat_ground_y: float = NAN
## A game with a single human player: the slow motion preference applies. Off by default (a game with several players never slows
## down); the game that knows it is a solo game sets it, as does the demo scene.
@export var solo: bool = false

var state: State = State.OFF
var camera_rig: TacticalCamera
var cursor := TacticalCursor.new()
var markers: TacticalMarkers
var overlay: TacticalOverlay
var hovered_unit: Unit
## The unit and the point of the last designation.
var designated_unit: Unit
var last_pick: MapPicker.Pick = MapPicker.Pick.new()
## Every command given, oldest first (the last 256).
var command_log: Array[TacticalCommand] = []
## Tests: the size of the window when the viewport has none.
var viewport_size_override: Vector2 = Vector2.ZERO
## How far the transition is, 0 to 1 (the eased value is `eased_progress`).
var progress: float = 0.0
var device: int = InputDeviceService.Device.KEYBOARD_MOUSE

var _service: InputDeviceService
var _from_camera: Camera3D
var _from_pose: Transform3D = Transform3D.IDENTITY
var _from_fov: float = 72.0
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _saved_time_scale: float = 1.0
var _wrote_time_scale: bool = false
var _saved_terrain_camera: Camera3D
var _hidden_saved: Dictionary = {}
var _wheel_steps: float = 0.0
var _click_pending: bool = false
var _mouse_position: Vector2 = Vector2.ZERO
var _mouse_moved: bool = false
var _mouse_relative: Vector2 = Vector2.ZERO
var _in_tree_ready: bool = false
var _screen_units: TacticalProjection.UnitScreen


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if settings == null:
		settings = TacticalViewSettings.default()
	if preferences == null:
		preferences = PlayerPreferences.current()
	if terrain == null:
		var found := get_tree().root.find_children("*", "Terrain3D", true, false)
		if not found.is_empty():
			terrain = found[0] as Terrain3D
	camera_rig = TacticalCamera.new()
	camera_rig.name = "TacticalCamera"
	camera_rig.settings = settings
	camera_rig.terrain = terrain
	add_child(camera_rig)
	markers = TacticalMarkers.new()
	markers.name = "Markers"
	add_child(markers)
	markers.setup(settings, terrain)
	markers.set_shown(false)
	overlay = TacticalOverlay.new()
	overlay.name = "Overlay"
	overlay.view = self
	add_child(overlay)
	overlay.visible = false
	_service = get_tree().root.get_node_or_null("InputDevices") as InputDeviceService
	if _service != null:
		device = _service.last_device
		_service.device_changed.connect(set_device)
	_in_tree_ready = true
	set_process(true)


func _exit_tree() -> void:
	if state != State.OFF:
		_restore_world()


# --- State ---------------------------------------------------------------------------------------------------------------

func is_active() -> bool:
	return state == State.ACTIVE


func toggle() -> void:
	match state:
		State.OFF:
			enter()
		State.ACTIVE, State.ENTERING:
			leave()


## Goes up: the unit camera hands over, the unit holds its guard, the camera glides to the high view.
func enter() -> void:
	if state != State.OFF or not _in_tree_ready:
		return
	var menu_owner := _player_controller()
	if menu_owner != null and menu_owner.menu_open:
		return # a menu is open (the pause menu): the key belongs to it, the view does not come up behind it
	_from_camera = rig.camera if rig != null and rig.camera != null else get_viewport().get_camera_3d()
	if _from_camera != null:
		_from_pose = _from_camera.global_transform
		_from_fov = _from_camera.fov
	var focus := _player_ground()
	var yaw := 0.0
	var controller := _player_controller()
	if player_unit != null and is_instance_valid(player_unit):
		yaw = player_unit.look_yaw
		if controller != null:
			var live := controller.live_look()
			if is_finite(live.x):
				yaw = live.x
	camera_rig.place(focus, yaw, deg_to_rad(settings.start_pitch_degrees), settings.start_distance)
	if rig != null:
		rig.suspend()
	if controller != null:
		controller.tactical_hold = true
		# A drawn bow is let down, not loosed: the player's button is still down when the view takes the hands, and the release the
		# controller then sends must not be a shot.
		player_unit.ranged.let_down()
	_save_world()
	camera_rig.camera.make_current()
	if terrain != null:
		terrain.set_camera(camera_rig.camera)
	progress = 0.0
	cursor.set_viewport_size(_window_size())
	if device == InputDeviceService.Device.GAMEPAD:
		cursor.centre()
	else:
		_mouse_position = get_viewport().get_mouse_position()
		cursor.place(_mouse_position)
	hovered_unit = null
	markers.set_shown(true)
	overlay.visible = true
	overlay.set_device(device == InputDeviceService.Device.GAMEPAD)
	_set_state(State.ENTERING)
	_apply_pose_blend()


## Comes back down: the camera glides to the unit camera's own view (which keeps following the unit meanwhile), then hands over.
func leave() -> void:
	if state != State.ACTIVE and state != State.ENTERING:
		return
	_from_pose = camera_rig.camera.global_transform
	_from_fov = camera_rig.camera.fov
	if rig != null:
		rig.set_process(true) # follows the unit again so that the arrival is its real view; the body stays shown until the end
	progress = 0.0
	hovered_unit = null
	_set_hover(null)
	_set_state(State.LEAVING)
	_apply_pose_blend()


func eased_progress() -> float:
	return progress * progress * progress * (progress * (progress * 6.0 - 15.0) + 10.0)


func _set_state(new_state: State) -> void:
	state = new_state
	state_changed.emit(new_state)


# --- Frame ----------------------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if state == State.OFF:
		return
	if live_input:
		advance(delta, _read_input(_real_delta(delta)))
	else:
		advance(delta, TacticalViewInput.new())


## The view is made of presentation: it runs on the real clock, whatever the slow motion does to the game's. The `delta` of the
## engine's frame is in game time (the slow motion has scaled it), so the real time of the frame is that divided by the scale.
static func _real_delta(delta: float) -> float:
	return delta / maxf(Engine.time_scale, 0.05)


## One frame of the view with the input of the player. `delta` is the engine's (game time); the view runs on the real clock.
## Public so that a test or a replay drives it with no device.
func advance(delta: float, input: TacticalViewInput) -> void:
	if state == State.OFF:
		return
	delta = _real_delta(delta)
	if state == State.ENTERING or state == State.LEAVING:
		_advance_transition(delta)
		return
	_advance_active(delta, input)


func _advance_transition(delta: float) -> void:
	camera_rig.step(TacticalCameraInput.new(), delta)
	progress = minf(progress + delta / maxf(settings.transition_seconds, 0.01), 1.0)
	_apply_pose_blend()
	_update_markers()
	if progress < 1.0:
		return
	if state == State.ENTERING:
		camera_rig.show_pose(camera_rig.pose(), settings.fov)
		_set_state(State.ACTIVE)
	else:
		_finish_leaving()


func _advance_active(delta: float, input: TacticalViewInput) -> void:
	var prefs := _prefs()
	var size := _window_size()
	cursor.set_viewport_size(size)
	var units := _units()
	if device == InputDeviceService.Device.GAMEPAD:
		var targets := PackedVector2Array()
		if prefs.tactical_cursor_magnet:
			# The feet projected at the end of the last frame (the camera is where it was left; the units are one tick old, which
			# is under a pixel): no second projection of every unit. Worked out again if the camera or the window changed.
			if _screen_units == null or _screen_units.frame.size != size or _screen_units.frame.pose != camera_rig.pose():
				_screen_units = TacticalProjection.UnitScreen.new(TacticalProjection.Frame.new(camera_rig.pose(), settings.fov, size), units)
			targets = _magnet_points(_screen_units)
		cursor.push(input.cursor_stick, delta, settings, prefs.tactical_cursor_speed, prefs.tactical_cursor_magnet, targets)
	elif input.mouse_moved or input.click:
		cursor.place(input.mouse_position)
	# The edge of the window pans the view, unless the player is turning it.
	var camera_input := input
	camera_input.pan_scale = prefs.tactical_pan_speed
	camera_input.zoom_scale = prefs.tactical_zoom_speed
	if prefs.tactical_edge_scroll and not _window_unfocused() and camera_input.orbit == Vector2.ZERO:
		camera_input.edge_pan = cursor.edge_pan(settings.edge_margin_px) * settings.edge_speed_scale
	camera_input.anchor_valid = last_pick.has_point
	camera_input.anchor = last_pick.point
	camera_rig.step(camera_input, delta)
	# The camera has moved: the units' feet are projected from where it is now, once, for the pick (and the next frame's magnet).
	_screen_units = TacticalProjection.UnitScreen.new(TacticalProjection.Frame.new(camera_rig.pose(), settings.fov, size), units)
	last_pick = _pick(units, size, _screen_units)
	_set_hover(last_pick.unit)
	if input.click:
		designate(last_pick)
	_update_markers(units)
	markers.animate(delta, camera_rig.distance)


## What the ground and the units under the cursor are, now.
func _pick(units: Array[Unit], size: Vector2, screen_units: TacticalProjection.UnitScreen = null) -> MapPicker.Pick:
	var space := camera_rig.get_world_3d().direct_space_state if camera_rig.is_inside_tree() else null
	var flat := flat_ground_y if not is_nan(flat_ground_y) else (0.0 if terrain == null else NAN)
	return MapPicker.pick(camera_rig.pose(), settings.fov, size, cursor.position, terrain, units, space, settings, flat, screen_units)


func _set_hover(unit: Unit) -> void:
	if unit == hovered_unit:
		return
	hovered_unit = unit
	hovered_changed.emit(unit)


## The click: a unit if one is under the cursor, else the point of the ground. Nothing when the ray meets neither (the sky).
## Returns the command, or null.
func designate(pick: MapPicker.Pick) -> TacticalCommand:
	var command: TacticalCommand
	var by_player := _player_id()
	var by_army := player_unit.army_id if player_unit != null and is_instance_valid(player_unit) else 0
	if pick.unit != null:
		command = TacticalCommand.designate_unit(by_player, by_army, CombatResolver.tick, pick.unit)
		designated_unit = pick.unit
		markers.clear_point()
	elif pick.has_point:
		command = TacticalCommand.designate_point(by_player, by_army, CombatResolver.tick, pick.point)
		designated_unit = null
		markers.show_point(pick.point)
	else:
		return null
	command_log.append(command)
	if command_log.size() > 256:
		command_log.pop_front()
	if log_commands:
		print("TACTICAL ", command.describe())
	overlay.show_command(command.describe())
	command_issued.emit(command)
	return command


func _update_markers(units: Array[Unit] = []) -> void:
	if units.is_empty():
		units = _units()
	if designated_unit != null and (not is_instance_valid(designated_unit) or designated_unit.is_dead):
		designated_unit = null
	markers.update_units(units, player_unit if is_instance_valid(player_unit) else null, hovered_unit if is_instance_valid(hovered_unit) else null, designated_unit)


func _units() -> Array[Unit]:
	return UnitContacts.units()


## Window positions of the chest of every living unit near the cursor (what the magnet pulls towards). The feet, projected once for
## the frame, tell which units are near enough to matter; only those have their chest projected.
func _magnet_points(screen_units: TacticalProjection.UnitScreen) -> PackedVector2Array:
	var points := PackedVector2Array()
	var frame := screen_units.frame
	var size := frame.size
	var reach_px := settings.magnet_radius_px + 2.0
	for i: int in screen_units.units.size():
		var feet := screen_units.feet[i]
		if is_nan(feet.x):
			continue
		# The chest is `unit_height / 2` above the feet: at most that many pixels away on the screen.
		var near_depth := feet.z - settings.unit_height
		var margin := settings.unit_height * 0.5 * frame.focal / near_depth if near_depth > 0.1 else INF
		var dx := feet.x - cursor.position.x
		var dy := feet.y - cursor.position.y
		if margin != INF and dx * dx + dy * dy > (reach_px + margin) * (reach_px + margin):
			continue
		var p := frame.project(screen_units.units[i].global_position + Vector3.UP * settings.unit_height * 0.5)
		if not is_nan(p.x) and p.x >= 0.0 and p.y >= 0.0 and p.x <= size.x and p.y <= size.y:
			points.append(Vector2(p.x, p.y))
	return points


# --- Transition -----------------------------------------------------------------------------------------------------------

## The camera node somewhere between the unit camera's view and the high view (the way down is the other way round).
func _apply_pose_blend() -> void:
	var t := eased_progress()
	var from_pose := _from_pose
	var from_fov := _from_fov
	var to_pose := camera_rig.pose()
	var to_fov := settings.fov
	if state == State.LEAVING:
		# The target is the unit camera as it is this very frame; the start is where the high camera was.
		var back := _return_camera()
		to_pose = back.global_transform if back != null else _from_pose
		to_fov = back.fov if back != null else settings.fov
	var rotation := from_pose.basis.get_rotation_quaternion().slerp(to_pose.basis.get_rotation_quaternion(), t)
	var position := from_pose.origin.lerp(to_pose.origin, t)
	# Never through a hill on the way: the clearance the camera has when it is up, faded in from the unit camera's own height
	# (which is lower) and out again on the way back, so that neither end of the transition jumps.
	var near_end := t if state == State.ENTERING else 1.0 - t
	position.y = lerpf(position.y, camera_rig.clear_ground(position).y, smoothstep(0.0, 0.25, near_end))
	camera_rig.show_pose(Transform3D(Basis(rotation), position), lerpf(from_fov, to_fov, t))


func _return_camera() -> Camera3D:
	if rig != null and rig.camera != null:
		return rig.camera
	return _from_camera


func _finish_leaving() -> void:
	var back := _return_camera()
	_restore_world()
	if back != null:
		back.make_current()
	_set_state(State.OFF)


## Everything the view changed outside itself goes back: the guard, the unit camera, the mouse, the clock, the HUD.
func _restore_world() -> void:
	var controller := _player_controller()
	if controller != null:
		controller.tactical_hold = false
	if rig != null and is_instance_valid(rig):
		rig.resume()
	if terrain != null and is_instance_valid(terrain):
		terrain.set_camera(_saved_terrain_camera)
	if _wrote_time_scale:
		Engine.time_scale = _saved_time_scale
		_wrote_time_scale = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = _saved_mouse_mode
	for layer: Variant in _hidden_saved:
		if is_instance_valid(layer):
			(layer as CanvasLayer).visible = _hidden_saved[layer]
	_hidden_saved.clear()
	if markers != null:
		markers.set_shown(false)
		markers.clear_point()
	if overlay != null:
		overlay.visible = false
	hovered_unit = null
	designated_unit = null


func _save_world() -> void:
	_saved_mouse_mode = Input.mouse_mode
	_saved_time_scale = Engine.time_scale
	_saved_terrain_camera = terrain.get_camera() if terrain != null else null
	_apply_mouse_mode()
	# Written only when the player asked for a slow motion, and put back as it was found (not as 1.0) on the way out.
	_wrote_time_scale = false
	var wanted := _prefs().tactical_time_scale
	if (solo or not settings.slow_motion_solo_only) and wanted < 1.0:
		Engine.time_scale = wanted
		_wrote_time_scale = true
	_hidden_saved.clear()
	var layers: Array[CanvasLayer] = hidden_layers.duplicate()
	if get_parent() != null:
		for node: Node in get_parent().find_children("*", "RangedHud", true, false):
			layers.append(node as CanvasLayer)
	for layer: CanvasLayer in layers:
		if layer != null and is_instance_valid(layer):
			_hidden_saved[layer] = layer.visible
			layer.visible = false


func _apply_mouse_mode() -> void:
	if DisplayServer.get_name() == "headless":
		return
	# The window keeps the mouse (so that the edge scrolling works); with the gamepad the system arrow is hidden, the view draws its own.
	Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN if device == InputDeviceService.Device.GAMEPAD else Input.MOUSE_MODE_CONFINED


# --- Devices ---------------------------------------------------------------------------------------------------------------

## The last device used changed (InputDevices.device_changed): the cursor is the mouse's or the stick's, the keys shown follow.
func set_device(new_device: int) -> void:
	if new_device == device:
		return
	device = new_device
	if state != State.OFF:
		_apply_mouse_mode()
		if device == InputDeviceService.Device.KEYBOARD_MOUSE:
			cursor.place(_mouse_position) # the cursor goes back to where the mouse is
		overlay.set_device(device == InputDeviceService.Device.GAMEPAD)


## Where the mouse is, in window pixels. The cursor follows it while the keyboard and mouse are the device in use.
func note_mouse(position: Vector2) -> void:
	_mouse_position = position
	_mouse_moved = true


func mouse_position() -> Vector2:
	return _mouse_position


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"tactical_view") and not event.is_echo():
		toggle()
		get_viewport().set_input_as_handled()
		return
	if state == State.OFF or not live_input:
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		note_mouse(motion.position)
		_mouse_relative += motion.relative
		return
	if not event.is_pressed() or event.is_echo():
		return
	if event.is_action(&"tactical_wheel_in") and event is InputEventMouseButton:
		_wheel_steps += 1.0
	elif event.is_action(&"tactical_wheel_out") and event is InputEventMouseButton:
		_wheel_steps -= 1.0
	elif event.is_action(&"tactical_click"):
		_click_pending = true
		var click := event as InputEventMouseButton
		if click != null:
			note_mouse(click.position)


## The devices of this frame, as one `TacticalViewInput`.
func _read_input(delta: float) -> TacticalViewInput:
	var input := TacticalViewInput.new()
	var service := _service
	if service != null and not service.window_focused:
		_wheel_steps = 0.0
		_click_pending = false
		_mouse_relative = Vector2.ZERO
		return input
	var settings_input := InputSettings.default()
	var prefs := _prefs()
	# Left stick and keys: pan. The same dead zone and curve as the unit's movement.
	input.pan = settings_input.get_move_stick().shape(Input.get_vector("move_left", "move_right", "move_back", "move_forward", 0.0))
	input.boost = Input.is_action_pressed("tactical_boost")
	input.rotate = Input.get_axis("tactical_rotate_right", "tactical_rotate_left")
	input.tilt = Input.get_axis("tactical_tilt_up", "tactical_tilt_down")
	input.zoom_axis = _trigger("tactical_zoom_in") - _trigger("tactical_zoom_out")
	input.zoom_steps = _wheel_steps
	_wheel_steps = 0.0
	# Right stick: the cursor, or the orbit while the orbit button is held. Middle mouse drag: the orbit.
	var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down", 0.0)
	var orbiting := Input.is_action_pressed("tactical_orbit")
	if orbiting:
		var shaped := settings_input.get_look_stick().shape(stick)
		var pitch_sign := -1.0 if prefs.stick_invert_y else 1.0
		input.orbit += Vector2(-shaped.x * deg_to_rad(prefs.stick_speed_yaw_degrees) * delta,
				pitch_sign * shaped.y * deg_to_rad(prefs.stick_speed_pitch_degrees) * delta)
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			# The scene follows the hand: dragging right turns the view to the left, dragging down looks up.
			var vertical := 1.0 if prefs.mouse_invert_y else -1.0
			input.orbit += Vector2(_mouse_relative.x * prefs.mouse_sensitivity_x, vertical * _mouse_relative.y * prefs.mouse_sensitivity_y)
	else:
		input.cursor_stick = stick
	_mouse_relative = Vector2.ZERO
	input.mouse_position = _mouse_position
	input.mouse_moved = _mouse_moved
	_mouse_moved = false
	input.click = _click_pending
	_click_pending = false
	return input


## An analog trigger or key as a 0..1 strength, with a small dead zone.
func _trigger(action: StringName) -> float:
	var raw := Input.get_action_raw_strength(action)
	return clampf((raw - 0.08) / 0.92, 0.0, 1.0)


# --- Helpers ----------------------------------------------------------------------------------------------------------------

func _prefs() -> PlayerPreferences:
	if preferences == null:
		preferences = PlayerPreferences.current()
	return preferences


func _window_size() -> Vector2:
	if viewport_size_override != Vector2.ZERO:
		return viewport_size_override
	return get_viewport().get_visible_rect().size


func _window_unfocused() -> bool:
	return _service != null and not _service.window_focused


func _player_id() -> int:
	if player_id >= 0:
		return player_id
	return player_unit.player_id if player_unit != null and is_instance_valid(player_unit) else 0


func _player_controller() -> PlayerController:
	if player_unit == null or not is_instance_valid(player_unit):
		return null
	return player_unit.controller as PlayerController


## The ground under the player's unit (the unit's own height where there is no terrain).
func _player_ground() -> Vector3:
	var at := Vector3.ZERO
	if player_unit != null and is_instance_valid(player_unit):
		at = player_unit.global_position
	elif _from_camera != null:
		at = _from_camera.global_position
	if terrain != null:
		var h := TerrainSurface.height_at(terrain, at.x, at.z)
		if not is_nan(h):
			at.y = h
	return at
