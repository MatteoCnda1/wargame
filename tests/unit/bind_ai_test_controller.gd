class_name BindAiTestController
extends BindTestController
## A BindTestController whose bind choice is the duel AI's (`DuelBind`, the difficulty `cfg`): to test a human against the AI in a real bind.

var cfg: DuelAIDifficulty
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var ai: DuelBind = DuelBind.new()


func produce(unit: Unit, tick: int) -> UnitCommand:
	var cmd := super(unit, tick)
	if cfg != null and unit.combat.state == Unit.CombatState.BOUND:
		cmd.bind_choice = ai.choose(unit, rng, cfg)
	return cmd
