class_name DuelAttackLoopController
extends UnitController
## Test opponent for the duel AI: faces the nearest living unit of another army, walks up to it
## and swings again and again, every `period` ticks, from the first tick it is within reach.
## Every `heavy_every`-th swing is a heavy one (0 = never). No randomness: the same inputs
## always give the same swings.

@export var period: int = 50
@export var heavy_every: int = 0
## A heavy swing is held this many ticks longer than needed: a feint (the AI must not dodge too early).
@export var heavy_feint_ticks: int = 0
@export var swing_distance: float = 1.55
@export var hold_distance: float = 1.3

var target: Unit

var _swing_count: int = 0
var _next_swing: int = 20
var _release_at: int = -1


func produce(unit: Unit, tick: int) -> UnitCommand:
	var cmd := UnitCommand.new()
	cmd.tick = tick
	cmd.look_yaw = unit.look_yaw
	if target == null or target.is_dead:
		return cmd
	var off := target.seen().position - unit.global_position # the snapshot: the same in any tick order
	var distance := Vector2(off.x, off.z).length()
	if distance > 0.01:
		cmd.look_yaw = atan2(-off.x, -off.z)
	var state := unit.combat_state
	var busy := state != Unit.CombatState.IDLE and state != Unit.CombatState.BLOCKING
	if distance > hold_distance and not busy:
		cmd.move = Vector2(0.0, 1.0)
		cmd.run = false
	if _release_at >= 0 and tick >= _release_at:
		cmd.attack_released = true
		_release_at = -1
	elif tick >= _next_swing and distance <= swing_distance and not busy:
		cmd.attack_pressed = true
		_swing_count += 1
		_next_swing = tick + period
		if heavy_every > 0 and _swing_count % heavy_every == 0:
			# Held until the heavy attack is raised (hold threshold + its windup), plus the feint.
			var weapon := unit.equipment.weapon
			_release_at = tick + weapon.heavy_hold_threshold_ticks + weapon.heavy_windup_ticks + 2 + heavy_feint_ticks
			_next_swing = tick + period + 45
		else:
			_release_at = tick + 1
	return cmd
