class_name PlayerController
extends UnitController
## Reads the InputMap (physical keys and gamepad, see GDD 11) and the mouse, and produces one command
## per tick. The same command comes out of every device (docs/TECH.md 5.5).
## Actions: move_forward/back/left/right, look_left/right/up/down (right stick), attack, block,
## dodge, sprint, jump, crouch, walk_toggle (Caps Lock: switches between the run gait and the walk
## gait; on a gamepad the tilt of the stick sets the pace), toggle_view (camera), pause_menu.
## Personal preferences (sensitivity, inversion, hold or toggle) come from PlayerPreferences and are
## read when needed, so they change live; technical feel (dead zones, triggers) from InputSettings.

@export var max_pitch_degrees: float = 85.0
## Capture the mouse on start (ignored when running headless). Without it the unit is driven all the
## same (mouse released, gamepad and keyboard working).
@export var capture_mouse: bool = true
## Dead zones, curves and triggers. Null = game/data/input/input_settings.tres.
@export var input_settings: InputSettings
## Personal preferences. Null = the shared PlayerPreferences.current().
@export var preferences: PlayerPreferences
## A menu (or a test) sets it: the unit stands still and every held button is released.
var menu_open: bool = false
## The tactical view sets it (docs/TECH.md 5.8): the unit stands still with its guard up (shield raised, if it has one in
## hand), reads no input, and the mouse stays free. A limit until the soldier AI can take the unit over (`soldier-ai`).
var tactical_hold: bool = false:
	set(value):
		if value != tactical_hold:
			# What was clicked or turned while the view was up (or just before it) is not the soldier's: nothing carries over.
			_tap_press = false
			_tap_release = false
			_weapon_steps = 0
		tactical_hold = value
## Tests: the device sprint and crouch modes are looked up for (-1 = the last used device).
var forced_device: int = -1

var _yaw: float = 0.0
var _pitch: float = 0.0
var _initialized: bool = false
var _walk_mode: bool = false
## The attack button was reported as pressed and not yet as released.
var _attack_down: bool = false
## The click that gave the mouse back to the game is not an attack: ignored until released.
var _swallow_attack: bool = false
var _stick_look := StickLook.new()
var _attack_trigger := TriggerButton.new()
var _block_trigger := TriggerButton.new()
var _sprint := HoldToggle.new()
var _crouch := HoldToggle.new()
## A digital press or release of `attack` that arrived between two ticks (a very short click).
var _tap_press: bool = false
var _tap_release: bool = false
## Weapon changes asked since the last tick (+1 next, -1 previous): the mouse wheel is a click that is over before the
## tick polls it, so the events are counted here.
var _weapon_steps: int = 0
## The line the reticle looks along, given by the camera rig of the local player (origin, direction, mask of what is aimed at,
## how far to look). Not valid until a rig gave one: a controller without a camera (a test, a replay) keeps the raw look.
var aim_ray_valid: bool = false
var _aim_origin: Vector3 = Vector3.ZERO
var _aim_direction: Vector3 = Vector3.FORWARD
var _aim_mask: int = 7
var _aim_distance: float = 400.0
## How far before the point a thing the camera ray met may be hit by the arrow without blocking it (UnitCameraSettings.aim_blocked_margin).
var _aim_margin: float = 0.0
## The arrow's way is tested once every this many ticks (UnitCameraSettings.aim_blocked_every_ticks); the answer is kept in between.
var _aim_blocked_every: int = 1
var _aim_blocked_wait: int = 0
var _aim_blocked_kept: bool = false
## Presentation only (the reticle of RangedHud reads it, the simulation never does): the arrow cannot reach what the reticle
## covers, something it cannot pass lies between the bow and that point though the camera sees past it. Worked out with the
## command at every tick while aiming, false otherwise.
var aim_blocked: bool = false
var _requested_weapon: int = -1
## The rendered frame the last ray came in on.
var _aim_ray_frame: int = -1
## A ray older than this many rendered frames is ignored (the rig stopped giving one: a menu, a cut-scene, another view).
@export var aim_ray_max_frames: int = 6


func on_attached(unit: Unit) -> void:
	_yaw = unit.look_yaw
	_pitch = unit.look_pitch
	_initialized = true
	if capture_mouse and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func on_detached(_unit: Unit) -> void:
	_initialized = false
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Back on its feet with a new facing: the mouse angles start from it, and a button held at the time
## of death is not a press.
func on_respawn(unit: Unit) -> void:
	_yaw = unit.look_yaw
	_pitch = unit.look_pitch
	_attack_down = false
	_stick_look.reset()
	_sprint.reset()
	_crouch.reset()


