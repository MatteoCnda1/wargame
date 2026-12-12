class_name DuelPerception
extends RefCounted
## What a duelling AI knows about its opponent, and nothing more: what a player would see.
##  - Tracked in real time: distance, bearing, the direction the opponent faces, its speed.
##  - Seen with a delay (the reaction time): the combat state and the animation phase of the
##    opponent (windup, swing, recovery...), turned into events (an attack begins, the swing is
##    over, an opening appears).
##  - Visible condition: fatigue in three levels (breathing), wounds as a ratio.
## The opponent's `last_command`, its controller and any future state are never read.
## Pure perception: no decision, no command. Reused by the phase 3 behaviour trees.

enum Fatigue { FRESH, WINDED, SPENT }

const RING_SIZE: int = 64
const RING_MASK: int = 63

# --- Real-time geometry (horizontal plane) ---
var distance: float = 99.0
## Signed angle from the AI's facing to the opponent (positive = opponent on the left).
var bearing: float = 0.0
## Angle between the direction the opponent faces and the line to the AI (0 = looks at it).
var facing_error: float = 0.0

# --- Delayed animation reading ---
var opp_state: int = Unit.CombatState.IDLE
var opp_kind: int = Unit.AttackKind.LIGHT
var opp_combo: int = 0
var opp_progress: float = 0.0
var opp_prev_state: int = Unit.CombatState.IDLE
var opp_prev_kind: int = Unit.AttackKind.LIGHT
## Consecutive observations of a fully raised windup: the attack is being held (a heavy one).
var held_windup_ticks: int = 0

# --- Events (true for one tick, from the delayed reading) ---
var ev_attack_begin: bool = false
var ev_heavy_upgrade: bool = false
## The windup has been kept raised for `held_needed` observations: a heavy attack is being held.
var ev_held_windup: bool = false
var ev_swing_over: bool = false
var ev_opening: bool = false

# --- Visible condition ---
var opp_fatigue: int = Fatigue.FRESH
var opp_weapon: WeaponData

var delay: int = 12
## Thresholds (from DuelAIDifficulty.apply_to_perception).
var held_needed: int = 3
var fatigue_spent_ratio: float = 0.2
var fatigue_winded_ratio: float = 0.5
## Number of times a held windup was recognised (statistics, tests).
var held_detected_count: int = 0

var _delay_goal: int = 12

var _ring_state: PackedInt32Array = PackedInt32Array()
var _ring_kind: PackedInt32Array = PackedInt32Array()
var _ring_combo: PackedInt32Array = PackedInt32Array()
var _ring_progress: PackedFloat32Array = PackedFloat32Array()


func _init() -> void:
	_ring_state.resize(RING_SIZE)
	_ring_kind.resize(RING_SIZE)
	_ring_combo.resize(RING_SIZE)
	_ring_progress.resize(RING_SIZE)
	clear_history()


## Forgets everything seen so far (new target, respawn).
func clear_history() -> void:
	for i: int in RING_SIZE:
		_ring_state[i] = Unit.CombatState.IDLE
		_ring_kind[i] = Unit.AttackKind.LIGHT
		_ring_combo[i] = 0
		_ring_progress[i] = 0.0
	opp_state = Unit.CombatState.IDLE
	opp_prev_state = Unit.CombatState.IDLE
	opp_kind = Unit.AttackKind.LIGHT
	opp_prev_kind = Unit.AttackKind.LIGHT
	opp_progress = 0.0
	held_windup_ticks = 0
	ev_attack_begin = false
	ev_heavy_upgrade = false
	ev_held_windup = false
	ev_swing_over = false
	ev_opening = false


## Immediate change of the reaction time (setup, new fight).
func set_delay(ticks: int) -> void:
	delay = clampi(ticks, 0, RING_SIZE - 2)
	_delay_goal = delay


## Attention drifts: the reaction time moves by one tick per tick towards its new value, so that
## the reading of the past never jumps (no event is replayed or skipped).
func retime(ticks: int) -> void:
	_delay_goal = clampi(ticks, 0, RING_SIZE - 2)


## Takes the thresholds of a difficulty preset.
func apply_difficulty(difficulty: DuelAIDifficulty) -> void:
	held_needed = difficulty.held_windup_ticks
	fatigue_spent_ratio = difficulty.fatigue_spent_ratio
	fatigue_winded_ratio = difficulty.fatigue_winded_ratio


