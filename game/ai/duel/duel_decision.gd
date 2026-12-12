class_name DuelDecision
extends RefCounted
## The "decide" step of the duel AI: from the perception, the unit's own state and a seeded
## random generator, it keeps a small set of wishes up to date (guard, distance control, strafe,
## attack plan, dodge order). It never builds a UnitCommand: DuelAction does that.
##
## Structure
##  - Intent (APPROACH, CIRCLE, ATTACK, DEFEND, DODGE, RETREAT) is *derived* from persistent,
##    hysteretic variables (distance mode, strafe timer, guard timer, plan, dodge order), so it
##    cannot flicker from one tick to the next.
##  - Reactions are event driven: the perception reports "an attack begins", "the swing is
##    over", "an opening appears", always from the delayed reading.
##  - Calm decisions (start an attack) are taken every few ticks, never faster.
## Every random draw goes through `rng`, in an order that depends only on the inputs.

enum Intent { NONE, APPROACH, CIRCLE, ATTACK, DEFEND, DODGE, RETREAT }
enum PlanPhase { NONE, WAIT, RELEASE_TAP, SWING, HEAVY_HOLD }
enum Reaction { NONE, BLOCK, DODGE }

const INTENT_NAMES: PackedStringArray = ["NONE", "APPROACH", "CIRCLE", "ATTACK", "DEFEND", "DODGE", "RETREAT"]
const INTENT_DEBOUNCE_TICKS: int = 8
const WAIT_LIMIT_TICKS: int = 30
const DODGE_LATE_TICKS: int = 14
const FRONT_ARC: float = deg_to_rad(75.0)
const BEHIND_ARC: float = deg_to_rad(100.0)

var cfg: DuelAIDifficulty
var rng: RandomNumberGenerator
var me: Unit
var pc: DuelPerception

# --- Wishes read by DuelAction ---
var intent: int = Intent.NONE
var reason: String = ""
var guard: bool = false
## Distance control: +1 closer, -1 away, 0 hold (hysteretic).
var radial: int = 0
## Strafe in the look frame: +1 right, -1 left, 0 none.
var strafe: int = 0
var sprint: bool = false
## Walk (false) or run (true).
var run: bool = true
var cmd_press: bool = false
var cmd_release: bool = false
var cmd_dodge: bool = false
var cmd_dodge_dir: Vector2 = Vector2.ZERO

# --- Statistics and debug ---
var intent_changes: int = 0
var attacks_seen: int = 0
var attacks_noticed: int = 0
var blocks_ordered: int = 0
var dodges_ordered: int = 0
var attacks_ignored: int = 0
var plans_started: int = 0
var punishes: int = 0
var last_reaction: int = Reaction.NONE

var _tick: int = 0
var _recovering: bool = false
var _guard_until: int = 0
var _stance_on: bool = false
var _stance_until: int = 0
var _strafe_until: int = 0
var _force_back_until: int = 0
var _stuck_tick: int = 0
var _stuck_position: Vector3 = Vector3.ZERO
var _next_decision: int = 0
var _attack_cooldown_until: int = 0
var _punish_until: int = 0
var _punish_reason: String = ""
var _dodge_at: int = -1
var _dodge_dir: Vector2 = Vector2.ZERO
var _reaction: int = Reaction.NONE
var _blocked_hit_flag: bool = false
var _calm_since: int = -1

# Attack plan.
var _plan: int = PlanPhase.NONE
var _plan_kind: int = Unit.AttackKind.LIGHT
var _plan_hits: int = 1
var _plan_started: int = 0
var _plan_wait: int = 0
var _plan_abort: bool = false
var _plan_gap: int = 0
var _plan_extra_hold: int = 0
var _hold_count: int = 0


func setup(owner_unit: Unit, difficulty: DuelAIDifficulty, generator: RandomNumberGenerator, perception: DuelPerception) -> void:
	me = owner_unit
	cfg = difficulty
	rng = generator
	pc = perception
	reset_state(0)


