class_name UnitFavor
extends RefCounted
## The Favor of the crowd of one fighter, player or bot alike (GDD 6, 14: the AI armies earn it too). Docs: TECH 5.7.
##
## Simulation only: it reads the combat signals of its unit and the numbers of FavorRules (game/data/combat/
## favor_rules.tres), keeps its own state, and tells the outside through three Unit signals (`favor_changed`,
## `favor_tier_reached`, nothing else). Nothing here changes how a fight goes, so it cannot move the determinism
## trace. No randomness.
##
## Cost: everything is worked out when something happens (a blow dealt or taken, a parry, an arrow, a death).
## The only thing that runs on a clock is `tick()`, called by the unit every tick: it is one integer comparison
## until the next sample (about every half second while engaged, every two seconds otherwise), and a sample
## looks at this unit only (plus one list of the units, once per 20 s, for a fighter that has been idle).
##
## Tiers: a tier is reached once, the first time the Favor gets to its threshold, and stays reached whatever
## happens afterwards (a high-water mark: `tier`). Losing Favor never takes a tier, a chest or a sponsor gift
## back, and climbing back over a threshold already reached fires nothing: the loss shows in how far away the
## next tier is. Reasons: no tier can be farmed by going up and down around its threshold, and a chest handed
## out cannot be withdrawn.
##
## The clock is the global tick (CombatResolver.tick): the same number in every unit, and the one HitInfo carries.
## A game that restarts the clock (CombatResolver.new_game) clears what depended on it (windows, parries), not
## the Favor.
##
## Serialisation: to_dict() / from_dict(), plain numbers, arrays and dictionaries (var_to_bytes-ready), for the
## day the server sends Favor to the clients. The journal is not part of it (debug only).

enum Reason {
	KILL, KILL_GEAR, HEAD_SHOT, RIPOSTE, STREAK, OUTNUMBERED, LOW_HEALTH, LONG_FIGHT, COMMANDER_KILL,
	FLEE, AWAY, FINISH_DOWNED, FRIENDLY_HIT, FRIENDLY_KILL,
}
const REASON_NAMES: PackedStringArray = [
	"kill", "kill_gear", "head_shot", "riposte", "streak", "outnumbered", "low_health", "long_fight", "commander_kill",
	"flee", "away", "finish_downed", "friendly_hit", "friendly_kill",
]
## What a cap limits: everything earned, head shots, the long fight, what friendly fire costs.
enum Group { ALL, HEAD, LONG, FRIENDLY }

const RULES_PATH: String = "res://game/data/combat/favor_rules.tres"
const SERIAL_VERSION: int = 2
## Most records kept per table before the old ones are swept.
const _TABLE_LIMIT: int = 32
## Kind of a `_cooldowns` entry: 0 head shot, 1 long fight (see _cooldown_key).
const _LONG_KIND: int = 1
# Fields of an engagement record.
const _E_START: int = 0
const _E_LAST: int = 1
const _E_DEALT_BLOWS: int = 2
const _E_TAKEN_BLOWS: int = 3
const _E_DEALT_HEALTH: int = 4
const _E_TAKEN_HEALTH: int = 5
const _E_AWARDS: int = 6
const _E_NEXT_AWARD: int = 7
const _E_SIZE: int = 8

var unit: Unit
var rules: FavorRules

## Total Favor (never below 0), the dishonour counter (separate: it only grows, the sponsors will read it),
## and the number of tiers reached.
var value: float = 0.0
var dishonor: float = 0.0
var tier: int = 0
## The last gains and losses, newest last: [tick, reason, requested, applied, total]. Debug and tuning.
var journal: Array[Array] = []

