class_name UnitRanged
extends Node
## The bow and the crossbow of a unit: which weapon is in the hands, the tension of the string, the tremble of the aim,
## the reload, the quiver, the shot. Beside the melee machine (UnitCombat), never inside it: with a bow in the
## hands the melee machine does not start a swing or a guard (`allows_melee()`).
##
## Everything here is a function of the commands and of the unit's own state, advanced at the 60 Hz tick: the tension,
## the sway of the aim (a smooth function of `unit_id` and of the tick), the spread of a shot (a hash of `unit_id` and
## of the shot number), the point the projectile leaves from (the unit's eye height and its look angles). Not one
## value is read from the pose on screen, the camera or the animation level of detail (docs/TECH.md 5.6).
##
## Bow:  READY --attack--> NOCKING (the hand takes an arrow from the bag and nocks it: `nock_ticks`, only when no
##       arrow is on the string yet) --> DRAWING --(full)--> HELD --release--> LOOSING --> READY (the string is bare
##       again). Released before `min_loose_tension` the draw is let down without a shot, the arrow stays nocked. Holding a full draw tires the arms: the stamina
##       drains and the aim sways more and more; with no stamina left the arrow is loosed by itself.
## Crossbow: READY (loaded) --attack--> TRIGGER --> shot --> RELOADING --> READY. A reload is cancelled by a dodge, a
##       jump, a sprint, a stagger or a change of weapon (state EMPTY, then it starts again).

enum State { NONE, READY, DRAWING, HELD, LOOSING, TRIGGER, EMPTY, RELOADING, SWAPPING, NOCKING }

var unit: Unit
var state: State = State.NONE
var state_ticks: int = 0
## 0..1: how far the string is drawn (a crossbow is always at 1 when loaded).
var tension: float = 0.0
## Sway of the aim (radians, yaw to the left and pitch up like the look angles): added to the look direction of the shot.
var aim_offset: Vector2 = Vector2.ZERO
## Ticks at full tension.
var hold_ticks: int = 0
## Bow: an arrow is on the string (nocked). Crossbow: a bolt is on the string.
var nocked: bool = false
var loaded: bool = false
var reload_done_ticks: int = 0
## The right mouse button / left trigger is held with a ranged weapon in the hands (zoom and a steadier aim).
var is_aiming: bool = false
## Number of shots of this unit (also the seed of their spread).
var shot_count: int = 0
## Ticks since the last shot left (visual: the recoil of the bow hand).
var ticks_since_loose: int = 100000
## How far the archer has turned side on (0 = faces the target, 1 = the full stance of the weapon): the simulation turns the trunk,
## and the slung shield, its solid and the hit volumes follow (see `stance_angle`). It moves by whole ticks (`RangedWeaponData`).
var stance_turn: float = 0.0

var _ammo: Dictionary = {}
var _attack_held: bool = false
var _press_age: int = -1
var _swap_target: int = 0
var _swap_left: int = 0
var _swap_total: int = 0
var _swap_changed: bool = false
var _reload_blocked: bool = false
var _phase_a: float = 0.0
var _phase_b: float = 0.0
var _phase_c: float = 0.0
var _phase_d: float = 0.0
var _rules: ProjectileRules
## The weapon whose stance is being turned (kept while the trunk turns back, whatever is in the hands by then).
var _stance_data: RangedWeaponData
## The crossbow has been given its first bolt (`starts_loaded`): done when it is first in the hands.
var _crossbow_ready: bool = false
## Pitch to add for the sights, per weapon and speed (rounded to half a metre per second).
static var _zeroing_cache: Dictionary = {}


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	_rules = ProjectileSystem.rules
	_seed_phases()
	reset()
	unit.died.connect(func(_info: HitInfo) -> void: on_died())


func reset() -> void:
	state = State.NONE
	state_ticks = 0
	tension = 0.0
	aim_offset = Vector2.ZERO
	hold_ticks = 0
	is_aiming = false
	_attack_held = false
	_press_age = -1
	_swap_left = 0
	_reload_blocked = false
	reload_done_ticks = 0
	ticks_since_loose = 100000
	stance_turn = 0.0
	_stance_data = null
	loaded = false
	nocked = false
	_crossbow_ready = false
	_ammo.clear()
	var data := unit.equipment.active_ranged()
	if data != null:
		_init_crossbow(data)
		state = State.READY if (not data.is_crossbow() or loaded) else State.EMPTY


