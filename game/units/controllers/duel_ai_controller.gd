class_name DuelAIController
extends UnitController
## Simple duel opponent: fights with a sword and a shield like a (beatable) human would.
## One UnitCommand per tick, exactly like a player; nothing but what a player sees is read.
##
##   perception (DuelPerception)  ->  decision (DuelDecision)  ->  action (DuelAction)
##
## Balance lives in a DuelAIDifficulty resource (game/data/ai/duel_ai_*.tres). All randomness
## comes from one seeded RandomNumberGenerator: the same seed and the same inputs give the same
## fight, tick for tick.
##
## The target is the nearest living unit of another army among the siblings of the unit, or the
## unit given to set_target(). Positions of other units are read from their snapshot (`Unit.seen()`)
## and ties between equally distant targets go to the lowest `unit_id`: the choice never depends on the
## order of the units in the scene tree or in the physics loop.

const DEFAULT_DIFFICULTY: String = "res://game/data/ai/duel_ai_normal.tres"

signal intent_changed(intent: int)

@export var difficulty: DuelAIDifficulty
## 0 = derived from the unit id (the same unit id always gets the same fighter).
@export var rng_seed: int = 0

var perception: DuelPerception = DuelPerception.new()
var decision: DuelDecision = DuelDecision.new()
var action: DuelAction = DuelAction.new()
var target: Unit
var commands_produced: int = 0

## Cost of produce() alone, accumulated while Unit.profiling is on (benches).
static var profile_usec: int = 0

var _unit: Unit
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _forced_target: Unit
var _last_tick: int = -2
var _next_retarget: int = 0
var _last_intent: int = DuelDecision.Intent.NONE
var _seeded: bool = false
var _near_arrows: PackedInt32Array = PackedInt32Array()
var _arrow_since: int = -1
var _arrow_last: int = -1
var _arrow_covers: bool = false
var _guard_up: bool = false
var _bind: DuelBind = DuelBind.new()


func on_attached(unit: Unit) -> void:
	_unit = unit
	if difficulty == null:
		difficulty = load(DEFAULT_DIFFICULTY) as DuelAIDifficulty
	if not _seeded: # swapping controllers (F8) must not rewind the generator
		reseed(rng_seed)
	perception.apply_difficulty(difficulty)
	perception.set_delay(difficulty.reaction_ticks)
	decision.setup(unit, difficulty, _rng, perception)
	action.setup(difficulty, unit.look_yaw)
	if not unit.hit_landed.is_connected(decision.note_hit_landed):
		unit.hit_landed.connect(decision.note_hit_landed)
	_last_tick = -2


func on_detached(unit: Unit) -> void:
	if unit.hit_landed.is_connected(decision.note_hit_landed):
		unit.hit_landed.disconnect(decision.note_hit_landed)
	_unit = null


## Restarts the random generator. Call before the first tick of a fight.
func reseed(new_seed: int = 0) -> void:
	rng_seed = new_seed
	_seeded = true
	var effective := new_seed
	if effective == 0 and _unit != null:
		effective = hash(Vector2i(_unit.unit_id, 0x5EED))
	_rng.seed = effective


func set_target(unit: Unit) -> void:
	_forced_target = unit
	target = unit


func set_difficulty(new_difficulty: DuelAIDifficulty) -> void:
	difficulty = new_difficulty
	if _unit != null:
		perception.apply_difficulty(difficulty)
		perception.set_delay(difficulty.reaction_ticks)
		decision.apply_difficulty(difficulty)
		action.cfg = difficulty


func produce(unit: Unit, tick: int) -> UnitCommand:
	if Unit.profiling:
		var started := Time.get_ticks_usec()
		var profiled := _produce(unit, tick)
		profile_usec += Time.get_ticks_usec() - started
		return profiled
	return _produce(unit, tick)


func _produce(unit: Unit, tick: int) -> UnitCommand:
	commands_produced += 1
	if unit.is_dead:
		return action.idle_command(tick, unit.look_yaw)
	if tick - _last_tick > 1:
		_restart(unit, tick) # first tick, or back after a death or a controller swap
	_last_tick = tick
	if tick >= _next_retarget or target == null or target.is_dead:
		_acquire_target(unit, tick)
	if target == null or not is_instance_valid(target):
		decision.intent = DuelDecision.Intent.NONE
		return action.idle_command(tick, unit.look_yaw)
	perception.update(unit, target, tick)
	if perception.distance > difficulty.sight_range:
		decision.intent = DuelDecision.Intent.NONE
		return action.idle_command(tick, unit.look_yaw)
	if unit.combat.state == Unit.CombatState.BOUND:
		# In a bind the AI feels the iron and chooses (DuelBind); nothing else of the duel runs meanwhile.
		var bound := action.idle_command(tick, unit.look_yaw)
		bound.bind_choice = _bind.choose(unit, _rng, difficulty)
		return bound
	var shooter: bool = target.seen().weapon_slot != Unit.WeaponSlot.SWORD
	var closing_in: bool = shooter and perception.distance > difficulty.close_in_distance
	var cmd: UnitCommand
	if closing_in:
		cmd = _close_in_command(unit, tick)
	else:
		decision.update(tick)
		if decision.intent != _last_intent:
			_last_intent = decision.intent
			intent_changed.emit(_last_intent)
		cmd = action.build(tick, unit, perception, decision)
	_cover_from_arrows(unit, tick, cmd)
	return cmd


