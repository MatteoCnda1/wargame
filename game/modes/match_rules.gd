class_name MatchRules
extends Node
## The rules of a match that do not depend on its mode (docs/TECH.md 5.12): it watches the soldiers it is given, keeps
## the account of the dead, the kills and the Favor tiers per army, and says when the match is over, once, with
## `match_ended(result)`. It is a node of the match layer: it lives beside the units, not in `Unit` nor in the combat
## resolver, and it never writes to a unit: it only listens to the signals `died` and `favor_tier_reached`.
##
## The match ends when (checked at the end of each tick, after the combat resolver, so a death and its consequence
## belong to the same tick):
##   - no army has a soldier left (a draw), or one army only (it wins): the last army standing;
##   - the army of the local player has no soldier left (a defeat), if the mode says so: GDD 3, the player first takes
##     another soldier, so this means the whole army is gone;
##   - the time limit is reached (the army with most soldiers left wins, equal numbers are a draw);
##   - or `force_end` is called (a test, a mode that has its own rule).
## Time is counted in simulation ticks, never in frames or in real time: the same setup ends at the same tick.

signal match_ended(result: MatchResult)
## An army has no soldier left.
signal army_eliminated(army_id: int)
## A soldier fell (before the end is checked): `killer_army_id` is -1 when it is not known (an arrow whose archer is gone).
signal soldier_died(unit: Unit, killer_army_id: int)
## The number of soldiers alive changed: `alive` maps `army_id` to the count.
signal counts_changed(alive: Dictionary)
## A second of simulation went by (60 ticks), for the clock of the HUD.
signal second_elapsed(seconds: int)

var setup: MatchSetup
var mode: ModeData
var elapsed_ticks: int = 0
var ended: bool = false
var result: MatchResult

var _units: Array[Unit] = []
var _army_ids: Array[int] = []
var _initial: Dictionary = {}
var _deaths: Dictionary = {}
var _kills: Dictionary = {}
var _friendly_kills: Dictionary = {}
var _best_tier: Dictionary = {}
var _tier_events: Dictionary = {}
var _eliminated: Dictionary = {}
var _tiers: Array[Dictionary] = []
var _player_kills: int = 0
var _player_losses: int = 0
var _takeovers: int = 0
var _player_best_tier: int = 0
var _player_favor_peak: float = 0.0
var _dirty: bool = true


func _ready() -> void:
	# After the units (0) and the combat resolver (1 000 000) of the same physics frame.
	process_physics_priority = 2000000


## Starts watching: the setup (who is the local player, how long the match lasts), the mode (what ends it) and the
## soldiers. Call once, before the first tick.
func begin(match_setup: MatchSetup, mode_data: ModeData, soldiers: Array[Unit]) -> void:
	setup = match_setup
	mode = mode_data
	for entry: ArmySetup in setup.armies:
		_army_ids.append(entry.army_id)
		_initial[entry.army_id] = 0
		_deaths[entry.army_id] = 0
		_kills[entry.army_id] = 0
		_friendly_kills[entry.army_id] = 0
		_best_tier[entry.army_id] = 0
		_tier_events[entry.army_id] = 0
	for soldier: Unit in soldiers:
		watch(soldier)
	counts_changed.emit(alive_by_army())


## Adds one soldier to the account (a reinforcement, later a respawn).
func watch(unit: Unit) -> void:
	if _units.has(unit):
		return
	_units.append(unit)
	_initial[unit.army_id] = int(_initial.get(unit.army_id, 0)) + 1
	for key: Dictionary in [_deaths, _kills, _friendly_kills, _best_tier, _tier_events]:
		if not key.has(unit.army_id):
			key[unit.army_id] = 0
	if not _army_ids.has(unit.army_id):
		_army_ids.append(unit.army_id)
	unit.died.connect(_on_died.bind(unit))
	unit.favor_tier_reached.connect(_on_tier.bind(unit))
	_dirty = true


## The player took another soldier after his own fell (counted for the end screen).
func note_takeover() -> void:
	_takeovers += 1


## Ends the match now with this winner (-1 for a draw). A test, a mode with its own rule.
func force_end(winner_army_id: int = -1) -> void:
	if ended:
		return
	_finish(MatchResult.Reason.FORCED, winner_army_id)


func alive_count(army_id: int) -> int:
	var count: int = 0
	for unit: Unit in _units:
		if is_instance_valid(unit) and unit.army_id == army_id and not unit.is_dead:
			count += 1
	return count


func alive_by_army() -> Dictionary:
	var alive: Dictionary = {}
	for army_id: int in _army_ids:
		alive[army_id] = 0
	for unit: Unit in _units:
		if is_instance_valid(unit) and not unit.is_dead:
			alive[unit.army_id] = int(alive.get(unit.army_id, 0)) + 1
	return alive


func _physics_process(_delta: float) -> void:
	if ended or setup == null:
		return
	elapsed_ticks += 1
	if elapsed_ticks % Unit.TICK_RATE == 0:
		second_elapsed.emit(elapsed_ticks / Unit.TICK_RATE)
	var limit: int = setup.duration_ticks()
	if _dirty or (limit > 0 and elapsed_ticks >= limit):
		_dirty = false
		_evaluate(limit)