var _clock_epoch: int = -1
var _died_tick: int = -1
## Last tick of any fight of this unit (blow, arrow loosed or received); -1 until the first one.
var _last_combat_tick: int = -1
var _next_sample: int = 0
var _next_away_penalty: int = 0
# Melee engagement: the last exchange of blows and with whom, the flight being watched.
var _exchange_tick: int = -1
var _opponent_id: int = -1
var _opponent: Unit
var _flee_prev: Vector3 = Vector3.ZERO
var _flee_prev_valid: bool = false
var _flee_samples: int = 0
var _flee_travel: float = 0.0
var _flee_cooldown_until: int = 0
## Whether a shooting weapon was in hand at the last melee exchange (then backing off is tactics, not flight).
var _exchange_ranged: bool = false
## A kill whose low-health bonus waits for the end of its round (-1: none): see _settle_low_health.
var _low_tick: int = -1
## Opponent unit_id -> tick of the last blow of his that this unit parried.
var _parries: Dictionary = {}
## Victim unit_id -> tick of the kill that paid.
var _kill_ticks: Dictionary = {}
## Target and kind (see _cooldown_key) -> tick of the last reward.
var _cooldowns: Dictionary = {}
var _streak_ids: PackedInt32Array = PackedInt32Array()
var _streak_ticks: PackedInt32Array = PackedInt32Array()
## Opponent unit_id -> engagement record (_E_*).
var _engagements: Dictionary = {}
## Group -> [window start, amount in the window].
var _caps: Dictionary = {}


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	if rules == null:
		rules = load(RULES_PATH) as FavorRules
	_clock_epoch = CombatResolver.game_epoch
	_next_sample = CombatResolver.tick + rules.away_sample_ticks + unit.unit_id % maxi(1, rules.away_sample_ticks)
	unit.hit_landed.connect(_on_hit_landed)
	unit.hit_received.connect(_on_hit_received)
	unit.blocked.connect(_on_blocked)
	unit.projectile_landed.connect(_on_projectile_landed)
	unit.projectile_loosed.connect(_on_projectile_loosed)
	unit.died.connect(_on_died)


## The total and where it stands against the tiers, for the HUD: "12.0 (tier 0/8, next at 25)".
func next_threshold() -> float:
	return rules.tier_thresholds[tier] if tier < rules.tier_thresholds.size() else -1.0


static func reason_name(reason: int) -> String:
	return REASON_NAMES[reason] if reason >= 0 and reason < REASON_NAMES.size() else "?"


## One line of the journal for a log or the overlay.
static func describe(entry: Array) -> String:
	return "t%d %s %+.1f (%.1f)" % [entry[0], reason_name(entry[1]), entry[3], entry[4]]


# --- The clock --------------------------------------------------------------------------------------------

## Called by the unit once per tick while it is alive. Nothing happens until the next sample.
func tick() -> void:
	var now := CombatResolver.tick
	if _clock_epoch != CombatResolver.game_epoch:
		_restart_clock(now)
	if _low_tick >= 0 and now > _low_tick:
		_settle_low_health()
	if now < _next_sample:
		return
	_sample(now)


func _sample(now: int) -> void:
	if _exchange_tick >= 0 and now - _exchange_tick <= rules.engaged_ticks:
		_next_sample = now + rules.flee_sample_ticks
		_sample_flee(now)
		return
	_flee_forget()
	_next_sample = now + rules.away_sample_ticks
	_sample_away(now)


