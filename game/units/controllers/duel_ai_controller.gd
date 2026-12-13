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
	decision.update(tick)
	if decision.intent != _last_intent:
		_last_intent = decision.intent
		intent_changed.emit(_last_intent)
	return action.build(tick, unit, perception, decision)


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