func _init_crossbow(data: RangedWeaponData) -> void:
	if data.is_crossbow() and not _crossbow_ready:
		_crossbow_ready = true
		loaded = data.starts_loaded
		reload_done_ticks = 0


func _seed_phases() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([unit.unit_id, 0x41524301])
	_phase_a = rng.randf() * TAU
	_phase_b = rng.randf() * TAU
	_phase_c = rng.randf() * TAU
	_phase_d = rng.randf() * TAU


# --- What the rest of the unit asks ----------------------------------------------------------------------

## False while a bow or a crossbow is in the hands (or being swapped): no swing, no guard.
func allows_melee() -> bool:
	return unit.equipment.slot == Unit.WeaponSlot.SWORD and state != State.SWAPPING


func allows_sprint() -> bool:
	var data := unit.equipment.active_ranged()
	if data == null:
		return state != State.SWAPPING
	return data.can_sprint and state != State.SWAPPING


## Walking speed multiplier of the current state.
func move_mult() -> float:
	var data := unit.equipment.active_ranged()
	if data == null:
		return 1.0 if state != State.SWAPPING else _rules.swap_move_mult
	match state:
		State.DRAWING, State.HELD:
			return data.move_mult_drawing * (data.move_mult_aiming if is_aiming else 1.0)
		State.RELOADING, State.NOCKING:
			return data.move_mult_reloading
		State.SWAPPING:
			return _rules.swap_move_mult
	return data.move_mult_aiming if is_aiming else data.move_mult_ready


func is_busy() -> bool:
	return state == State.SWAPPING


## Reload progress 0..1 (crossbow).
func reload_progress() -> float:
	var data := unit.equipment.active_ranged()
	if data == null or data.reload_ticks <= 0:
		return 1.0 if loaded else 0.0
	return 1.0 if loaded else clampf(float(reload_done_ticks) / float(data.reload_ticks), 0.0, 1.0)


## How far the arrow is on the string, 0..1 (bow): the progress of the nocking, 1 once nocked, 0 with a bare string.
func nock_progress() -> float:
	var data := unit.equipment.active_ranged()
	if state == State.NOCKING and data != null:
		return clampf(float(state_ticks) / float(maxi(data.nock_ticks, 1)), 0.0, 1.0)
	return 1.0 if nocked else 0.0


## Puts an arrow on the string at once (a unit that starts a scene ready to shoot, tests).
func set_nocked(on: bool) -> void:
	nocked = on


## Progress of the change of weapon 0..1.
func swap_progress() -> float:
	return 1.0 - float(_swap_left) / float(maxi(_swap_total, 1)) if state == State.SWAPPING else 1.0


func swap_target() -> int:
	return _swap_target


# --- Quiver ---------------------------------------------------------------------------------------------

func ammo_capacity(ammo_id: StringName) -> int:
	var capacity: int = 0
	for data: RangedWeaponData in [unit.equipment.bow, unit.equipment.crossbow]:
		if data != null and data.projectile != null and data.projectile.ammo_id == ammo_id:
			capacity = maxi(capacity, data.ammo_capacity)
	return capacity


func ammo_count(ammo_id: StringName) -> int:
	if not _ammo.has(ammo_id):
		var start: int = 0
		for data: RangedWeaponData in [unit.equipment.bow, unit.equipment.crossbow]:
			if data != null and data.projectile != null and data.projectile.ammo_id == ammo_id:
				start = maxi(start, data.ammo_start)
		_ammo[ammo_id] = start
	return _ammo[ammo_id]


func ammo_room(ammo_id: StringName) -> int:
	return maxi(0, ammo_capacity(ammo_id) - ammo_count(ammo_id))


func add_ammo(ammo_id: StringName, count: int) -> void:
	set_ammo(ammo_id, ammo_count(ammo_id) + count)


