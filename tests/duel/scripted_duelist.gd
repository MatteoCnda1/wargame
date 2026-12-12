class_name ScriptedDuelist
extends UnitController
## A scripted stand-in for the player in the review videos: faces the nearest living enemy, walks up,
## and repeats a fixed 360-tick pattern: a three-blow chain, a raised shield, a side dodge, a held
## heavy blow, a step back. No randomness: the same inputs always give the same moves.

const CYCLE: int = 360

var target: Unit


func produce(unit: Unit, tick: int) -> UnitCommand:
	var cmd := UnitCommand.new()
	cmd.tick = tick
	cmd.look_yaw = unit.look_yaw
	if target == null or target.is_dead:
		return cmd
	var off := target.global_position - unit.global_position
	var distance := Vector2(off.x, off.z).length()
	if distance > 0.01:
		cmd.look_yaw = atan2(-off.x, -off.z)
	var phase := tick % CYCLE
	var state := unit.combat_state
	var busy := state != Unit.CombatState.IDLE and state != Unit.CombatState.BLOCKING
	if phase < 30 and distance > 1.45 and not busy:
		cmd.move = Vector2(0.0, 1.0)
		cmd.run = false
	if phase == 30 or phase == 64 or phase == 98:
		cmd.attack_pressed = distance < 2.0
		cmd.attack_released = cmd.attack_pressed
	elif phase == 250:
		cmd.attack_pressed = distance < 2.0
	elif phase == 250 + 46:
		cmd.attack_released = true
	if phase >= 140 and phase < 205:
		cmd.block = true
	if phase == 215:
		cmd.dodge = true
		cmd.dodge_direction = Vector2(-1.0, 0.0)
	if phase >= 305 and distance < 1.7 and not busy:
		cmd.move = Vector2(0.0, -1.0)
		cmd.run = false
	return cmd