func update(me: Unit, opp: Unit, tick: int) -> void:
	if delay != _delay_goal:
		delay += signi(_delay_goal - delay)
	var off := opp.global_position - me.global_position
	var flat := Vector2(off.x, off.z)
	distance = flat.length()
	if distance > 0.001:
		var to_opp_yaw := atan2(-off.x, -off.z)
		bearing = wrapf(to_opp_yaw - me.look_yaw, -PI, PI)
		facing_error = absf(wrapf(opp.look_yaw - (to_opp_yaw + PI), -PI, PI))
	else:
		bearing = 0.0
		facing_error = 0.0

	# What the opponent's body shows right now goes into the ring; the brain reads it later.
	# (The combat component is read directly: the Unit getters are one call deeper.)
	var combat := opp.combat
	var write := tick & RING_MASK
	_ring_state[write] = combat.state
	_ring_kind[write] = combat.attack_kind
	_ring_combo[write] = combat.combo_index
	_ring_progress[write] = combat.state_progress
	var read := (tick - delay) & RING_MASK
	opp_prev_state = opp_state
	opp_prev_kind = opp_kind
	opp_state = _ring_state[read]
	opp_kind = _ring_kind[read]
	opp_combo = _ring_combo[read]
	opp_progress = _ring_progress[read]

	var windup := opp_state == Unit.CombatState.WINDUP
	ev_attack_begin = windup and opp_prev_state != Unit.CombatState.WINDUP
	ev_heavy_upgrade = windup and opp_prev_state == Unit.CombatState.WINDUP \
			and opp_kind == Unit.AttackKind.HEAVY and opp_prev_kind == Unit.AttackKind.LIGHT
	ev_swing_over = opp_prev_state == Unit.CombatState.ACTIVE and opp_state != Unit.CombatState.ACTIVE
	ev_opening = opp_state != opp_prev_state and (opp_state == Unit.CombatState.RECOVERY \
			or opp_state == Unit.CombatState.STAGGERED or opp_state == Unit.CombatState.BLOCK_IMPACT)
	if windup and opp_progress >= 0.999:
		held_windup_ticks += 1
	else:
		held_windup_ticks = 0
	ev_held_windup = held_windup_ticks == held_needed
	if ev_held_windup:
		held_detected_count += 1

	# Breathing and wounds are visible without delay (refreshed every 4th tick: they change slowly).
	if (tick & 3) == 0 or opp_weapon == null:
		opp_weapon = opp.equipment.weapon
		var stamina := opp.stamina
		var stamina_ratio := stamina.value / maxf(1.0, stamina.max_value)
		if stamina.exhausted or stamina_ratio < fatigue_spent_ratio:
			opp_fatigue = Fatigue.SPENT
		elif stamina_ratio < fatigue_winded_ratio:
			opp_fatigue = Fatigue.WINDED
		else:
			opp_fatigue = Fatigue.FRESH


## True when the opponent keeps its swing raised: a heavy attack is coming, at a time of its choosing.
func is_held_windup() -> bool:
	return held_windup_ticks >= held_needed


func opp_is_attacking() -> bool:
	return opp_state == Unit.CombatState.WINDUP or opp_state == Unit.CombatState.ACTIVE


func opp_is_blocking() -> bool:
	return opp_state == Unit.CombatState.BLOCKING or opp_state == Unit.CombatState.BLOCK_IMPACT


## Duration (ticks) of the opponent's current state, as far as it can be known from its weapon.
func opp_state_duration() -> int:
	if opp_weapon == null:
		return 1
	match opp_state:
		Unit.CombatState.WINDUP:
			return opp_weapon.windup_ticks(opp_kind, opp_combo)
		Unit.CombatState.ACTIVE:
			return opp_weapon.active_ticks(opp_kind, opp_combo)
		Unit.CombatState.RECOVERY:
			return opp_weapon.recovery_ticks(opp_kind, opp_combo)
	return 1


## Ticks (from now) before the opponent's blade reaches us, estimated from the delayed reading
## of its windup. Negative = it is already too late. Only meaningful during a WINDUP.
func ticks_to_impact(travel_ticks: int) -> int:
	var remaining := float(opp_state_duration()) * (1.0 - opp_progress)
	return int(round(remaining)) + travel_ticks - delay


## Ticks left in the opponent's current RECOVERY, as seen now (never negative).
func recovery_ticks_left() -> int:
	if opp_state != Unit.CombatState.RECOVERY:
		return 0
	return maxi(0, int(round(float(opp_state_duration()) * (1.0 - opp_progress))) - delay)