## Sets a quiver count, capped by the capacity of the weapons that use this ammunition (a kind no weapon uses is uncapped).
func set_ammo(ammo_id: StringName, count: int) -> void:
	ammo_count(ammo_id)
	var capacity := ammo_capacity(ammo_id)
	_ammo[ammo_id] = clampi(count, 0, capacity if capacity > 0 else maxi(count, 0))
	unit.ammo_changed.emit(ammo_id, _ammo[ammo_id])


## Arrows or bolts left for the weapon in the hands.
func ammo_left() -> int:
	var data := unit.equipment.active_ranged()
	if data == null or data.projectile == null:
		return 0
	return ammo_count(data.projectile.ammo_id)


# --- Tick -------------------------------------------------------------------------------------------------

func tick(cmd: UnitCommand) -> void:
	_tick_state(cmd)
	_step_stance()


## Turns the trunk one tick towards (the bow is up) or away from the side-on stance.
func _step_stance() -> void:
	var data := unit.equipment.active_ranged()
	if stance_turn <= 0.0:
		_stance_data = data
	var up: bool = data != null and data == _stance_data and bow_is_up(data)
	if _stance_data == null:
		stance_turn = 0.0
		return
	if up:
		stance_turn = minf(1.0, stance_turn + 1.0 / float(_stance_data.stance_turn_ticks))
	else:
		stance_turn = maxf(0.0, stance_turn - 1.0 / float(_stance_data.stance_return_ticks))
	# Whole ticks: ten steps of a tenth are one, not 0.9999999999999999 (and the same on every machine).
	if stance_turn > 0.999999:
		stance_turn = 1.0
	elif stance_turn < 0.000001:
		stance_turn = 0.0


## Whether the archer stands side on now: a bow is being nocked, drawn, held or loosed, the player aims it, or an arrow is nocked
## and the string is at rest (`stance_hold_when_nocked`).
func bow_is_up(data: RangedWeaponData) -> bool:
	if data == null or data.is_crossbow() or data.stance_turn_degrees <= 0.0 or state == State.SWAPPING:
		return false
	if data.stance_hold_when_nocked and nocked and state == State.READY:
		return true
	return is_aiming or state == State.NOCKING or state == State.DRAWING or state == State.HELD or state == State.LOOSING


## The angle (radians) the trunk is turned by about the vertical, the left shoulder going forward and the right one back: the
## angle of the .tres, eased (smoothstep) over the ticks. 0 when the archer faces the target.
func stance_angle() -> float:
	if _stance_data == null or stance_turn <= 0.0:
		return 0.0
	return deg_to_rad(_stance_data.stance_turn_degrees) * smoothstep(0.0, 1.0, stance_turn)


## How far the stance is reached (0..1, eased like the angle): 0 facing the target, 1 side on.
func stance_fraction() -> float:
	if _stance_data == null or stance_turn <= 0.0:
		return 0.0
	return smoothstep(0.0, 1.0, stance_turn)


## How far the upper body has moved with the turn, in the frame of the unit (x right, y up, z back, as in the scene): the archer
## sits back, away from the string.
func stance_offset() -> Vector3:
	if _stance_data == null or stance_turn <= 0.0:
		return Vector3.ZERO
	return _stance_data.stance_shift * smoothstep(0.0, 1.0, stance_turn)