## Engaged and moving away on purpose, sample after sample: a flight (once per `flee_cooldown_ticks`).
## Not a flight: a fighter that brought out a bow (it steps back to shoot), one that is attacking, dodging,
## staggered or pushed (no movement of its own), an opponent that is dead.
func _sample_flee(now: int) -> void:
	var opponent := _opponent_unit()
	if opponent == null or opponent.is_dead or _exchange_ranged:
		_flee_forget()
		return
	var here := unit.global_position
	if not _flee_prev_valid:
		var gap := here - opponent.seen().position
		if gap.length_squared() > rules.flee_start_max_distance * rules.flee_start_max_distance:
			return # too far from him to be running from him: not watched

	if _flee_prev_valid:
		var step := here - _flee_prev
		step.y = 0.0
		var from_opponent := _flee_prev - opponent.seen().position
		from_opponent.y = 0.0
		var length := step.length()
		var away := false
		if length >= rules.flee_min_step and from_opponent.length_squared() > 0.0001 and _moving_on_purpose():
			away = step.dot(from_opponent.normalized()) >= length * rules.flee_min_alignment
		if away:
			_flee_samples += 1
			_flee_travel += length
		else:
			_flee_samples = 0
			_flee_travel = 0.0
		if _flee_samples >= rules.flee_samples_needed and _flee_travel >= rules.flee_distance and now >= _flee_cooldown_until:
			_apply(Reason.FLEE, rules.flee, now)
			_flee_cooldown_until = now + rules.flee_cooldown_ticks
			_flee_samples = 0
			_flee_travel = 0.0
	_flee_prev = here
	_flee_prev_valid = true


func _moving_on_purpose() -> bool:
	if unit.last_command.move.length_squared() <= 0.25:
		return false
	var state := unit.combat.state
	return state == Unit.CombatState.IDLE or state == Unit.CombatState.BLOCKING


## A fighter that has fought, then spent `away_after_ticks` with no blow and no arrow and no enemy near.
## Charged again every `away_period_ticks` while it lasts. Never before the first fight.
func _sample_away(now: int) -> void:
	if _last_combat_tick < 0 or now - _last_combat_tick < rules.away_after_ticks or now < _next_away_penalty:
		return
	var last_blow := CombatResolver.last_blow_tick
	if last_blow < 0 or now - last_blow > rules.battle_idle_ticks:
		return # the whole battle is quiet: nobody is "away" from a fight that is not there
	var enemies := _enemies_near(rules.away_radius)
	if enemies == 0:
		return # no living enemy left
	if enemies == 2:
		_last_combat_tick = now # the fight is in sight: it counts as being in it
		return
	_apply(Reason.AWAY, rules.away, now)
	_next_away_penalty = now + rules.away_period_ticks


func _restart_clock(now: int) -> void:
	_clock_epoch = CombatResolver.game_epoch
	_died_tick = -1
	_last_combat_tick = -1
	_exchange_tick = -1
	_opponent_id = -1
	_opponent = null
	_next_sample = now + rules.away_sample_ticks
	_next_away_penalty = 0
	_flee_cooldown_until = 0
	_low_tick = -1
	_flee_forget()
	_parries.clear()
	_kill_ticks.clear()
	_cooldowns.clear()
	_streak_ids = PackedInt32Array()
	_streak_ticks = PackedInt32Array()
	_engagements.clear()
	_caps.clear()


## The unit stood up again (training dummies, tests): what was in progress is forgotten, the Favor is kept.
func on_respawn() -> void:
	_died_tick = -1
	_last_combat_tick = -1
	_exchange_tick = -1
	_opponent_id = -1
	_opponent = null
	_next_away_penalty = 0
	_low_tick = -1
	_flee_forget()
	_parries.clear()
	_streak_ids = PackedInt32Array()
	_streak_ticks = PackedInt32Array()
	_engagements.clear()


func _flee_forget() -> void:
	_flee_prev_valid = false
	_flee_samples = 0
	_flee_travel = 0.0


# --- Events -----------------------------------------------------------------------------------------------

## This unit's blow landed (or was parried): an exchange, and possibly a kill.
func _on_hit_landed(info: HitInfo) -> void:
	var target := info.target
	if target == null or target == unit or not _counts(info.tick) or info.projectile:
		return
	if target.is_dead and not info.lethal:
		return # a corpse: nothing to earn, nothing to lose
	if info.friendly:
		_friendly(info)
		return
	_fight(info.tick)
	if info.blocked or info.damage_applied > 0.0:
		_exchange(target, info.tick, true, info.damage_applied)
	if info.lethal:
		_kill(info)


