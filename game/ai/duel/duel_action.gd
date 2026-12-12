class_name DuelAction
extends RefCounted
## The "act" step of the duel AI: turns the wishes of DuelDecision into one UnitCommand per tick,
## exactly like a player's inputs would (look, move, block, attack press/release, dodge).
## It owns the facing: the AI turns toward its opponent at a limited speed, slower while it
## swings, so that a target who circles fast can get out of its sight.

var cfg: DuelAIDifficulty
var yaw: float = 0.0


func setup(difficulty: DuelAIDifficulty, initial_yaw: float) -> void:
	cfg = difficulty
	yaw = initial_yaw


func idle_command(tick: int, current_yaw: float) -> UnitCommand:
	var cmd := UnitCommand.new()
	cmd.tick = tick
	cmd.look_yaw = current_yaw
	yaw = current_yaw
	return cmd


func build(tick: int, me: Unit, pc: DuelPerception, dec: DuelDecision) -> UnitCommand:
	var cmd := UnitCommand.new()
	cmd.tick = tick
	var state := me.combat_state
	# Turn toward the opponent, at a limited rate.
	var rate := deg_to_rad(cfg.turn_speed_degrees) * Unit.TICK_DELTA
	if state == Unit.CombatState.WINDUP or state == Unit.CombatState.ACTIVE:
		rate *= cfg.attack_turn_multiplier
	elif state == Unit.CombatState.DODGING or state == Unit.CombatState.STAGGERED:
		rate = 0.0
	yaw = wrapf(yaw + clampf(pc.bearing, -rate, rate), -PI, PI)
	cmd.look_yaw = yaw
	cmd.look_pitch = 0.0

	var forward := float(dec.radial)
	var side := float(dec.strafe)
	if dec.is_planning():
		side = 0.0
		forward = 1.0 if dec.wants_advance(state) else 0.0
	# Do not walk away from the opponent while turned the wrong way: strafing then is a waste.
	if absf(pc.bearing) > deg_to_rad(cfg.no_advance_bearing_degrees) and forward > 0.0:
		forward = 0.0
	cmd.move = Vector2(side, forward)
	cmd.run = dec.run
	cmd.sprint = dec.sprint
	cmd.block = dec.guard
	cmd.attack_pressed = dec.cmd_press
	cmd.attack_released = dec.cmd_release
	if dec.cmd_dodge:
		cmd.dodge = true
		cmd.dodge_direction = dec.cmd_dodge_dir
	return cmd
