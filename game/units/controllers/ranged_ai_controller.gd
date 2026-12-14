class_name RangedAIController
extends UnitController
## The archer and the crossbowman: keeps its distance from the nearest enemy, leads the target by its speed, shoots with
## an error that depends on the difficulty, backs off or takes the sword out when it is pressed. One UnitCommand per
## tick, exactly like a player; nothing but what a player sees is read.
##
##   perception (_perceive: the target as it was `reaction_ticks` ago)  ->  decision (_decide: what to do)  ->
##   action (_act: look, move, aim, draw and release)
##
## Balance in a RangedAIDifficulty resource (game/data/ai/ranged_ai_*.tres). All randomness comes from one seeded
## generator: the same seed and the same inputs give the same shots, tick for tick. The target is read through
## `Unit.seen()` (the state at the end of the previous round), never live: the order the units are processed in does
## not change what the shooter does. The aim error is drawn once per shot, when its aim starts.

const DEFAULT_DIFFICULTY: String = "res://game/data/ai/ranged_ai_normal.tres"

enum Intent { NONE, SHOOT, APPROACH, RETREAT, TO_SWORD, TO_RANGED, MELEE }
const INTENT_NAMES: Array[String] = ["none", "shoot", "approach", "retreat", "to sword", "to ranged", "melee"]
enum Cycle { WAIT, AIMING, DRAWING, PAUSE }

@export var difficulty: RangedAIDifficulty
## 0 = derived from the unit id.
@export var rng_seed: int = 0
## The ranged weapon it brings out (a `Unit.WeaponSlot`: BOW or CROSSBOW).
@export var ranged_slot: int = Unit.WeaponSlot.BOW

var target: Unit
var intent: int = Intent.NONE
## The error drawn for each shot (radians: yaw, pitch), in order: what the tests of the dispersion read.
var shot_errors: Array[Vector2] = []
var commands_produced: int = 0

var _unit: Unit
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _seeded: bool = false
var _forced_target: Unit
var _next_retarget: int = 0
var _last_tick: int = -2
var _history: Array[Vector3] = []
var _history_ticks: Array[int] = []
var _observed: Vector3 = Vector3.ZERO
var _velocity: Vector3 = Vector3.ZERO
var _distance: float = 99.0
var _yaw: float = 0.0
var _pitch: float = 0.0
var _wanted_yaw: float = 0.0
var _wanted_pitch: float = 0.0
var _solution_known: bool = false
var _error: Vector2 = Vector2.ZERO
var _cycle: Cycle = Cycle.WAIT
var _cycle_ticks: int = 0
var _pause_left: int = 0
var _extra_hold: int = 0
var _hold_at_full: int = 0
var _last_switch_tick: int = -100000
var _next_melee: int = 0
var _retreat_until: int = 0


func on_attached(unit: Unit) -> void:
	_unit = unit
	if difficulty == null:
		difficulty = load(DEFAULT_DIFFICULTY) as RangedAIDifficulty
	if not _seeded:
		reseed(rng_seed)
	_yaw = unit.look_yaw
	_pitch = unit.look_pitch
	_last_tick = -2


func on_detached(_unit_detached: Unit) -> void:
	_unit = null


func reseed(new_seed: int = 0) -> void:
	rng_seed = new_seed
	_seeded = true
	var effective := new_seed
	if effective == 0 and _unit != null:
		effective = hash(Vector2i(_unit.unit_id, 0xA5C4E2))
	_rng.seed = effective


func set_target(unit: Unit) -> void:
	_forced_target = unit
	target = unit


func intent_name() -> String:
	return INTENT_NAMES[intent]


func debug_text() -> String:
	return "AI archer %s  %s  %.0f m" % [difficulty.display_name if difficulty != null else "?", intent_name(), _distance]