## Back to a neutral posture (first tick, respawn, new target).
func reset_state(tick: int) -> void:
	_tick = tick
	_recovering = false
	_guard_until = 0
	_stance_until = 0
	_stance_on = false
	_strafe_until = 0
	_force_back_until = 0
	_stuck_tick = tick
	_stuck_position = me.global_position if me != null and me.is_inside_tree() else Vector3.ZERO
	_next_decision = tick + 10
	_attack_cooldown_until = 0
	_punish_until = 0
	_dodge_at = -1
	_reaction = Reaction.NONE
	_blocked_hit_flag = false
	_cancel_plan()
	radial = 0
	strafe = 0
	guard = false
	cmd_press = false
	cmd_release = false
	cmd_dodge = false


func note_hit_landed(info: HitInfo) -> void:
	if info.blocked:
		_blocked_hit_flag = true


func update(tick: int) -> void:
	_tick = tick
	cmd_press = false
	cmd_release = false
	cmd_dodge = false
	var state := me.combat.state
	if state == Unit.CombatState.STAGGERED or state == Unit.CombatState.DEAD:
		_cancel_plan()
		_dodge_at = -1
	_update_recovering()
	_react(state)
	_update_spacing(state)
	_update_stance()
	_maybe_start_attack(state)
	_step_plan(state)
	_step_dodge(state)
	_update_guard()
	_update_gait()
	_derive_intent(state)


# --- Stamina helpers ---------------------------------------------------------------------------

func _stamina_ratio() -> float:
	return me.stamina_value / maxf(1.0, me.stamina.max_value)


func _cost_mult() -> float:
	return me.equipment.stamina_cost_mult()


func _block_cost(kind: int, combo: int) -> float:
	var shield := me.equipment.shield
	if shield == null or pc.opp_weapon == null:
		return 0.0
	return shield.stamina_cost_per_impact * pc.opp_weapon.attack_multiplier(kind, combo) * _cost_mult()


func _dodge_cost() -> float:
	return me.stats.dodge_cost * _cost_mult()


func _plan_cost(kind: int, hits: int) -> float:
	var weapon := me.equipment.weapon
	var total := 0.0
	if kind == Unit.AttackKind.HEAVY:
		total = weapon.stamina_cost(0) + weapon.heavy_extra_stamina_cost
	else:
		for i: int in hits:
			total += weapon.stamina_cost(i)
	return total * _cost_mult()


func _update_recovering() -> void:
	var ratio := _stamina_ratio()
	if _recovering:
		if ratio >= cfg.resume_stamina_ratio and not me.stamina.exhausted:
			_recovering = false
	elif ratio < cfg.retreat_stamina_ratio or me.stamina.exhausted:
		_recovering = true


# --- Reactions to what the opponent does -------------------------------------------------------

func _react(state: int) -> void:
	if _blocked_hit_flag:
		_blocked_hit_flag = false
		if _plan != PlanPhase.NONE and rng.randf() >= cfg.chain_after_block_chance:
			_plan_abort = true
	if pc.ev_attack_begin or pc.ev_heavy_upgrade or (pc.is_held_windup() and pc.held_windup_ticks == DuelPerception.HELD_WINDUP_TICKS):
		_on_enemy_attack(state)
	if pc.ev_opening:
		_on_opening(state)