## Against somebody who shoots: run at it (the normal duel starts when it is within reach), the shield up when a
## volley is on its way.
func _close_in_command(unit: Unit, tick: int) -> UnitCommand:
	var cmd := action.idle_command(tick, unit.look_yaw)
	var rate := deg_to_rad(difficulty.turn_speed_degrees) * Unit.TICK_DELTA
	action.yaw = wrapf(action.yaw + clampf(perception.bearing, -rate, rate), -PI, PI)
	cmd.look_yaw = action.yaw
	cmd.move = Vector2(0.0, 1.0) if absf(perception.bearing) < deg_to_rad(difficulty.no_advance_bearing_degrees) else Vector2.ZERO
	cmd.run = true
	var tired: bool = unit.stamina.value < unit.stamina.max_value * difficulty.close_in_sprint_stamina_ratio
	cmd.sprint = perception.distance > difficulty.close_in_sprint_distance and not tired and not _guard_up
	return cmd


## Raises the shield (the aim of a duel, `block`) while an enemy projectile is coming at the chest from the front. The
## projectiles are the ones of the end of the previous round (ProjectileSystem.seen_*), the same for every unit whatever
## the order they are processed in. A delay (reaction), a chance drawn once per volley, and a hold after the last arrow.
func _cover_from_arrows(unit: Unit, tick: int, cmd: UnitCommand) -> void:
	var threatened := _arrow_incoming(unit)
	if threatened:
		if _arrow_since < 0 or tick - _arrow_last > difficulty.arrow_volley_gap_ticks:
			_arrow_since = tick # a new volley
			_arrow_covers = _rng.randf() < difficulty.arrow_guard_chance
		_arrow_last = tick
	if _arrow_since >= 0 and _arrow_covers and tick >= _arrow_since + difficulty.arrow_reaction_ticks \
			and tick <= _arrow_last + difficulty.arrow_guard_hold_ticks:
		var state := unit.combat.state
		if state != Unit.CombatState.WINDUP and state != Unit.CombatState.ACTIVE and not cmd.attack_pressed:
			cmd.block = true
			_guard_up = true
			return
	_guard_up = false


func _arrow_incoming(unit: Unit) -> bool:
	if ProjectileSystem.seen_positions.is_empty():
		return false
	var chest: Vector3 = unit.global_position + Vector3(0.0, ProjectileSystem.rules.chest_height, 0.0)
	ProjectileSystem.seen_near(chest, _near_arrows)
	if _near_arrows.is_empty():
		return false
	var facing := Vector2(-sin(unit.look_yaw), -cos(unit.look_yaw))
	var cos_arc: float = cos(deg_to_rad(difficulty.arrow_front_arc_degrees))
	var horizon: float = float(mini(difficulty.arrow_horizon_ticks, ProjectileSystem.rules.seen_horizon_ticks)) * Unit.TICK_DELTA
	var gravity: float = ProjectileSystem.rules.gravity
	var radius_squared: float = difficulty.arrow_threat_radius * difficulty.arrow_threat_radius
	for i: int in _near_arrows:
		if ProjectileSystem.seen_armies[i] == unit.army_id:
			continue
		var velocity: Vector3 = ProjectileSystem.seen_velocities[i]
		var speed_squared: float = velocity.length_squared()
		if speed_squared < 1.0:
			continue
		var position: Vector3 = ProjectileSystem.seen_positions[i]
		var t: float = (chest - position).dot(velocity) / speed_squared
		if t <= 0.0 or t > horizon:
			continue
		var closest: Vector3 = position + velocity * t + Vector3(0.0, -0.5 * gravity * t * t, 0.0)
		if closest.distance_squared_to(chest) > radius_squared:
			continue
		var from_flat := Vector2(-velocity.x, -velocity.z)
		if from_flat.length_squared() > 0.0001 and from_flat.normalized().dot(facing) < cos_arc:
			continue
		return true
	return false


func _restart(unit: Unit, tick: int) -> void:
	perception.set_delay(difficulty.reaction_ticks + _rng.randi_range(-difficulty.reaction_jitter_ticks, difficulty.reaction_jitter_ticks))
	_forget_target_history(tick)
	action.yaw = unit.look_yaw
	_next_retarget = tick


## A new fight (first tick, respawn, controller swap, new target): nothing seen so far, no plan, and
## no attack before the reaction time has passed (the opponent has not been looked at yet).
func _forget_target_history(tick: int) -> void:
	perception.clear_history()
	decision.reset_state(tick)
	decision.hold_attacks_until(tick + perception.delay)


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
			# A new target must be clearly closer than the current one (no flip-flop between two).
			var margin := difficulty.target_switch_margin if best == target and best != null else 0.0
			if distance + margin < best_distance or (best != null and best != target and distance == best_distance and other.unit_id < best.unit_id):
				best = other
				best_distance = distance
	if best != target:
		target = best
		_forget_target_history(tick)


func intent_name() -> String:
	return DuelDecision.INTENT_NAMES[decision.intent]


## One line for the debug HUD.
func debug_text() -> String:
	if difficulty == null:
		return "AI"
	return "AI %s  %s  (react %d)" % [difficulty.display_name, decision.debug_text(), perception.delay]