func _tick_state(cmd: UnitCommand) -> void:
	ticks_since_loose += 1
	if cmd.interact:
		ProjectileSystem.request_pickup(unit)
	var melee_state := unit.combat.state
	if cmd.attack_pressed:
		_attack_held = true
		_press_age = 0
	elif _press_age >= 0:
		_press_age += 1
		if _press_age > unit.stats.input_buffer_ticks:
			_press_age = -1
	if cmd.attack_released:
		_attack_held = false
	if state == State.SWAPPING:
		_tick_swap()
		return
	if cmd.select_weapon >= 0 and cmd.select_weapon != unit.equipment.slot and unit.equipment.has_slot(cmd.select_weapon) \
			and (melee_state == Unit.CombatState.IDLE or melee_state == Unit.CombatState.BLOCKING):
		_begin_swap(cmd.select_weapon)
		return
	var data := unit.equipment.active_ranged()
	if data == null:
		_idle_with_sword()
		return
	if state == State.NONE:
		_init_crossbow(data)
		_set_state(State.READY if (not data.is_crossbow() or loaded) else State.EMPTY)
	state_ticks += 1
	# What takes the hands off the string: a dodge or a stagger (a jump or a sprint also stops a reload).
	var broken := melee_state == Unit.CombatState.DODGING or melee_state == Unit.CombatState.STAGGERED
	is_aiming = cmd.block and not broken and state != State.EMPTY and state != State.RELOADING
	if broken:
		_interrupt(true)
		_reload_blocked = true
		_update_aim_offset(data, cmd)
		return
	_reload_blocked = false
	if data.is_crossbow():
		_tick_crossbow(data, cmd)
	else:
		_tick_bow(data, cmd)
	_update_aim_offset(data, cmd)


func _idle_with_sword() -> void:
	if state != State.NONE:
		_set_state(State.NONE)
	tension = 0.0
	is_aiming = false
	aim_offset = Vector2.ZERO


func _set_state(new_state: State) -> void:
	if state == new_state:
		return
	state = new_state
	state_ticks = 0
	unit.ranged_state_changed.emit(state)


## The hands go off the string without a shot, as an archer lowers the bow: a drawn bow (drawing or at full draw) is let down, the arrow
## stays nocked, and the unit no longer counts the attack as held (so a later release does not loose it). The tactical view calls it
## when it takes the soldier's hands (docs/TECH.md 5.8). A reload goes on.
func let_down() -> void:
	_attack_held = false
	_press_age = -1
	if state == State.DRAWING or state == State.HELD:
		_interrupt(true)


## Takes the hands off the string: the draw is let down (no shot, the arrow is not used), a reload stops.
func _interrupt(show_signal: bool) -> void:
	var data := unit.equipment.active_ranged()
	if data == null:
		return
	match state:
		State.DRAWING, State.HELD, State.TRIGGER:
			tension = 1.0 if data.is_crossbow() and loaded else 0.0
			hold_ticks = 0
			_set_state(State.READY)
			if show_signal:
				unit.draw_cancelled.emit()
		State.RELOADING:
			if not data.keep_reload_progress:
				reload_done_ticks = 0
			_set_state(State.EMPTY)
			if show_signal:
				unit.reload_interrupted.emit()
		State.NOCKING:
			# The arrow goes back to the bag (or falls): nothing is lost, the string is bare.
			nocked = false
			_set_state(State.READY)
			if show_signal:
				unit.draw_cancelled.emit()
	_press_age = -1


# --- Bow --------------------------------------------------------------------------------------------------

func _tick_bow(data: RangedWeaponData, cmd: UnitCommand) -> void:
	if cmd.jump and (state == State.DRAWING or state == State.HELD):
		# A jump takes the hands off the string like a dodge does: the draw is let down, the arrow stays nocked.
		_interrupt(true)
		return
	match state:
		State.READY:
			if _press_age >= 0 and _attack_held:
				_start_nock_or_draw(data)
			elif _press_age >= 0:
				_press_age = -1 # a click shorter than a tick: the string was never drawn
		State.NOCKING:
			if _nock_interrupted_by_input(cmd):
				_interrupt(true)
				_reload_blocked = true
				return
			if state_ticks >= data.nock_ticks:
				nocked = true
				_set_state(State.READY)
				unit.arrow_nocked.emit()
				if _attack_held:
					_try_start_draw(data)
		State.DRAWING:
			var step := 1.0 / float(maxi(data.draw_ticks, 1))
			tension = minf(1.0, tension + step)
			if not _attack_held:
				_loose(data)
			elif tension >= 1.0:
				hold_ticks = 0
				_set_state(State.HELD)
		State.HELD:
			hold_ticks += 1
			if not _attack_held:
				_loose(data)
				return
			if hold_ticks > data.hold_free_ticks:
				unit.stamina.consume(data.hold_stamina_per_second * Unit.TICK_DELTA * unit.equipment.stamina_cost_mult())
				if unit.stamina.value <= 0.0 and data.loose_when_exhausted:
					_loose(data)
		State.LOOSING:
			if state_ticks >= data.recovery_ticks:
				_set_state(State.READY)
				if _press_age >= 0 and _attack_held:
					_start_nock_or_draw(data)