func produce(unit: Unit, tick: int) -> UnitCommand:
	commands_produced += 1
	var cmd := UnitCommand.new()
	cmd.tick = tick
	cmd.look_yaw = unit.look_yaw
	cmd.look_pitch = unit.look_pitch
	if unit.is_dead:
		_last_tick = -2
		return cmd
	if tick - _last_tick > 1:
		_restart(unit)
	_last_tick = tick
	if tick >= _next_retarget or target == null or target.is_dead or not is_instance_valid(target):
		_acquire_target(unit, tick)
	if target == null or not is_instance_valid(target):
		intent = Intent.NONE
		return cmd
	_perceive(unit, tick)
	if _distance > difficulty.sight_range:
		intent = Intent.NONE
		return cmd
	_decide(unit, tick)
	_act(unit, tick, cmd)
	return cmd


func _restart(unit: Unit) -> void:
	_yaw = unit.look_yaw
	_pitch = unit.look_pitch
	_history.clear()
	_history_ticks.clear()
	_solution_known = false
	_cycle = Cycle.WAIT
	_cycle_ticks = 0
	_pause_left = 0


# --- Perception --------------------------------------------------------------------------------------------

func _acquire_target(unit: Unit, tick: int) -> void:
	_next_retarget = tick + difficulty.retarget_ticks + (unit.unit_id & 7)
	if _forced_target != null and is_instance_valid(_forced_target) and not _forced_target.is_dead:
		target = _forced_target
		return
	var best: Unit = null
	var best_distance := INF
	var origin := unit.global_position
	if target != null and is_instance_valid(target) and not target.is_dead:
		best = target
		best_distance = origin.distance_to(target.seen().position)
	var parent := unit.get_parent()
	if parent != null:
		for node: Node in parent.get_children():
			var other := node as Unit
			if other == null or other == unit or other == target or other.is_dead or other.army_id == unit.army_id:
				continue
			var distance := origin.distance_to(other.seen().position)
			var margin := difficulty.target_switch_margin if best == target and best != null else 0.0
			if distance + margin < best_distance or (best != null and best != target and distance == best_distance and other.unit_id < best.unit_id):
				best = other
				best_distance = distance
	if best != target:
		target = best
		_history.clear()
		_history_ticks.clear()
		_solution_known = false
		_cycle = Cycle.WAIT


## Where the target was `reaction_ticks` ago and how fast it was going then.
func _perceive(unit: Unit, tick: int) -> void:
	var seen := target.seen()
	_history.append(seen.position)
	_history_ticks.append(tick)
	var keep := difficulty.reaction_ticks + difficulty.velocity_window_ticks + 2
	while _history.size() > keep:
		_history.remove_at(0)
		_history_ticks.remove_at(0)
	var last := _history.size() - 1
	var newest := maxi(0, last - difficulty.reaction_ticks)
	_observed = _history[newest]
	var oldest := maxi(0, newest - difficulty.velocity_window_ticks)
	var span := float(_history_ticks[newest] - _history_ticks[oldest])
	_velocity = (_history[newest] - _history[oldest]) / (span * Unit.TICK_DELTA) if span > 0.0 else Vector3.ZERO
	var off := _observed - unit.global_position
	_distance = Vector2(off.x, off.z).length()


# --- Decision ----------------------------------------------------------------------------------------------

func _decide(unit: Unit, tick: int) -> void:
	var cfg := difficulty
	var slot := unit.equipment.slot
	var wants_sword_hold := slot == Unit.WeaponSlot.SWORD
	var has_sword := unit.equipment.has_slot(Unit.WeaponSlot.SWORD)
	var has_ranged := unit.equipment.ranged_for(ranged_slot) != null
	var ammo_ok := unit.ranged.ammo_count(unit.equipment.ranged_for(ranged_slot).projectile.ammo_id) > 0 if has_ranged else false
	if unit.ranged.state == UnitRanged.State.SWAPPING:
		return
	var switch_ready := tick - _last_switch_tick >= cfg.switch_cooldown_ticks
	if wants_sword_hold:
		if has_ranged and ammo_ok and _distance >= cfg.switch_back_distance and switch_ready:
			intent = Intent.TO_RANGED
		else:
			intent = Intent.MELEE
		return
	# A bow or a crossbow in the hands.
	var dry := unit.ranged.ammo_left() <= 0 and not (unit.equipment.active_ranged().is_crossbow() and unit.ranged.loaded)
	if _distance < cfg.pressed_distance or dry:
		if has_sword and switch_ready and unit.ranged.state != UnitRanged.State.DRAWING:
			intent = Intent.TO_SWORD
			return
		intent = Intent.RETREAT
		return
	if _distance < cfg.min_distance:
		intent = Intent.RETREAT
		return
	if _distance > cfg.max_distance:
		intent = Intent.APPROACH
		return
	intent = Intent.SHOOT


