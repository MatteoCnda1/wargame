class_name Bind
extends RefCounted
## Two blades held against each other (docs/TECH.md 5.13): a state of the simulation between two fighters, with a short window in which each
## chooses what comes next. The choices are commands (`UnitCommand.bind_choice`); the bind is resolved at the end of the round, in a stable order,
## once both have chosen, a little after the first has, or when the window is over. Nothing is automatic and nothing is shown that says which
## choice wins.

enum Choice { NONE, FORCE, DISENGAGE, BREAK }
## What becomes of one fighter when the bind ends. STRIKE_*: the blow that follows starts ahead in its preparation and the other blade is no
## longer in its way (FORCED: a won force; FAST: a disengagement; HELD: a hold that the other left; INITIATIVE: the other broke the bind); BEATEN:
## staggered, where the blow he has given finds him; RETREAT: a step back; PUSHED(_HARD): shoved apart; STAND: free, nothing else.
enum Result { STAND, PUSHED, PUSHED_HARD, STRIKE_FORCED, STRIKE_FAST, BEATEN, RETREAT, STRIKE_HELD, STRIKE_INITIATIVE }
## In `ParryRules.bind_table`: the power of the two blades decides.
const CONTEST := -1

## `a` is the one with the smaller `unit_id`: the order of everything that is done to the two.
var a: Unit
var b: Unit
var point: Vector3 = Vector3.ZERO
## Force and lever of each blade at the contact (the power of a blade is `ParryJudge.power` of these and its breath at the time).
var force_a: float = 1.0
var force_b: float = 1.0
var lever_a: float = 1.0
var lever_b: float = 1.0
## The round (CombatResolver.tick) it was made in, and the ticks it has lived since.
var born: int = 0
var age: int = 0
var ticks_left: int = 0
var choice_a: int = Choice.NONE
var choice_b: int = Choice.NONE
## `age` at the time of each choice (-1: none yet).
var commit_a: int = -1
var commit_b: int = -1
var ended: bool = false


func other(unit: Unit) -> Unit:
	return b if unit == a else a


func choice_of(unit: Unit) -> int:
	return choice_a if unit == a else choice_b


func power_of(unit: Unit, rules: ParryRules) -> float:
	if unit == a:
		return ParryJudge.power(force_a, lever_a, a.stamina, rules)
	return ParryJudge.power(force_b, lever_b, b.stamina, rules)


static func cost_of(choice: int, rules: ParryRules) -> float:
	match choice:
		Choice.FORCE:
			return rules.force_stamina
		Choice.DISENGAGE:
			return rules.disengage_stamina
		Choice.BREAK:
			return rules.break_stamina
	return 0.0


## The choice of `unit`, made now. Only the first one of a fighter counts, and only if his stamina pays it (a choice he cannot pay is as if none
## had been made: he may still choose another; nor is one made in the first ticks, `bind_choice_delay_ticks`). Returns whether it was taken.
func commit(unit: Unit, choice: int, rules: ParryRules) -> bool:
	if ended or choice <= Choice.NONE or choice > Choice.BREAK or age < rules.bind_choice_delay_ticks:
		return false
	var is_a := unit == a
	if (is_a and commit_a >= 0) or (not is_a and commit_b >= 0):
		return false
	var cost := cost_of(choice, rules) * unit.equipment.stamina_cost_mult()
	if unit.stamina.value < cost:
		return false
	unit.stamina.consume(cost)
	if is_a:
		choice_a = choice
		commit_a = age
	else:
		choice_b = choice
		commit_b = age
	unit.bind_choice_made.emit(choice)
	return true


## Whether the bind is to be resolved now: the window is over, or (after the time to read the iron) both have chosen or the first choice is old enough.
func ready(rules: ParryRules) -> bool:
	if ticks_left <= 0:
		return true
	if age < rules.bind_read_ticks:
		return false
	if commit_a >= 0 and commit_b >= 0:
		return true
	var first := commit_a if commit_b < 0 else (commit_b if commit_a < 0 else mini(commit_a, commit_b))
	# The grace runs from the later of the first choice and the end of the reading time: a choice made at once must not shorten what the other has to read.
	return first >= 0 and age - maxi(first, rules.bind_read_ticks) >= rules.commit_grace_ticks


## [result of a, result of b] for the choices and the powers: the whole matrix of the bind (docs/TECH.md 5.13), read from `ParryRules.bind_table`.
## Symmetric by construction: the result of one is the entry of the other read the other way round.
static func results(choice_one: int, choice_two: int, power_one: float, power_two: float, rules: ParryRules) -> Array[int]:
	var table := rules.bind_table
	var first := table[choice_one * 4 + choice_two]
	var second := table[choice_two * 4 + choice_one]
	if first == CONTEST or second == CONTEST:
		return _contest(choice_one, choice_two, power_one, power_two, rules)
	return [first, second]


## The cells where the power decides: a force against a hold (it wins by the margin, else nothing happens), two forces (the stronger wins, a tie locks).
static func _contest(choice_one: int, choice_two: int, power_one: float, power_two: float, rules: ParryRules) -> Array[int]:
	if choice_one == Choice.FORCE and choice_two == Choice.FORCE:
		if absf(power_one - power_two) <= rules.tie_band * maxf(power_one, power_two):
			return [Result.PUSHED_HARD, Result.PUSHED_HARD]
		if power_one > power_two:
			return [Result.STRIKE_FORCED, Result.BEATEN]
		return [Result.BEATEN, Result.STRIKE_FORCED]
	# A force against a hold (either way round).
	if choice_one == Choice.FORCE:
		if power_one >= power_two * rules.force_margin:
			return [Result.STRIKE_FORCED, Result.BEATEN]
	elif power_two >= power_one * rules.force_margin:
		return [Result.BEATEN, Result.STRIKE_FORCED]
	return [Result.PUSHED, Result.PUSHED]