func _on_enemy_attack(state: int) -> void:
	var heavy_now := pc.opp_kind == Unit.AttackKind.HEAVY or pc.is_held_windup()
	var upgrade := pc.ev_heavy_upgrade or (pc.is_held_windup() and pc.held_windup_ticks == DuelPerception.HELD_WINDUP_TICKS)
	if not upgrade:
		attacks_seen += 1
		_reaction = Reaction.NONE
	var reach := cfg.threat_distance + (0.3 if heavy_now else 0.0)
	if pc.distance > reach or pc.facing_error > FRONT_ARC:
		return # out of reach or not aimed at us: it will miss, and that is an opening
	var kind := Unit.AttackKind.HEAVY if heavy_now else pc.opp_kind
	var eta := _held_eta() if (heavy_now and pc.opp_kind == Unit.AttackKind.LIGHT) else pc.ticks_to_impact(cfg.swing_travel_ticks)
	var err := cfg.dodge_timing_error_ticks
	if upgrade and _reaction == Reaction.BLOCK and _can_afford_block(Unit.AttackKind.HEAVY, 0):
		return # already guarding: keep it
	if upgrade and _reaction == Reaction.DODGE:
		if _dodge_at >= 0: # the swing turned out to be a held one: time the dodge again
			_dodge_at = _tick + maxi(0, eta - cfg.dodge_lead_ticks + rng.randi_range(-err, err))
		return
	var p_dodge := clampf(cfg.dodge_chance * (cfg.heavy_dodge_multiplier if heavy_now else 1.0), 0.0, 1.0)
	var roll := rng.randf()
	var wanted := Reaction.NONE
	if roll < p_dodge:
		wanted = Reaction.DODGE
	elif roll < p_dodge + cfg.block_chance:
		wanted = Reaction.BLOCK
	# Feasibility: a dodge needs stamina and time, a block needs stamina.
	if wanted == Reaction.DODGE and (not _can_afford_dodge(state) or eta + err < me.stats.dodge_iframe_start):
		wanted = Reaction.BLOCK if cfg.block_chance > 0.0 else Reaction.NONE
	if wanted == Reaction.BLOCK and not _can_afford_block(kind, pc.opp_combo):
		wanted = Reaction.DODGE if (_can_afford_dodge(state) and eta + err >= me.stats.dodge_iframe_start) else Reaction.NONE
	# Caught in the recovery of its own swing, the shield cannot come up in time: only a dodge helps.
	if wanted == Reaction.BLOCK and state == Unit.CombatState.RECOVERY and me.equipment.weapon != null:
		var free_in := me.equipment.weapon.recovery_ticks(me.attack_kind, me.combo_index) - me.combat.state_ticks
		var raise := me.equipment.shield.raise_ticks if me.equipment.shield != null else 0
		if free_in + raise > eta and _can_afford_dodge(state) and eta + err >= me.stats.dodge_iframe_start:
			wanted = Reaction.DODGE
	_reaction = wanted
	last_reaction = wanted
	match wanted:
		Reaction.BLOCK:
			attacks_noticed += 1
			blocks_ordered += 1
			var active := pc.opp_weapon.active_ticks(kind, pc.opp_combo) if pc.opp_weapon != null else 6
			_guard_until = maxi(_guard_until, _tick + maxi(0, eta) + active + cfg.guard_linger_ticks)
			_plan_abort = true
			if _plan == PlanPhase.NONE:
				reason = "block"
		Reaction.DODGE:
			attacks_noticed += 1
			dodges_ordered += 1
			_dodge_at = _tick + maxi(0, eta - cfg.dodge_lead_ticks + rng.randi_range(-err, err))
			_dodge_dir = _pick_dodge_direction()
			_plan_abort = true
			if _plan == PlanPhase.NONE:
				reason = "dodge"
		_:
			attacks_ignored += 1
			if _plan == PlanPhase.NONE:
				reason = "missed the attack"


## Windup of a held swing: when does it hit, if released at the earliest?
func _held_eta() -> int:
	var weapon := pc.opp_weapon
	if weapon == null:
		return 20
	var until_upgrade := maxi(0, weapon.heavy_hold_threshold_ticks - (weapon.windup_ticks(Unit.AttackKind.LIGHT, 0) + pc.held_windup_ticks))
	return until_upgrade + weapon.heavy_windup_ticks + cfg.swing_travel_ticks - pc.delay


func _can_afford_block(kind: int, combo: int) -> bool:
	if me.equipment.shield == null:
		return false
	return me.stamina_value > _block_cost(kind, combo) + 1.0