## A blow or an arrow reached this unit: it is in a fight, and a blow is an exchange with its author.
func _on_hit_received(info: HitInfo) -> void:
	if not _counts(info.tick):
		return
	if not info.friendly:
		_fight(info.tick)
	if info.lethal or info.projectile or info.friendly or info.attacker == null or not is_instance_valid(info.attacker):
		return
	_exchange(info.attacker, info.tick, false, info.damage_applied)


## This unit parried a blow: the start of a riposte (it earns nothing by itself).
func _on_blocked(info: HitInfo) -> void:
	if not _counts(info.tick):
		return
	if not info.friendly:
		_fight(info.tick)
	if info.projectile or info.friendly or info.block_broken or info.attacker == null or not is_instance_valid(info.attacker):
		return
	_parries[info.attacker.unit_id] = info.tick


## An arrow or bolt loosed by this unit reached a body.
func _on_projectile_landed(info: HitInfo) -> void:
	var target := info.target
	if target == null or target == unit or not _counts(info.tick):
		return # (an arrow falling back on its own shooter earns and costs nothing)
	if target.is_dead and not info.lethal:
		return
	if info.friendly:
		_friendly(info)
		return
	_fight(info.tick)
	if info.zone == Unit.Zone.HEAD and info.damage_applied > 0.0 and _cooldown_ready(target.unit_id, 0, info.tick, rules.head_shot_target_cooldown_ticks):
		if _apply(Reason.HEAD_SHOT, rules.head_shot, info.tick, Group.HEAD) != 0.0:
			_cooldowns[_cooldown_key(target.unit_id, 0)] = info.tick
	if info.lethal:
		_kill(info)


func _on_projectile_loosed(_shot_index: int, _tension: float, _muzzle: Vector3, _velocity: Vector3) -> void:
	pass # (an arrow shot anywhere is not a fight: only one that reaches an enemy is, see _on_projectile_landed)


func _on_died(_info: HitInfo) -> void:
	_died_tick = CombatResolver.tick
	_flee_forget()


## This unit is in a fight with an enemy at `tick`: its own away counter, and the battle's last blow.
func _fight(tick: int) -> void:
	_last_combat_tick = tick
	if tick > CombatResolver.last_blow_tick:
		CombatResolver.last_blow_tick = tick


## A dead fighter earns and loses nothing, except in the round it died (two blows in the same round both land).
func _counts(tick: int) -> bool:
	return _died_tick < 0 or tick <= _died_tick


## Melee exchange with `other` (a blow dealt or taken, parried ones included). Feeds the engagement and the
## long balanced fight.
func _exchange(other: Unit, tick: int, dealt: bool, health: float) -> void:
	var id := other.unit_id
	_exchange_tick = tick
	_opponent_id = id
	_opponent = other
	_exchange_ranged = unit.equipment.slot != Unit.WeaponSlot.SWORD
	_next_sample = mini(_next_sample, tick + rules.flee_sample_ticks)
	var record: PackedFloat64Array = _engagements.get(id, PackedFloat64Array())
	if record.is_empty() or float(tick) - record[_E_LAST] > float(rules.engagement_gap_ticks):
		record = PackedFloat64Array()
		record.resize(_E_SIZE)
		record[_E_START] = tick
		record[_E_NEXT_AWARD] = tick + rules.long_fight_interval_ticks
		var last_award: int = _cooldowns.get(_cooldown_key(id, _LONG_KIND), -1)
		if last_award >= 0: # the same two men again: no award before the delay since the last one
			record[_E_NEXT_AWARD] = maxf(record[_E_NEXT_AWARD], float(last_award + rules.long_fight_opponent_ticks))
	record[_E_LAST] = tick
	if dealt:
		record[_E_DEALT_BLOWS] += 1.0
		record[_E_DEALT_HEALTH] += health
	else:
		record[_E_TAKEN_BLOWS] += 1.0
		record[_E_TAKEN_HEALTH] += health
	if float(tick) >= record[_E_NEXT_AWARD] and record[_E_AWARDS] < float(rules.long_fight_max_awards) and _balanced(record):
		record[_E_AWARDS] += 1.0
		record[_E_NEXT_AWARD] = tick + rules.long_fight_interval_ticks
		_apply(Reason.LONG_FIGHT, rules.long_fight, tick, Group.LONG)
		_cooldowns[_cooldown_key(id, _LONG_KIND)] = tick
	_engagements[id] = record
	if _engagements.size() > _TABLE_LIMIT:
		_sweep(tick)


