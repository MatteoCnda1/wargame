class_name DuelBind
extends RefCounted
## What the duel AI chooses in a bind (docs/TECH.md 5.11): it feels the iron for `bind_read_ticks`, estimates who has the lever (the place of the
## contact on both blades and the force of both blows are things a fighter sees and feels), then forces, holds, disengages or breaks. The choices
## are a cycle (force beats hold, hold beats disengage, disengage beats force), so nothing is certain: the stronger leans on force, the weaker on
## breaking or slipping, the middle on holding, and the taste for the unexpected (the difficulty's) slips a disengagement into the middle. Surprise at the extremes
## is left to `duel-ai-retune`: here only a mistake takes the AI off what it reads. The choice is made ONCE per bind (holding is a
## choice too). The difficulty decides how fast, how well it reads and how often it errs. All the chance comes from the seeded generator.

var _bind: Bind
var _choice: int = Bind.Choice.NONE
var _decided: bool = false


## The choice for this tick (`Bind.Choice`, NONE while it is still reading).
func choose(unit: Unit, rng: RandomNumberGenerator, cfg: DuelAIDifficulty) -> int:
	var bind := unit.combat.bind
	if bind == null:
		_bind = null
		return Bind.Choice.NONE
	if bind != _bind:
		_bind = bind
		_choice = Bind.Choice.NONE
		_decided = false
	if _decided:
		return _choice
	if unit.combat.state_ticks < cfg.bind_read_ticks:
		return Bind.Choice.NONE
	_choice = _decide(unit, bind, rng, cfg)
	_decided = true
	return _choice


func _decide(unit: Unit, bind: Bind, rng: RandomNumberGenerator, cfg: DuelAIDifficulty) -> int:
	var rules := unit.combat.parry
	var mine := bind.power_of(unit, rules)
	var theirs := bind.power_of(bind.other(unit), rules)
	var ratio := mine / maxf(theirs, 0.0001) * exp(rng.randfn(0.0, cfg.bind_read_error))
	var wants: int
	if rng.randf() < cfg.bind_mistake:
		wants = rng.randi() % 4
	elif ratio >= cfg.bind_force_ratio:
		wants = Bind.Choice.FORCE
	elif ratio <= cfg.bind_break_ratio:
		wants = Bind.Choice.BREAK
	else:
		wants = Bind.Choice.DISENGAGE if rng.randf() < cfg.bind_disengage_taste else Bind.Choice.NONE
	# What the stamina cannot pay is not chosen: it holds, which costs nothing.
	if unit.stamina.value < Bind.cost_of(wants, rules) * unit.equipment.stamina_cost_mult():
		wants = Bind.Choice.NONE
	return wants