# --- Action ------------------------------------------------------------------------------------------------

func _act(unit: Unit, tick: int, cmd: UnitCommand) -> void:
	var cfg := difficulty
	match intent:
		Intent.TO_SWORD, Intent.TO_RANGED:
			_last_switch_tick = tick
			cmd.select_weapon = Unit.WeaponSlot.SWORD if intent == Intent.TO_SWORD else ranged_slot
			_abort_cycle()
			_turn_towards(unit, cmd, _bearing_to(unit, _observed), 0.0)
			return
		Intent.MELEE:
			_act_melee(unit, tick, cmd)
			return
	var data := unit.equipment.active_ranged()
	if data == null:
		_turn_towards(unit, cmd, _bearing_to(unit, _observed), 0.0)
		return
	var direction := _bearing_to(unit, _observed)
	match intent:
		Intent.RETREAT:
			_abort_cycle_if_idle(unit, cmd)
			cmd.move = Vector2(0.0, -cfg.retreat_speed)
			cmd.run = cfg.retreat_speed > cfg.retreat_run_above
			_turn_towards(unit, cmd, direction, 0.0)
		Intent.APPROACH:
			_abort_cycle_if_idle(unit, cmd)
			cmd.move = Vector2(0.0, 1.0)
			cmd.run = true
			_turn_towards(unit, cmd, direction, 0.0)
		_:
			_shoot(unit, tick, cmd, data)


func _shoot(unit: Unit, tick: int, cmd: UnitCommand, data: RangedWeaponData) -> void:
	var cfg := difficulty
	var ranged := unit.ranged
	# Where to aim: lead the target, add the sights' pitch back out (the unit adds it itself), add the error of this shot.
	# The solution is worked out every `solution_interval_ticks` (staggered by the unit number), not every tick.
	if not _solution_known or (tick + unit.unit_id) % difficulty.solution_interval_ticks == 0:
		var speed := data.speed_at(cfg.release_tension if not data.is_crossbow() else 1.0)
		var k := data.projectile.drag_k(ProjectileSystem.rules.air_density)
		var muzzle := ranged.muzzle_point(data, _yaw, _pitch)
		var chest := _observed + Vector3(0.0, cfg.aim_height, 0.0)
		var solution := Ballistics.lead_solution(muzzle, chest, _velocity, speed, k, ProjectileSystem.rules.gravity, cfg.lead_factor)
		_wanted_yaw = solution.x
		_wanted_pitch = solution.y - ranged.zeroing_pitch(data, speed)
		_solution_known = true
	if _cycle == Cycle.WAIT or _cycle == Cycle.PAUSE:
		_error = Vector2.ZERO
	var yaw_goal := _wanted_yaw + _error.x
	var pitch_goal := _wanted_pitch + _error.y
	_turn_to(cmd, yaw_goal, pitch_goal)
	cmd.block = _distance >= cfg.aim_min_distance and ranged.state != UnitRanged.State.RELOADING
	var aimed := absf(wrapf(yaw_goal - _yaw, -PI, PI)) <= deg_to_rad(cfg.aim_tolerance_degrees) \
			and absf(pitch_goal - _pitch) <= deg_to_rad(cfg.aim_tolerance_degrees * cfg.aim_pitch_tolerance_scale)
	cmd.move = Vector2.ZERO
	_cycle_ticks += 1
	match _cycle:
		Cycle.PAUSE:
			_pause_left -= 1
			if _pause_left <= 0:
				_cycle = Cycle.WAIT
				_cycle_ticks = 0
		Cycle.WAIT:
			var ready: bool = (ranged.state == UnitRanged.State.READY and (not data.is_crossbow() or ranged.loaded))
			if ready and _cycle_ticks >= 1:
				_error = _draw_error()
				shot_errors.append(_error)
				_cycle = Cycle.AIMING
				_cycle_ticks = 0
		Cycle.AIMING:
			if ranged.state != UnitRanged.State.READY:
				_cycle = Cycle.WAIT
			elif aimed:
				cmd.attack_pressed = true
				_cycle = Cycle.DRAWING
				_cycle_ticks = 0
				_hold_at_full = 0
				_extra_hold = _rng.randi_range(0, maxi(0, cfg.extra_hold_max_ticks))
				if data.is_crossbow():
					cmd.attack_released = true
					_start_pause()
		Cycle.DRAWING:
			if ranged.state == UnitRanged.State.READY or ranged.state == UnitRanged.State.NONE:
				_start_pause() # the draw was let down by something (a stagger, a dodge)
			else:
				if ranged.tension >= cfg.release_tension - 0.0001:
					_hold_at_full += 1
					if _hold_at_full > _extra_hold:
						cmd.attack_released = true
						_start_pause()