## Both sides struck or took enough blows, and neither is crushing the other.
func _balanced(record: PackedFloat64Array) -> bool:
	var minimum := float(rules.long_fight_min_blows)
	if record[_E_DEALT_BLOWS] < minimum or record[_E_TAKEN_BLOWS] < minimum:
		return false
	var dealt := record[_E_DEALT_HEALTH]
	var taken := record[_E_TAKEN_HEALTH]
	var smaller := minf(dealt, taken)
	var larger := maxf(dealt, taken)
	return larger - smaller <= rules.long_fight_slack_health or smaller >= rules.long_fight_balance * larger


## A kill of an enemy by this unit (a blow or an arrow): what it pays, and what goes with it.
func _kill(info: HitInfo) -> void:
	var victim := info.target
	var tick := info.tick
	var id := victim.unit_id
	var parried: int = _parries.get(id, -1)
	_parries.erase(id)
	_engagements.erase(id)
	if _is_downed(victim):
		_apply(Reason.FINISH_DOWNED, rules.finish_downed, tick)
		dishonor += rules.finish_downed_dishonor
		return
	if _kill_ticks.has(id) and tick - int(_kill_ticks[id]) < rules.repeat_kill_ticks:
		return
	_kill_ticks[id] = tick
	_apply(Reason.KILL, rules.kill, tick)
	var superiority := rules.gear_superiority(victim, unit)
	if superiority > 0.0:
		_apply(Reason.KILL_GEAR, rules.kill_gear_max * superiority, tick)
	if _is_commander(victim):
		_apply(Reason.COMMANDER_KILL, rules.commander_kill, tick)
	if parried >= 0 and tick - parried <= rules.riposte_window_ticks:
		_apply(Reason.RIPOSTE, rules.riposte, tick)
	_context_bonuses(victim, tick)
	_streak(id, tick)
	if _kill_ticks.size() > _TABLE_LIMIT:
		_sweep(tick)


## A kill with the odds against this unit (more enemies than allies around) or with little health left.
func _context_bonuses(victim: Unit, tick: int) -> void:
	var allies := 1
	var enemies := 1
	var position := unit.global_position
	var radius_squared := rules.context_radius * rules.context_radius
	for other: Unit in UnitContacts.units():
		if other == unit or other == victim or not is_instance_valid(other) or other.is_dead:
			continue
		if position.distance_squared_to(other.seen().position) > radius_squared:
			continue
		if other.army_id == unit.army_id:
			allies += 1
		else:
			enemies += 1
	var difference := enemies - allies
	if difference >= rules.outnumbered_min_difference and difference > 0 and float(enemies) >= rules.outnumbered_min_ratio * float(allies):
		_apply(Reason.OUTNUMBERED, minf(rules.outnumbered_cap, rules.outnumbered_per_extra_enemy * float(difference)), tick)
	_low_tick = tick # the health is judged at the end of the round, see _settle_low_health


