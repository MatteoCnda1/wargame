class_name BindTestController
extends UnitController
## A controller of the bind tests (docs/TECH.md 5.11): presses attack at `attack_at` (held `hold` ticks), keeps the guard up if `guard`, and once in a bind
## makes `choice` after `delay` ticks of it (0: never). It also presses attack, dodge and jump during the bind if `fidget` is set, as a player who
## does not know the keys would: they must mean nothing there.

var attack_at: int = -1
var hold: int = 1
var guard: bool = false
var choice: int = 0
var delay: int = 0
var fidget: bool = false
var look_yaw: float = 0.0
## Walks this way (x right, y forward) while bound.
var walk: Vector2 = Vector2.ZERO
var choices_made: int = 0
var _released_at: int = -1


func produce(unit: Unit, tick: int) -> UnitCommand:
	var cmd := UnitCommand.new()
	cmd.tick = tick
	cmd.look_yaw = look_yaw
	cmd.block = guard
	if tick == attack_at:
		cmd.attack_pressed = true
		_released_at = tick + hold
	elif tick == _released_at:
		cmd.attack_released = true
	if unit.combat.state == Unit.CombatState.BOUND:
		cmd.move = walk
		if fidget and unit.combat.bind != null and not unit.combat.bind.ended:
			cmd.attack_pressed = true
			cmd.dodge = true
			cmd.jump = true
		if choice != 0 and unit.combat.state_ticks >= delay:
			cmd.bind_choice = choice
			choices_made += 1
	return cmd