func _start_pause() -> void:
	_cycle = Cycle.PAUSE
	_pause_left = _rng.randi_range(difficulty.pause_min_ticks, maxi(difficulty.pause_min_ticks, difficulty.pause_max_ticks))
	_cycle_ticks = 0


func _abort_cycle() -> void:
	_cycle = Cycle.WAIT
	_cycle_ticks = 0


## While backing off or walking in, a draw already started is let go (a release shorter than the minimum shoots nothing).
func _abort_cycle_if_idle(unit: Unit, cmd: UnitCommand) -> void:
	if _cycle == Cycle.DRAWING and unit.ranged.state != UnitRanged.State.READY:
		cmd.attack_released = true # the string is let go now, not held until the arms give out
		_cycle = Cycle.PAUSE
		_pause_left = difficulty.abort_pause_ticks
	elif _cycle == Cycle.AIMING:
		_cycle = Cycle.WAIT


## A normally distributed error, cut at 2.5 deviations: the sum of a few uniform draws, then clamped (seeded).
func _draw_error() -> Vector2:
	var sigma := deg_to_rad(difficulty.dispersion_degrees)
	var limit := 2.5 * sigma
	return Vector2(clampf(_gauss() * sigma, -limit, limit), clampf(_gauss() * sigma, -limit, limit))


func _gauss() -> float:
	var sum := 0.0
	for i: int in 12:
		sum += _rng.randf()
	return sum - 6.0


func _bearing_to(unit: Unit, point: Vector3) -> float:
	var off := point - unit.global_position
	return atan2(-off.x, -off.z)


func _turn_towards(_unit_in: Unit, cmd: UnitCommand, yaw_goal: float, pitch_goal: float) -> void:
	_turn_to(cmd, yaw_goal, pitch_goal)


func _turn_to(cmd: UnitCommand, yaw_goal: float, pitch_goal: float) -> void:
	var rate := deg_to_rad(difficulty.aim_turn_speed_degrees) * Unit.TICK_DELTA
	_yaw = wrapf(_yaw + clampf(wrapf(yaw_goal - _yaw, -PI, PI), -rate, rate), -PI, PI)
	_pitch = _pitch + clampf(pitch_goal - _pitch, -rate, rate)
	cmd.look_yaw = _yaw
	cmd.look_pitch = _pitch


func _act_melee(unit: Unit, tick: int, cmd: UnitCommand) -> void:
	var cfg := difficulty
	_turn_to(cmd, _bearing_to(unit, _observed), 0.0)
	if _distance > cfg.melee_distance:
		cmd.move = Vector2(0.0, 1.0)
		cmd.run = true
	elif tick >= _next_melee:
		_next_melee = tick + cfg.melee_attack_interval_ticks
		cmd.attack_pressed = true
	elif unit.combat.state == Unit.CombatState.ACTIVE or unit.combat.state == Unit.CombatState.WINDUP:
		cmd.attack_released = true
	cmd.block = _distance <= cfg.melee_guard_distance and not (unit.combat.state == Unit.CombatState.WINDUP or unit.combat.state == Unit.CombatState.ACTIVE)