## Asks for a weapon slot by name at the next tick (a `Unit.WeaponSlot`): for the F keys of the demos. A game binds the
## wheel and the d-pad instead (`weapon_next`, `weapon_prev`).
func request_weapon(slot: int) -> void:
	_requested_weapon = slot


func is_local_player() -> bool:
	return true


## The camera rig tells the line of the reticle every frame (presentation); `produce` reads it when the weapon is aimed.
func set_aim_ray(origin: Vector3, direction: Vector3, mask: int, distance: float, blocked_margin: float, blocked_every_ticks: int = 1) -> void:
	_aim_margin = blocked_margin
	_aim_blocked_every = maxi(1, blocked_every_ticks)
	aim_ray_valid = direction.length_squared() > 0.0
	_aim_ray_frame = Engine.get_process_frames()
	_aim_origin = origin
	_aim_direction = direction.normalized() if aim_ray_valid else Vector3.FORWARD
	_aim_mask = mask
	_aim_distance = distance


## While a bow or a crossbow is aimed the camera is over the shoulder, not on the line of the arrow: the direction of the
## command is the one that goes from the muzzle to what the reticle covers (the first thing the camera ray meets in front
## of the unit, or the point of the ray at the sighting distance of the weapon). The simulation never reads the camera.
func aimed_look(unit: Unit) -> Vector2:
	var raw := Vector2(_yaw, _pitch)
	aim_blocked = false
	var data := unit.equipment.active_ranged()
	if not aim_ray_valid or data == null or not unit.is_inside_tree() or Engine.get_process_frames() - _aim_ray_frame > aim_ray_max_frames:
		return raw
	var ranged := unit.ranged
	var eye := ranged.eye_point()
	var exclude: Array[RID] = [unit.get_rid()]
	var fallback_distance := data.zero_distance if data.zero_distance > 0.0 else 50.0
	var space := unit.get_world_3d().direct_space_state
	var target := AimConvergence.aim_point(space, _aim_origin, _aim_direction, eye, _aim_mask,
			exclude, _aim_distance, fallback_distance)
	var muzzle_for := func(yaw: float, pitch: float) -> Vector3:
		return ranged.muzzle_point(data, yaw, UnitRanged.clamp_pitch(data, pitch))
	var solution := AimConvergence.solve(muzzle_for, target.point, raw.x, raw.y, raw)
	if not solution.reachable:
		# The point is against the muzzle or beside it: blocked, unless it is a unit in contact (the target is not an obstacle).
		aim_blocked = not target.collider is Unit
		return solution.angles
	var muzzle: Vector3 = muzzle_for.call(solution.angles.x, solution.angles.y)
	if _aim_blocked_wait <= 0:
		_aim_blocked_kept = AimConvergence.is_blocked(space, unit, eye, muzzle, target, data, _aim_margin)
		_aim_blocked_wait = _aim_blocked_every
	_aim_blocked_wait -= 1
	aim_blocked = _aim_blocked_kept
	return solution.angles


func live_look() -> Vector2:
	return Vector2(_yaw, _pitch) if _initialized else Vector2(NAN, NAN)


func _input(event: InputEvent) -> void:
	if tactical_hold:
		return # a click or a notch of the wheel in the tactical view is the view's (designate, zoom), not an attack or a weapon change
	_count_weapon_change(event)
	# A click shorter than a tick is polled as nothing: remember the digital events of `attack`.
	if event is InputEventJoypadMotion or not event.is_action("attack"):
		return
	if event.is_pressed():
		_tap_press = true
	else:
		_tap_release = true