func _can_afford_dodge(state: int) -> bool:
	if state == Unit.CombatState.STAGGERED or state == Unit.CombatState.DODGING or state == Unit.CombatState.DEAD:
		return false
	return me.stamina.can_spend() and me.stamina_value >= _dodge_cost()


func _pick_dodge_direction() -> Vector2:
	if rng.randf() < cfg.dodge_sideways_share:
		var side := strafe
		if side == 0:
			side = 1 if rng.randf() < 0.5 else -1
		return Vector2(float(side), 0.0)
	return Vector2(0.0, -1.0)


func _on_opening(_state: int) -> void:
	if _recovering or me.stamina.exhausted or _plan != PlanPhase.NONE:
		return
	if pc.distance > cfg.punish_distance:
		return
	if pc.opp_state == Unit.CombatState.RECOVERY and pc.recovery_ticks_left() < 3:
		return
	if rng.randf() < cfg.punish_chance:
		_punish_until = _tick + 36
		_punish_reason = "punish: %s" % ["recovery" if pc.opp_state == Unit.CombatState.RECOVERY \
				else ("stagger" if pc.opp_state == Unit.CombatState.STAGGERED else "blocked")]
		_guard_until = 0
		punishes += 1


# --- Spacing -----------------------------------------------------------------------------------

func _update_spacing(state: int) -> void:
	var target := cfg.preferred_distance + (cfg.retreat_extra_distance if _recovering else 0.0)
	var tol := cfg.distance_tolerance
	var d := pc.distance
	if radial == 0:
		if d > target + tol:
			radial = 1
		elif d < target - tol:
			radial = -1
	elif radial == 1:
		if d <= target + tol * 0.25:
			radial = 0
	elif d >= target - tol * 0.25:
		radial = 0
	if _tick >= _strafe_until:
		if rng.randf() < cfg.strafe_pause_chance:
			strafe = 0
		else:
			strafe = 1 if rng.randf() < 0.5 else -1
		_strafe_until = _tick + rng.randi_range(cfg.strafe_min_ticks, cfg.strafe_max_ticks)
	# Never stuck: a unit that is told to move but does not, backs off and changes side.
	if _tick - _stuck_tick >= 40:
		var moved := me.global_position.distance_to(_stuck_position)
		var wants_move := radial != 0 or strafe != 0
		if wants_move and moved < 0.2 and (state == Unit.CombatState.IDLE or state == Unit.CombatState.BLOCKING):
			strafe = -strafe if strafe != 0 else 1
			_strafe_until = _tick + 60
			_force_back_until = _tick + 25
		_stuck_tick = _tick
		_stuck_position = me.global_position
	if _tick < _force_back_until:
		radial = -1


func _update_stance() -> void:
	if _tick < _stance_until:
		return
	var chance := cfg.guard_stance_chance + (0.3 if _recovering else 0.0)
	_stance_on = rng.randf() < chance
	_stance_until = _tick + rng.randi_range(cfg.guard_stance_min_ticks, cfg.guard_stance_max_ticks)


func _update_guard() -> void:
	guard = false
	if _dodge_at >= 0:
		return
	if _plan != PlanPhase.NONE:
		# Last swing of the plan: the shield is held down during the recovery and comes up the
		# moment the unit is free again (the input is queued).
		guard = _plan == PlanPhase.SWING and _plan_started >= _plan_hits and _stance_on \
				and me.combat_state == Unit.CombatState.RECOVERY and me.equipment.shield != null
		return
	if me.equipment.shield == null:
		return
	if _tick < _guard_until:
		guard = true
		return
	if not _stance_on or pc.distance > cfg.threat_distance or pc.facing_error > BEHIND_ARC:
		return
	if pc.opp_state == Unit.CombatState.RECOVERY or pc.opp_state == Unit.CombatState.STAGGERED:
		return # an opening: no time to turtle
	if me.stamina_value < _block_cost(Unit.AttackKind.LIGHT, 0) + 1.0:
		return # a guard that cannot pay for an impact would break
	guard = true