## A kill with little health left, judged once the round is over (the first tick after it): at that point the
## killer is alive or it is not, whatever the order its blows and the ones it took were resolved in. A killer
## that died in the same round never gets here (a dead unit does not tick) and earns nothing from it.
func _settle_low_health() -> void:
	var tick := _low_tick
	_low_tick = -1
	var maximum := unit.health.max_value
	if not unit.is_dead and maximum > 0.0 and unit.health.value <= rules.low_health_fraction * maximum:
		_apply(Reason.LOW_HEALTH, rules.low_health, tick)


## `streak_kills` distinct victims within the window: paid once, then the count starts again.
func _streak(victim_id: int, tick: int) -> void:
	var kept_ids := PackedInt32Array()
	var kept_ticks := PackedInt32Array()
	for i: int in _streak_ids.size():
		if tick - _streak_ticks[i] <= rules.streak_window_ticks:
			kept_ids.append(_streak_ids[i])
			kept_ticks.append(_streak_ticks[i])
	_streak_ids = kept_ids
	_streak_ticks = kept_ticks
	if _streak_ids.has(victim_id):
		return # the same victim twice is still one victim
	_streak_ids.append(victim_id)
	_streak_ticks.append(tick)
	if _streak_ids.size() >= rules.streak_kills:
		_apply(Reason.STREAK, rules.streak, tick)
		_streak_ids = PackedInt32Array()
		_streak_ticks = PackedInt32Array()


## This unit struck an ally: a loss, a bigger one for a kill (and dishonour). Never a reward.
func _friendly(info: HitInfo) -> void:
	if info.lethal:
		_apply(Reason.FRIENDLY_KILL, rules.friendly_kill, info.tick, Group.FRIENDLY)
		dishonor += rules.friendly_kill_dishonor
	elif info.blocked or info.damage_applied > 0.0:
		_apply(Reason.FRIENDLY_HIT, rules.friendly_hit, info.tick, Group.FRIENDLY)


# --- Hooks of what does not exist yet -------------------------------------------------------------------

## Whether `victim` is on the ground. There is no such state yet (STAGGERED is a stun, not a fall, and hitting
## a stunned man is fair): the future knock-down state sets `Unit.is_downed`, and the Favor already reads it.
func _is_downed(victim: Unit) -> bool:
	return victim.is_downed


## Whether `victim` is a commander (killing one will pay `commander_kill`). No commanders yet.
func _is_commander(_victim: Unit) -> bool:
	return false


# --- Points, caps and tiers ------------------------------------------------------------------------------

## Applies a signed amount. `group` names a cap on top of the overall cap on gains. Returns what changed
## (a loss at zero Favor, or a capped gain, changes nothing, but is still written in the journal).
func _apply(reason: int, amount: float, tick: int, group: int = -1) -> float:
	if amount == 0.0 or not is_finite(amount):
		return 0.0
	var requested := amount
	if group >= 0:
		amount = _limit(group, amount, tick)
	if amount > 0.0:
		amount = _limit(Group.ALL, amount, tick)
	var before := value
	value = maxf(0.0, value + amount)
	var applied := value - before
	journal.append([tick, reason, requested, applied, value])
	if journal.size() > rules.log_capacity:
		journal.pop_front()
	if applied != 0.0:
		unit.favor_changed.emit(value, applied, reason)
	if applied > 0.0:
		_check_tiers()
	return applied


func _check_tiers() -> void:
	var thresholds := rules.tier_thresholds
	while tier < thresholds.size() and value >= thresholds[tier]:
		tier += 1
		unit.favor_tier_reached.emit(tier, value)


## Takes what a tumbling window still allows of `amount` (same sign). A cap of 0 or less means no cap.
func _limit(group: int, amount: float, tick: int) -> float:
	var cap := _cap_of(group)
	if cap <= 0.0:
		return amount
	var window: PackedFloat64Array = _caps.get(group, PackedFloat64Array([tick, 0.0]))
	if float(tick) - window[0] >= float(rules.window_ticks):
		window = PackedFloat64Array([tick, 0.0])
	var allowed := minf(absf(amount), maxf(0.0, cap - window[1]))
	window[1] += allowed
	_caps[group] = window
	return allowed if amount > 0.0 else -allowed