## The press on the attack: with a bare string the hand goes to the bag first, an arrow already nocked is drawn at once.
func _start_nock_or_draw(data: RangedWeaponData) -> void:
	if nocked:
		_try_start_draw(data)
		return
	_press_age = -1
	if ammo_left() <= 0:
		unit.ranged_dry.emit()
		return
	if unit.is_airborne and not unit.stats.attack_in_air:
		return
	if data.nock_ticks <= 0:
		nocked = true
		_try_start_draw(data)
		return
	_set_state(State.NOCKING)


func _nock_interrupted_by_input(cmd: UnitCommand) -> bool:
	return cmd.jump or (cmd.sprint and cmd.move != Vector2.ZERO)


func _try_start_draw(data: RangedWeaponData) -> void:
	_press_age = -1
	if ammo_left() <= 0:
		unit.ranged_dry.emit()
		return
	if not unit.stamina.can_spend():
		return
	if unit.is_airborne and not unit.stats.attack_in_air:
		return
	unit.stamina.consume(data.draw_stamina_cost * unit.equipment.stamina_cost_mult())
	tension = 0.0
	hold_ticks = 0
	_set_state(State.DRAWING)


## Releases the string. A draw shorter than the minimum is just let down.
func _loose(data: RangedWeaponData) -> void:
	var drawn := tension
	tension = 0.0
	hold_ticks = 0
	if drawn < data.min_loose_tension or ammo_left() <= 0:
		_set_state(State.READY)
		unit.draw_cancelled.emit()
		return
	_fire(data, drawn)
	nocked = false
	_set_state(State.LOOSING)


# --- Crossbow ---------------------------------------------------------------------------------------------

func _tick_crossbow(data: RangedWeaponData, _cmd: UnitCommand) -> void:
	match state:
		State.READY:
			tension = 1.0 if loaded else 0.0
			if not loaded:
				_set_state(State.EMPTY)
			elif _press_age >= 0:
				_press_age = -1
				if unit.is_airborne and not unit.stats.attack_in_air:
					return
				_set_state(State.TRIGGER)
		State.TRIGGER:
			if state_ticks >= data.trigger_ticks:
				_fire(data, 1.0)
				loaded = false
				tension = 0.0
				reload_done_ticks = 0
				_set_state(State.LOOSING)
		State.LOOSING:
			if state_ticks >= data.recovery_ticks:
				_set_state(State.EMPTY)
		State.EMPTY:
			if loaded:
				_set_state(State.READY)
			elif ammo_left() > 0 and not _reload_blocked:
				if reload_done_ticks == 0:
					unit.stamina.consume(data.reload_stamina_cost * unit.equipment.stamina_cost_mult())
				_set_state(State.RELOADING)
			elif _press_age >= 0:
				_press_age = -1
				if ammo_left() <= 0 and not loaded:
					unit.ranged_dry.emit()
		State.RELOADING:
			if _reload_interrupted_by_input(_cmd):
				_interrupt(true)
				_reload_blocked = true
				return
			reload_done_ticks += 1
			if reload_done_ticks >= data.reload_ticks:
				var ammo_id := data.projectile.ammo_id
				set_ammo(ammo_id, ammo_count(ammo_id) - 1)
				loaded = true
				reload_done_ticks = 0
				tension = 1.0
				_set_state(State.READY)
				unit.reload_finished.emit()


## A jump or a sprint takes the hands off the winch (a dodge or a stagger arrive through the melee state).
func _reload_interrupted_by_input(cmd: UnitCommand) -> bool:
	return cmd.jump or (cmd.sprint and cmd.move != Vector2.ZERO)