func _update_gait() -> void:
	sprint = false
	run = true
	if _plan != PlanPhase.NONE:
		return
	if radial == 1 and pc.distance > cfg.sprint_distance and _stamina_ratio() > 0.6 and not _recovering:
		sprint = true
	elif radial == 0 or (radial == 1 and pc.distance <= cfg.preferred_distance + 1.5):
		run = false # circling at walking pace: readable, and stamina friendly


# --- Starting attacks --------------------------------------------------------------------------

func _maybe_start_attack(state: int) -> void:
	if _plan != PlanPhase.NONE or _dodge_at >= 0:
		return
	if state != Unit.CombatState.IDLE and state != Unit.CombatState.BLOCKING and state != Unit.CombatState.DODGING:
		return
	if _recovering or me.stamina.exhausted:
		return
	var punishing := _tick < _punish_until
	if not punishing and _tick < _next_decision:
		return
	if not punishing:
		_next_decision = _tick + cfg.decision_interval_ticks + rng.randi_range(0, 3)
	if _tick < _guard_until and not punishing:
		return # still covering a combo
	if not punishing and (pc.distance > _start_distance() or _tick < _attack_cooldown_until):
		return
	if punishing and pc.distance > cfg.punish_distance + 0.4:
		return
	var open := _openness()
	var chance := 1.0
	var why := "pressure"
	if punishing:
		why = _punish_reason
	else:
		chance = cfg.attack_chance_per_decision * (0.5 + cfg.aggression) * (1.0 + open)
		if pc.opp_is_attacking():
			chance *= 0.1 # we did not answer it: trading blows is a gamble
		elif pc.opp_is_blocking():
			chance *= 0.8
		if open > 0.3:
			why = "opening"
		if rng.randf() >= chance:
			return
	var heavy := false
	if _heavy_is_good_idea() and rng.randf() < cfg.heavy_chance:
		heavy = true
		why = "heavy: " + _heavy_reason()
	var hits := 1
	while hits < cfg.max_chain and rng.randf() < cfg.aggression * 0.85 + 0.1:
		hits += 1
	_start_plan(Unit.AttackKind.HEAVY if heavy else Unit.AttackKind.LIGHT, hits, why)


## An attack may be decided from anywhere in the comfortable band; the unit steps in before it swings.
func _start_distance() -> float:
	return cfg.preferred_distance + cfg.distance_tolerance + 0.25


## 0 = guarded opponent, up to ~1.5 = wide open.
func _openness() -> float:
	var open := 0.0
	match pc.opp_state:
		Unit.CombatState.RECOVERY:
			open = 0.8
		Unit.CombatState.STAGGERED:
			open = 1.2
		Unit.CombatState.BLOCK_IMPACT:
			open = 0.5
		Unit.CombatState.DODGING:
			open = 0.3
	if pc.opp_fatigue == DuelPerception.Fatigue.SPENT:
		open += 0.4
	elif pc.opp_fatigue == DuelPerception.Fatigue.WINDED:
		open += 0.1
	if pc.facing_error > BEHIND_ARC:
		open += 0.5
	return open


func _heavy_is_good_idea() -> bool:
	if pc.opp_fatigue == DuelPerception.Fatigue.SPENT:
		return true
	if pc.facing_error > BEHIND_ARC:
		return true
	return pc.opp_is_blocking()


func _heavy_reason() -> String:
	if pc.facing_error > BEHIND_ARC:
		return "back turned"
	if pc.opp_fatigue == DuelPerception.Fatigue.SPENT:
		return "opponent exhausted"
	return "break the guard"