func _cap_of(group: int) -> float:
	match group:
		Group.ALL:
			return rules.gain_window_cap
		Group.HEAD:
			return rules.head_shot_window_cap
		Group.LONG:
			return rules.long_fight_window_cap
		Group.FRIENDLY:
			return rules.friendly_window_cap
	return 0.0


static func _cooldown_key(target_id: int, kind: int) -> int:
	return target_id * 8 + kind


func _cooldown_ready(target_id: int, kind: int, tick: int, ticks: int) -> bool:
	var last: int = _cooldowns.get(_cooldown_key(target_id, kind), -1)
	return last < 0 or tick - last >= ticks


## Forgets the old records of the tables that grew (only runs when one has more than _TABLE_LIMIT).
func _sweep(tick: int) -> void:
	for table: Dictionary in [_parries, _kill_ticks, _cooldowns]:
		var memory := maxi(rules.memory_ticks, rules.long_fight_opponent_ticks) if table == _cooldowns else rules.memory_ticks
		var stale: Array = []
		for key: Variant in table:
			if tick - int(table[key]) > memory:
				stale.append(key)
		for key: Variant in stale:
			table.erase(key)
	var gone: Array = []
	for key: Variant in _engagements:
		var record: PackedFloat64Array = _engagements[key]
		if float(tick) - record[_E_LAST] > float(rules.engagement_gap_ticks):
			gone.append(key)
	for key: Variant in gone:
		_engagements.erase(key)


# --- Looking at the others (only from samples and kills) -------------------------------------------------

func _opponent_unit() -> Unit:
	if _opponent != null and is_instance_valid(_opponent) and _opponent.unit_id == _opponent_id:
		return _opponent
	_opponent = null
	if _opponent_id < 0:
		return null
	for other: Unit in UnitContacts.units():
		if is_instance_valid(other) and other.unit_id == _opponent_id:
			_opponent = other
			break
	if _opponent == null:
		_opponent_id = -1 # freed: do not look for it again at every sample
	return _opponent


## 0: no living enemy at all, 1: some, none within `radius`, 2: one within `radius`.
func _enemies_near(radius: float) -> int:
	var position := unit.global_position
	var radius_squared := radius * radius
	var found := 0
	for other: Unit in UnitContacts.units():
		if other == unit or not is_instance_valid(other) or other.is_dead or other.army_id == unit.army_id:
			continue
		found = 1
		if position.distance_squared_to(other.seen().position) <= radius_squared:
			return 2
	return found


# --- Serialisation ---------------------------------------------------------------------------------------

## The whole state as plain data (version, ids, totals, windows). Floats and ints only, no nodes.
func to_dict() -> Dictionary:
	var engagements := {}
	for key: Variant in _engagements:
		engagements[key] = Array(_engagements[key] as PackedFloat64Array)
	var caps := {}
	for key: Variant in _caps:
		caps[key] = Array(_caps[key] as PackedFloat64Array)
	return {
		"version": SERIAL_VERSION,
		"unit_id": unit.unit_id, "player_id": unit.player_id, "army_id": unit.army_id,
		"value": value, "dishonor": dishonor, "tier": tier,
		"died_tick": _died_tick, "last_combat_tick": _last_combat_tick,
		"next_sample": _next_sample, "next_away_penalty": _next_away_penalty,
		"exchange_tick": _exchange_tick, "opponent_id": _opponent_id,
		"flee_prev": [_flee_prev.x, _flee_prev.y, _flee_prev.z], "flee_prev_valid": _flee_prev_valid,
		"exchange_ranged": _exchange_ranged, "low_tick": _low_tick, "last_blow_tick": CombatResolver.last_blow_tick,
		"flee_samples": _flee_samples, "flee_travel": _flee_travel, "flee_cooldown_until": _flee_cooldown_until,
		"parries": _parries.duplicate(), "kill_ticks": _kill_ticks.duplicate(), "cooldowns": _cooldowns.duplicate(),
		"streak_ids": Array(_streak_ids), "streak_ticks": Array(_streak_ticks),
		"engagements": engagements, "caps": caps,
	}


