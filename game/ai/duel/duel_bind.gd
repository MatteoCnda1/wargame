class_name DuelBind
extends RefCounted
## What the duel AI chooses in a bind (docs/TECH.md 5.11): it feels the iron for `bind_read_ticks`, estimates who has the lever (the place of the
## contact on both blades and the force of both blows are things a fighter sees and feels), then forces, disengages or breaks. The difficulty
## decides how fast, how well it reads and how often it errs. All the chance comes from the seeded generator of the controller.

var _bind: Bind
var _choice: int = Bind.Choice.NONE


## The choice for this tick (`Bind.Choice`, NONE while it is still reading).
func choose(unit: Unit, rng: RandomNumberGenerator, cfg: DuelAIDifficulty) -> int:
	var bind := unit.combat.bind
	if bind == null:
		_bind = null
		return Bind.Choice.NONE
	if bind != _bind:
		_bind = bind
		_choice = Bind.Choice.NONE
	if _choice != Bind.Choice.NONE:
		return _choice
	if unit.combat.state_ticks < cfg.bind_read_ticks:
		return Bind.Choice.NONE
	_choice = _decide(unit, bind, rng, cfg)
	return _choice


func _decide(unit: Unit, bind: Bind, rng: RandomNumberGenerator, cfg: DuelAIDifficulty) -> int:
	var rules := unit.combat.parry
	var mine := bind.power_of(unit, rules)
	var theirs := bind.power_of(bind.other(unit), rules)
	var ratio := mine / maxf(theirs, 0.0001) * exp(rng.randfn(0.0, cfg.bind_read_error))
	var wants: int
	if rng.randf() < cfg.bind_mistake:
		wants = 1 + rng.randi() % 3
	elif ratio >= cfg.bind_force_ratio:
		wants = Bind.Choice.FORCE
	elif ratio <= cfg.bind_break_ratio:
		wants = Bind.Choice.BREAK
	elif rng.randf() < cfg.bind_disengage_taste:
		wants = Bind.Choice.DISENGAGE
	else:
		wants = Bind.Choice.FORCE if ratio >= 1.0 else Bind.Choice.BREAK
	# What the stamina cannot pay is not chosen: it breaks, which costs the least, or does nothing.
	if unit.stamina.value < Bind.cost_of(wants, rules):
		wants = Bind.Choice.BREAK if unit.stamina.value >= rules.break_stamina else Bind.Choice.NONE
	return wants