func _start_plan(kind: int, hits: int, why: String) -> void:
	var weapon := me.equipment.weapon
	if weapon == null:
		return
	var reserve := cfg.stamina_reserve
	if why.begins_with("punish"):
		reserve *= 0.5
	# Never spend into the reserve: shorten the chain, or give up.
	if kind == Unit.AttackKind.HEAVY and _plan_cost(kind, 1) + reserve > me.stamina_value:
		kind = Unit.AttackKind.LIGHT
	if kind == Unit.AttackKind.LIGHT:
		hits = mini(hits, weapon.combo_count())
		while hits > 1 and _plan_cost(kind, hits) + reserve > me.stamina_value:
			hits -= 1
		if _plan_cost(kind, 1) + reserve > me.stamina_value:
			return
	_plan = PlanPhase.WAIT
	_plan_kind = kind
	_plan_hits = hits if kind == Unit.AttackKind.LIGHT else 1
	_plan_started = 0
	_plan_wait = 0
	_plan_abort = false
	_plan_gap = rng.randi_range(0, maxi(0, cfg.chain_gap_jitter_ticks))
	_plan_extra_hold = rng.randi_range(0, maxi(0, cfg.heavy_hold_jitter_ticks))
	_hold_count = 0
	_guard_until = 0
	_punish_until = 0
	_blocked_hit_flag = false
	plans_started += 1
	reason = "%s (%s%s)" % [why, "heavy" if kind == Unit.AttackKind.HEAVY else "light", "" if kind == Unit.AttackKind.HEAVY else " x%d" % _plan_hits]


func _cancel_plan() -> void:
	if _plan != PlanPhase.NONE:
		_attack_cooldown_until = _tick + cfg.attack_cooldown_ticks / 2 if cfg != null else _tick
	_plan = PlanPhase.NONE
	_plan_abort = false


func _finish_plan() -> void:
	_plan = PlanPhase.NONE
	_plan_abort = false
	var cooldown := float(cfg.attack_cooldown_ticks)
	_attack_cooldown_until = _tick + int(cooldown * rng.randf_range(0.7, 1.3))


func is_planning() -> bool:
	return _plan != PlanPhase.NONE


## True while the plan wants the unit to close the distance.
func wants_advance(state: int) -> bool:
	if _plan == PlanPhase.NONE:
		return false
	if state != Unit.CombatState.IDLE and state != Unit.CombatState.BLOCKING and state != Unit.CombatState.WINDUP:
		return false
	return pc.distance > cfg.engage_distance * 0.85


func _step_plan(state: int) -> void:
	if _plan == PlanPhase.NONE:
		return
	var weapon := me.equipment.weapon
	match _plan:
		PlanPhase.WAIT:
			_plan_wait += 1
			if _plan_wait > WAIT_LIMIT_TICKS or _dodge_at >= 0:
				_cancel_plan()
				return
			if _plan_abort and _plan_started == 0:
				_cancel_plan()
				return
			if pc.distance > cfg.punish_distance + 0.8:
				_cancel_plan() # the opponent walked away
				return
			if (state == Unit.CombatState.IDLE or state == Unit.CombatState.BLOCKING) and pc.distance <= cfg.engage_distance:
				cmd_press = true
				_plan_started = 1
				_hold_count = 0
				_plan = PlanPhase.HEAVY_HOLD if _plan_kind == Unit.AttackKind.HEAVY else PlanPhase.RELEASE_TAP
		PlanPhase.RELEASE_TAP:
			if state != Unit.CombatState.WINDUP:
				_cancel_plan() # the press was lost (too tired): nothing started
				return
			cmd_release = true
			_plan = PlanPhase.SWING
		PlanPhase.HEAVY_HOLD:
			_hold_count += 1
			if state != Unit.CombatState.WINDUP:
				_cancel_plan()
				return
			if me.attack_kind == Unit.AttackKind.HEAVY:
				if me.combat.state_ticks >= weapon.heavy_windup_ticks + _plan_extra_hold - 1:
					cmd_release = true
					_plan = PlanPhase.SWING
			elif _hold_count > weapon.heavy_hold_threshold_ticks + 24:
				cmd_release = true # the upgrade never came (exhausted): let it go as a light attack
				_plan = PlanPhase.SWING
		PlanPhase.SWING:
			if state == Unit.CombatState.IDLE or state == Unit.CombatState.BLOCKING:
				_finish_plan()
				return
			if state == Unit.CombatState.RECOVERY and _plan_started < _plan_hits and me.attack_kind == Unit.AttackKind.LIGHT:
				_try_chain(weapon)
			elif state == Unit.CombatState.DODGING:
				_cancel_plan()