## Restores what to_dict() wrote. Returns false (and changes nothing) for a version it does not know or
## data of the wrong shape; the ids of the unit are not restored (they belong to the unit).
func from_dict(data: Dictionary) -> bool:
	if int(data.get("version", -1)) != SERIAL_VERSION:
		return false
	var flee_prev: Array = data.get("flee_prev", [])
	if flee_prev.size() != 3:
		return false
	for key: String in ["parries", "kill_ticks", "cooldowns", "engagements", "caps"]:
		if not data.get(key, null) is Dictionary:
			return false
	for key: String in ["streak_ids", "streak_ticks"]:
		if not data.get(key, null) is Array:
			return false
	var streak_ids := PackedInt32Array()
	var streak_ticks := PackedInt32Array()
	if (data["streak_ids"] as Array).size() != (data["streak_ticks"] as Array).size():
		return false
	for entry: Variant in (data["streak_ids"] as Array):
		streak_ids.append(int(entry))
	for entry: Variant in (data["streak_ticks"] as Array):
		streak_ticks.append(int(entry))
	var parries := _int_table(data["parries"] as Dictionary)
	var kill_ticks := _int_table(data["kill_ticks"] as Dictionary)
	var cooldowns := _int_table(data["cooldowns"] as Dictionary)
	var engagements := {}
	for key: Variant in (data["engagements"] as Dictionary):
		var fields: Array = data["engagements"][key]
		if fields.size() != _E_SIZE:
			return false
		engagements[int(key)] = PackedFloat64Array(fields)
	var caps := {}
	for key: Variant in (data["caps"] as Dictionary):
		var fields: Array = data["caps"][key]
		if fields.size() != 2:
			return false
		caps[int(key)] = PackedFloat64Array(fields)
	value = maxf(0.0, float(data.get("value", 0.0)))
	dishonor = maxf(0.0, float(data.get("dishonor", 0.0)))
	tier = clampi(int(data.get("tier", 0)), 0, rules.tier_thresholds.size())
	_died_tick = int(data.get("died_tick", -1))
	_last_combat_tick = int(data.get("last_combat_tick", -1))
	_next_sample = int(data.get("next_sample", 0))
	_next_away_penalty = int(data.get("next_away_penalty", 0))
	_exchange_tick = int(data.get("exchange_tick", -1))
	_opponent_id = int(data.get("opponent_id", -1))
	_opponent = null
	_flee_prev = Vector3(float(flee_prev[0]), float(flee_prev[1]), float(flee_prev[2]))
	_flee_prev_valid = bool(data.get("flee_prev_valid", false))
	_exchange_ranged = bool(data.get("exchange_ranged", false))
	_low_tick = int(data.get("low_tick", -1))
	CombatResolver.last_blow_tick = maxi(CombatResolver.last_blow_tick, int(data.get("last_blow_tick", -1)))
	_flee_samples = int(data.get("flee_samples", 0))
	_flee_travel = float(data.get("flee_travel", 0.0))
	_flee_cooldown_until = int(data.get("flee_cooldown_until", 0))
	_parries = parries
	_kill_ticks = kill_ticks
	_cooldowns = cooldowns
	_streak_ids = streak_ids
	_streak_ticks = streak_ticks
	_engagements = engagements
	_caps = caps
	_clock_epoch = CombatResolver.game_epoch
	return true


## A table of integer keys and values, whatever JSON (string keys, float numbers) made of them.
static func _int_table(source: Dictionary) -> Dictionary:
	var table := {}
	for key: Variant in source:
		table[int(key)] = int(source[key])
	return table