## The air was full: the shot did not leave. The arrow is back in the quiver (or the bolt on the crossbow).
func refund(projectile: ProjectileData) -> void:
	if unit.equipment.active_ranged() != null and unit.equipment.active_ranged().is_crossbow():
		loaded = true
		tension = 1.0
	else:
		add_ammo(projectile.ammo_id, 1)


# --- Aim and shot -----------------------------------------------------------------------------------------

## The point the projectile leaves from: the eye of the unit (its height from UnitStats, not from the pose), shifted
## by the muzzle offset of the weapon along the look direction. A wall between the eye and the muzzle shortens it.
func muzzle_point(data: RangedWeaponData, yaw: float, pitch: float) -> Vector3:
	var height: float = unit.stats.eye_height_crouch if unit.locomotion.is_crouching else unit.stats.eye_height_stand
	var eye: Vector3 = unit.global_position + Vector3(0.0, height, 0.0)
	var look := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	var offset := data.muzzle_offset
	return eye + look * Vector3(offset.x, offset.y, -offset.z)


## The point the camera of the third person takes while aiming: the muzzle line is the line of sight, `aim_camera_distance`
## metres behind it.
func eye_point() -> Vector3:
	var height: float = unit.stats.eye_height_crouch if unit.locomotion.is_crouching else unit.stats.eye_height_stand
	return unit.global_position + Vector3(0.0, height, 0.0)


## The look pitch the weapon follows: the one of the unit cut to what the weapon can be pointed at (`aim_pitch_*_degrees`).
func weapon_pitch(data: RangedWeaponData) -> float:
	return clamp_pitch(data, unit.look_pitch)


## `pitch` cut to what the weapon can be pointed at.
static func clamp_pitch(data: RangedWeaponData, pitch: float) -> float:
	if data == null:
		return pitch
	return clampf(pitch, deg_to_rad(data.aim_pitch_min_degrees), deg_to_rad(data.aim_pitch_max_degrees))


## The direction of a shot made now: the look angles, plus the sway, plus the pitch of the sights.
func aim_direction(data: RangedWeaponData, speed: float, spread: Vector2 = Vector2.ZERO) -> Vector3:
	var yaw := unit.look_yaw + aim_offset.x + spread.x
	var pitch := weapon_pitch(data) + aim_offset.y + spread.y + zeroing_pitch(data, speed)
	return Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD


## The pitch that puts the arrow on the line of sight at the sighting distance of the weapon. Worked out for the speed
## rounded to half a metre per second and cached under that same key, so the value of a shot never depends on which
## speed filled the cache first (the order of the units in a tick).
func zeroing_pitch(data: RangedWeaponData, speed: float) -> float:
	if data.zero_distance <= 0.0 or data.projectile == null:
		return 0.0
	var step := roundi(speed * 2.0)
	var key := [data.get_instance_id(), step]
	if not _zeroing_cache.has(key):
		var k: float = data.projectile.drag_k(_rules.air_density)
		_zeroing_cache[key] = Ballistics.zeroing_pitch(float(step) * 0.5, data.zero_distance, k, _rules.gravity)
	return _zeroing_cache[key]


## Forgets the sights worked out so far (a new game, a change of rules).
static func clear_zeroing_cache() -> void:
	_zeroing_cache.clear()


func _fire(data: RangedWeaponData, drawn_tension: float) -> void:
	var projectile := data.projectile
	if projectile == null:
		return
	var speed := data.speed_at(drawn_tension)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([unit.unit_id, shot_count, 0x53504541])
	var cone := deg_to_rad(data.spread_degrees) * sqrt(rng.randf())
	var around := rng.randf() * TAU
	var spread := Vector2(cos(around), sin(around)) * cone
	var direction := aim_direction(data, speed, spread)
	var yaw := unit.look_yaw + aim_offset.x
	var pitch := weapon_pitch(data) + aim_offset.y
	var muzzle := muzzle_point(data, yaw, pitch)
	var eye := eye_point()
	var space := unit.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(eye, muzzle, _rules.world_mask)
	var wall := space.intersect_ray(query)
	if not wall.is_empty():
		muzzle = (wall.get("position") as Vector3) - direction * _rules.muzzle_wall_clearance
	var index := shot_count
	shot_count += 1
	ammo_count(projectile.ammo_id)
	if not data.is_crossbow():
		set_ammo(projectile.ammo_id, ammo_count(projectile.ammo_id) - 1)
	ProjectileSystem.launch(unit, projectile, muzzle, direction * speed, index, drawn_tension)
	ticks_since_loose = 0