func _evaluate(limit: int) -> void:
	var alive := alive_by_army()
	counts_changed.emit(alive)
	var standing: Array[int] = []
	for army_id: int in _army_ids:
		var count: int = int(alive.get(army_id, 0))
		if count > 0:
			standing.append(army_id)
		elif not _eliminated.has(army_id) and int(_initial.get(army_id, 0)) > 0:
			_eliminated[army_id] = true
			army_eliminated.emit(army_id)
	if standing.is_empty():
		_finish(MatchResult.Reason.LAST_ARMY, -1)
		return
	# The local player is read from the setup (`local_player_id`): fine for one machine. For a network game the host decides
	# the end for everybody from the armies alone, and the statistics are kept per `player_id` (TECH 5.12, phase 10).
	var local := setup.local_army()
	if local != null and mode.ends_when_player_army_dies and not standing.has(local.army_id):
		_finish(MatchResult.Reason.PLAYER_ARMY_DEAD, standing[0] if standing.size() == 1 else -1)
		return
	if standing.size() == 1:
		_finish(MatchResult.Reason.LAST_ARMY, standing[0])
		return
	if limit > 0 and elapsed_ticks >= limit:
		var best: int = -1
		var best_count: int = -1
		var tied: bool = false
		for army_id: int in standing:
			var count: int = int(alive.get(army_id, 0))
			if count > best_count:
				best = army_id
				best_count = count
				tied = false
			elif count == best_count:
				tied = true
		_finish(MatchResult.Reason.TIME_UP, -1 if tied else best)


func _finish(reason: MatchResult.Reason, winner: int) -> void:
	if ended:
		return
	ended = true
	var built := MatchResult.new()
	built.reason = reason
	built.winner_army_id = winner
	built.mode_id = setup.mode_id
	built.map_id = setup.map_id
	built.rng_seed = setup.rng_seed
	built.local_player_id = setup.local_player_id
	built.duration_ticks = elapsed_ticks
	var local := setup.local_army()
	built.local_army_id = local.army_id if local != null else -1
	if local == null:
		built.outcome = MatchResult.Outcome.WATCHED
	elif reason == MatchResult.Reason.PLAYER_ARMY_DEAD:
		built.outcome = MatchResult.Outcome.DEFEAT # with three armies left standing there is no winner, and still a defeat
	elif winner < 0:
		built.outcome = MatchResult.Outcome.DRAW
	elif winner == local.army_id:
		built.outcome = MatchResult.Outcome.VICTORY
	else:
		built.outcome = MatchResult.Outcome.DEFEAT
	var alive := alive_by_army()
	for army_id: int in _army_ids:
		built.armies.append({
			"army_id": army_id, "initial": int(_initial.get(army_id, 0)), "survivors": int(alive.get(army_id, 0)),
			"deaths": int(_deaths.get(army_id, 0)), "kills": int(_kills.get(army_id, 0)),
			"friendly_kills": int(_friendly_kills.get(army_id, 0)), "best_tier": int(_best_tier.get(army_id, 0)),
			"tier_events": int(_tier_events.get(army_id, 0)),
		})
	built.player = {
		"kills": _player_kills, "soldiers_lost": _player_losses, "takeovers": _takeovers,
		"best_tier": _player_best_tier, "favor_peak": snappedf(_player_favor_peak, 0.01),
	}
	built.favor_tiers = _tiers.duplicate(true)
	result = built
	match_ended.emit(built)


func _on_died(info: HitInfo, unit: Unit) -> void:
	_dirty = true
	_deaths[unit.army_id] = int(_deaths.get(unit.army_id, 0)) + 1
	if unit.player_id > 0 and unit.player_id == setup.local_player_id:
		_player_losses += 1
	var killer_army: int = -1
	if info != null:
		var killer: Unit = info.attacker if is_instance_valid(info.attacker) else null
		if killer != null:
			killer_army = killer.army_id
			if info.friendly or killer.army_id == unit.army_id:
				_friendly_kills[killer.army_id] = int(_friendly_kills.get(killer.army_id, 0)) + 1
			else:
				_kills[killer.army_id] = int(_kills.get(killer.army_id, 0)) + 1
				if killer.player_id > 0 and killer.player_id == setup.local_player_id:
					_player_kills += 1
	soldier_died.emit(unit, killer_army)


func _on_tier(tier: int, value: float, unit: Unit) -> void:
	_tiers.append({"tick": elapsed_ticks, "unit_id": unit.unit_id, "army_id": unit.army_id, "player_id": unit.player_id, "tier": tier, "value": snappedf(value, 0.01)})
	_best_tier[unit.army_id] = maxi(int(_best_tier.get(unit.army_id, 0)), tier)
	_tier_events[unit.army_id] = int(_tier_events.get(unit.army_id, 0)) + 1
	if unit.player_id > 0 and unit.player_id == setup.local_player_id:
		_player_best_tier = maxi(_player_best_tier, tier)
		_player_favor_peak = maxf(_player_favor_peak, value)