## Mouse wheel (down = next weapon, up = previous) or the gamepad's RB + d-pad right / left. The d-pad alone is the squads'
## (later): the gamepad needs the skill modifier held, which the keyboard and mouse never use.
func _count_weapon_change(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var gamepad := event is InputEventJoypadButton
	if gamepad and not Input.is_action_pressed("skill_modifier"):
		return
	if event.is_action("weapon_next"):
		_weapon_steps += 1
	elif event.is_action("weapon_prev"):
		_weapon_steps -= 1


## The slot `steps` places after the one in the hands (or being brought out), among those the unit has.
func _weapon_after(unit: Unit, steps: int) -> int:
	var current := unit.equipment.slot
	if unit.ranged.state == UnitRanged.State.SWAPPING:
		current = unit.ranged.swap_target()
	var direction := 1 if steps > 0 else -1
	var slot := current
	for i: int in absi(steps):
		for tries: int in 3:
			slot = posmod(slot + direction, 3)
			if unit.equipment.has_slot(slot):
				break
	return slot


func _unhandled_input(event: InputEvent) -> void:
	if tactical_hold:
		return # the tactical view owns the mouse and the buttons
	var motion := event as InputEventMouseMotion
	if motion != null and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var prefs := _prefs()
		var vertical := 1.0 if prefs.mouse_invert_y else -1.0 # mouse up looks up unless inverted
		_yaw = wrapf(_yaw - motion.relative.x * prefs.mouse_sensitivity_x, -PI, PI)
		var limit := deg_to_rad(max_pitch_degrees)
		_pitch = clampf(_pitch + vertical * motion.relative.y * prefs.mouse_sensitivity_y, -limit, limit)
		return
	# Esc or the gamepad's Start (never ui_cancel: it includes the B button, which is the dodge).
	if event.is_action_pressed("pause_menu"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			return
		if event is InputEventJoypadButton and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _can_capture_mouse():
			_recapture_mouse() # a gamepad player has no click to give the game back
			return
	var button := event as InputEventMouseButton
	if button != null and button.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _can_capture_mouse():
		_recapture_mouse()


func _can_capture_mouse() -> bool:
	return capture_mouse and DisplayServer.get_name() != "headless"


func _recapture_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_swallow_attack = true
	get_viewport().set_input_as_handled()


## True when the unit may be driven: no menu, the window has the focus, and the mouse is captured
## (unless this controller was told not to capture it, or the game runs headless).
func _is_active() -> bool:
	if menu_open or tactical_hold or not _window_focused():
		return false
	return not capture_mouse or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or DisplayServer.get_name() == "headless"


func _service() -> InputDeviceService:
	var tree := get_tree()
	return tree.root.get_node_or_null("InputDevices") as InputDeviceService if tree != null else null


func _window_focused() -> bool:
	var service := _service()
	return service == null or service.window_focused


## The device that pressed (sprint and crouch modes are per device).
func _device() -> int:
	if forced_device >= 0:
		return forced_device
	var service := _service()
	return service.last_device if service != null else InputDeviceService.Device.KEYBOARD_MOUSE


func _settings() -> InputSettings:
	return input_settings if input_settings != null else InputSettings.default()


func _prefs() -> PlayerPreferences:
	return preferences if preferences != null else PlayerPreferences.current()


## Right stick: turns the camera. Speed times the frame time, so the turn does not depend on the
## frame rate. Runs every frame (like the mouse) and not at the 60 Hz tick: the camera reads the
## result at once (`live_look`) and the tick samples it into the command.
func _process(delta: float) -> void:
	if not _initialized:
		return
	var raw := Vector2.ZERO
	if _is_active():
		raw = Input.get_vector("look_left", "look_right", "look_up", "look_down", 0.0)
	var turn := _stick_look.step(raw, delta, _settings(), _prefs())
	if turn == Vector2.ZERO:
		return
	_yaw = wrapf(_yaw + turn.x, -PI, PI)
	var limit := deg_to_rad(max_pitch_degrees)
	_pitch = clampf(_pitch + turn.y, -limit, limit)


func produce(unit: Unit, tick: int) -> UnitCommand:
	aim_blocked = false # worked out again below while aiming; a menu or a window without the focus leaves it off
	if not unit.ranged.is_aiming:
		_aim_blocked_wait = 0 # the next aim starts with a fresh answer
	if not _initialized:
		_yaw = unit.look_yaw
		_pitch = unit.look_pitch
		_initialized = true
	var settings := _settings()
	# Triggers are read as strengths with hysteresis (down at `press`, up under `release`).
	_attack_trigger.update(Input.get_action_raw_strength("attack"), settings.trigger_press_threshold, settings.trigger_release_threshold)
	_block_trigger.update(Input.get_action_raw_strength("block"), settings.trigger_press_threshold, settings.trigger_release_threshold)
	var tap_press := _tap_press
	var tap_release := _tap_release
	_tap_press = false
	_tap_release = false
	if Input.is_action_just_pressed("walk_toggle"):
		_walk_mode = not _walk_mode
	var cmd := UnitCommand.new()
	cmd.tick = tick
	cmd.look_yaw = _yaw
	cmd.look_pitch = _pitch
	if not _is_active():
		# Menu / released mouse (Esc) / window without the focus: the unit stands still. A button
		# held at that moment is released for the unit too, otherwise a light attack would keep
		# charging into a heavy one.
		cmd.attack_released = _attack_down
		_attack_down = false
		_weapon_steps = 0
		_sprint.reset()
		_crouch.reset()
		# In the tactical view the soldier does not stand defenceless: shield up, facing where it faced.
		cmd.block = tactical_hold and unit.equipment.shield != null and unit.ranged.allows_melee()
		return cmd
	# Raw stick (no action dead zone), then the dead zone and the curve of the settings. A key gives
	# a vector of length 1, which the curve leaves alone.
	cmd.move = settings.get_move_stick().shape(Input.get_vector("move_left", "move_right", "move_back", "move_forward", 0.0))
	cmd.run = not _walk_mode
	var prefs := _prefs()
	var device := _device()
	cmd.sprint = _sprint.update(Input.is_action_pressed("sprint"), prefs.sprint_mode(device))
	if _sprint.latched and cmd.move == Vector2.ZERO:
		_sprint.latched = false # a toggled sprint ends when the player stops
		cmd.sprint = false
	if cmd.sprint and cmd.move != Vector2.ZERO:
		# A sprint is at full speed: the stick only gives the direction (the unit scales its speed by
		# the length of `move`, and the stamina cost is the same whatever the tilt).
		cmd.move = cmd.move.normalized()
	cmd.crouch = _crouch.update(Input.is_action_pressed("crouch"), prefs.crouch_mode(device))
	cmd.jump = Input.is_action_just_pressed("jump")
	cmd.interact = Input.is_action_just_pressed("interact") and not Input.is_action_pressed("skill_modifier")
	if _weapon_steps != 0:
		cmd.select_weapon = _weapon_after(unit, clampi(_weapon_steps, -2, 2))
		_weapon_steps = 0
	if _requested_weapon >= 0:
		cmd.select_weapon = _requested_weapon # a slot asked for by name (the demos' F keys)
		_requested_weapon = -1
	var attack_edge := _attack_trigger.just_pressed or tap_press
	cmd.attack_pressed = attack_edge and not _swallow_attack
	if _swallow_attack and not _attack_trigger.down:
		_swallow_attack = false
	cmd.attack_released = _attack_trigger.just_released or tap_release \
			or (_attack_down and not cmd.attack_pressed and not _attack_trigger.down)
	if cmd.attack_pressed:
		_attack_down = true
	if cmd.attack_released:
		_attack_down = false
	cmd.block = _block_trigger.down
	if cmd.block and unit.ranged.is_aiming:
		# While aiming the look stops where the weapon stops (the limits of the .tres), not at the 85 degrees of walking: the
		# view and the arrow never disagree about how high it goes.
		_pitch = UnitRanged.clamp_pitch(unit.equipment.active_ranged(), _pitch)
		var aimed := aimed_look(unit)
		cmd.look_yaw = aimed.x
		cmd.look_pitch = aimed.y
	if unit.combat.state == Unit.CombatState.BOUND:
		# In a bind the buttons of the blow, the dodge and the jump mean nothing: the same physical buttons choose (docs/TECH.md 5.13). The press
		# that is read here is the one of this tick; a button held since before the bind chooses nothing until it is pressed again.
		cmd.attack_pressed = false
		cmd.jump = false
		if Input.is_action_just_pressed("bind_force"):
			cmd.bind_choice = Bind.Choice.FORCE
		elif Input.is_action_just_pressed("bind_disengage"):
			cmd.bind_choice = Bind.Choice.DISENGAGE
		elif Input.is_action_just_pressed("bind_break"):
			cmd.bind_choice = Bind.Choice.BREAK
		return cmd
	if Input.is_action_just_pressed("dodge"):
		cmd.dodge = true
		# Whatever the tilt, a direction is a direction: a small push of the stick still dodges that
		# way instead of stepping back. No direction held = step back (the unit does that).
		cmd.dodge_direction = cmd.move.normalized() if cmd.move != Vector2.ZERO else Vector2.ZERO
	return cmd