## The sway of the aim: two smooth waves of unrelated frequencies per axis, their phases taken from `unit_id`, an
## amplitude that grows with the time the draw is held, the tiredness and the walking, and shrinks when aiming.
func _update_aim_offset(data: RangedWeaponData, _cmd: UnitCommand) -> void:
	var amplitude: float = 0.0
	var drawing := state == State.DRAWING or state == State.HELD
	var steady_loaded := data.is_crossbow() and loaded and (state == State.READY or state == State.TRIGGER)
	if drawing or steady_loaded:
		amplitude = data.tremble_base_degrees
		if state == State.HELD:
			amplitude += data.tremble_growth_degrees_per_second * maxf(0.0, float(hold_ticks - data.hold_free_ticks)) / 60.0
		amplitude = minf(amplitude, data.tremble_max_degrees)
		var stamina_ratio: float = unit.stamina.value / maxf(1.0, unit.stamina.max_value)
		amplitude += data.tremble_tired_degrees * (1.0 - stamina_ratio)
		amplitude += data.tremble_per_move_speed * Vector2(unit.velocity.x, unit.velocity.z).length()
		if state == State.DRAWING:
			amplitude *= lerpf(0.5, 1.0, tension)
		if is_aiming:
			amplitude *= data.aim_steady_multiplier
	if amplitude <= 0.0:
		aim_offset = Vector2.ZERO
		return
	var w: float = TAU * data.tremble_frequency_hz * float(unit.sim_tick) * Unit.TICK_DELTA
	var yaw: float = (sin(w + _phase_a) + 0.5 * sin(2.3 * w + _phase_b)) / 1.5
	var pitch: float = (sin(1.3 * w + _phase_c) + 0.5 * sin(2.9 * w + _phase_d)) / 1.5
	aim_offset = Vector2(yaw, pitch) * deg_to_rad(amplitude)


# --- Change of weapon -------------------------------------------------------------------------------------

func _begin_swap(target: int) -> void:
	_interrupt(true)
	var old := unit.equipment.active_ranged()
	var new_data := unit.equipment.ranged_for(target)
	var ticks: int = unit.stats.sword_swap_ticks
	if old != null:
		ticks = maxi(ticks, old.swap_ticks) if new_data == null else maxi(old.swap_ticks, new_data.swap_ticks)
	elif new_data != null:
		ticks = maxi(ticks, new_data.swap_ticks)
	_swap_target = target
	_swap_total = maxi(ticks, 2)
	_swap_left = _swap_total
	_swap_changed = false
	nocked = false # the arrow goes back to the bag with the bow
	tension = 0.0
	hold_ticks = 0
	is_aiming = false
	_press_age = -1
	_set_state(State.SWAPPING)


func _tick_swap() -> void:
	_swap_left -= 1
	if not _swap_changed and _swap_left <= _swap_total / 2:
		_swap_changed = true
		unit.equipment.slot = _swap_target
		unit.solid.reset()
		unit.weapon_slot_changed.emit(_swap_target)
	if _swap_left <= 0:
		var data := unit.equipment.active_ranged()
		if data == null:
			_set_state(State.NONE)
		else:
			_init_crossbow(data)
			tension = 1.0 if data.is_crossbow() and loaded else 0.0
			_set_state(State.READY if (not data.is_crossbow() or loaded) else State.EMPTY)
		_attack_held = false


## The unit died: nothing is drawn any more.
func on_died() -> void:
	_interrupt(true) # the creak of the string or the winch stops with the unit (draw_cancelled / reload_interrupted)
	tension = 0.0
	hold_ticks = 0
	is_aiming = false
	aim_offset = Vector2.ZERO
	_attack_held = false
	_press_age = -1