func _try_chain(weapon: WeaponData) -> void:
	var combo := me.combo_index
	var duration := weapon.recovery_ticks(Unit.AttackKind.LIGHT, combo)
	if me.combat.state_ticks < duration - weapon.combo_window_ticks + _plan_gap:
		return
	var next_cost := weapon.stamina_cost(combo + 1) * _cost_mult()
	if _plan_abort or me.stamina_value < next_cost + cfg.stamina_reserve * 0.5 \
			or pc.distance > cfg.engage_distance + 0.7 or not me.stamina.can_spend():
		_plan_started = _plan_hits # no more hits: let the recovery end
		return
	cmd_press = true
	_plan_started += 1
	_plan = PlanPhase.RELEASE_TAP


# --- Dodging -----------------------------------------------------------------------------------

func _step_dodge(state: int) -> void:
	if _dodge_at < 0 or _tick < _dodge_at:
		return
	if _tick > _dodge_at + DODGE_LATE_TICKS or state == Unit.CombatState.STAGGERED or state == Unit.CombatState.DEAD \
			or state == Unit.CombatState.DODGING:
		_dodge_at = -1
		return
	if state == Unit.CombatState.WINDUP or state == Unit.CombatState.ACTIVE:
		return # committed to a swing: the order waits for the recovery
	if not _can_afford_dodge(state):
		_dodge_at = -1
		return
	cmd_dodge = true
	cmd_dodge_dir = _dodge_dir
	_dodge_at = -1
	_cancel_plan()
	_guard_until = 0
	if rng.randf() < cfg.punish_chance:
		_punish_until = _tick + me.stats.dodge_ticks + 16
		_punish_reason = "punish: counter after dodge"
		punishes += 1


# --- Debug -------------------------------------------------------------------------------------

func _derive_intent(state: int) -> void:
	var now := Intent.CIRCLE
	if _plan != PlanPhase.NONE:
		now = Intent.ATTACK
	elif _dodge_at >= 0 or state == Unit.CombatState.DODGING:
		now = Intent.DODGE
	elif _tick < _guard_until:
		now = Intent.DEFEND
	elif _recovering:
		now = Intent.RETREAT
	elif radial == 1:
		now = Intent.APPROACH
	if now == intent:
		_calm_since = -1
		return
	# Falling back to a calm intent right after a committed one (a plan that ends one tick before
	# the next one starts) is not announced: the label only reports what lasts.
	if now >= Intent.CIRCLE and now != Intent.ATTACK and now != Intent.DEFEND and now != Intent.DODGE \
			and (intent == Intent.ATTACK or intent == Intent.DEFEND or intent == Intent.DODGE):
		if _calm_since < 0:
			_calm_since = _tick
		if _tick - _calm_since < INTENT_DEBOUNCE_TICKS:
			return
	_calm_since = -1
	if now != intent:
		intent = now
		intent_changes += 1
		if now == Intent.CIRCLE or now == Intent.APPROACH or now == Intent.RETREAT:
			reason = "stamina %d%%" % int(_stamina_ratio() * 100.0) if now == Intent.RETREAT else ""


func debug_text() -> String:
	return "%s%s%s%s  %s" % [INTENT_NAMES[intent], "  GUARD" if guard else "", "  recovering" if _recovering else "",
			"  strafe %s" % ("R" if strafe > 0 else "L") if strafe != 0 else "", reason]
