extends TestSuite
## Phase 3, the bind (docs/TECH.md 5.13, step 4): two blades that meet stay bound for a short window; each fighter chooses by command what comes next
## (force, disengage, break); the matrix of the choices, the window that ends with nobody choosing, the effects, the rules a bind keeps (buttons that mean
## nothing, no stamina back, a death or a stagger frees it) and the same result whatever the order the units tick in.

const SWORD_PATH := "res://game/data/combat/arming_sword.tres"
const RULES_PATH := "res://game/data/combat/parry_rules.tres"
const NONE := Bind.Choice.NONE
const FORCE := Bind.Choice.FORCE
const DISENGAGE := Bind.Choice.DISENGAGE
const BREAK := Bind.Choice.BREAK
## Later than the first ticks of a bind, in which no choice is heard.
const CHOICE_DELAY := 6
const CROSS_DISTANCE := 1.3
const CROSS_SIDE := -0.3
const CROSS_YAW := 0.6
## The distance between the fighters in `_pair` (a test that plays the real distances of the fights changes it and puts it back).
var _distance: float = CROSS_DISTANCE

var fx: Phase2Fixture
var rules: ParryRules
var _lane: int = 0
## The armour `a` wears in the next pairs (null: none).
var _armor_a: ArmorData = null


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	Unit.report_setup_errors = false
	rules = load(RULES_PATH) as ParryRules


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_lane += 1
	return Vector3(-1000.0 + float(_lane % 100) * 20.0, 0.0, 0.0) # stays on the floor (6000 m wide)


class Pair extends RefCounted:
	var a: Unit
	var b: Unit
	var ca: BindTestController
	var cb: BindTestController
	var states_a: Array[int] = []
	var states_b: Array[int] = []
	var ended_a: Array[int] = []
	var ended_b: Array[int] = []
	var started_a: int = 0
	var made_a: Array[int] = []
	var made_b: Array[int] = []
	## The age of the bind when each choice of `a` was taken.
	var made_age_a: Array[int] = []
	var bound_tick: int = -1
	var distance_when_bound: float = 0.0
	var follow_skip_a: int = -1
	var follow_skip_b: int = -1
	var health_a_min: float = 100.0
	var health_b_min: float = 100.0
	## The hits each one took after the bind began: [tick, damage].
	var hits_a: Array = []
	var hits_b: Array = []
	var now: int = 0


## Two heavy blows of the same moment cross, off the line (b `_distance` (1.3 m) away, 0.3 m to the side, turned 0.6 rad: the geometry in which the blades meet
## and nobody is hurt in the very tick): at the normal `overpower_ratio` they bind. Each then makes its choice after its delay (0: none).
## `stamina_a`/`stamina_b` (when given) are the stamina each has left the moment the bind is made.
func _pair(choice_a: int, choice_b: int, delay_a: int = CHOICE_DELAY, delay_b: int = CHOICE_DELAY, ticks: int = 130, order_swapped: bool = false,
		fidget: bool = false, stamina_a: float = -1.0, stamina_b: float = -1.0, id_a: int = 0, id_b: int = 0, army_b: int = 1, ai_b: DuelAIDifficulty = null, ai_seed: int = 1) -> Pair:
	var out := Pair.new()
	var origin := _origin()
	out.ca = BindTestController.new()
	out.ca.attack_at = 2
	out.ca.hold = 40
	out.ca.choice = choice_a
	out.ca.delay = delay_a
	out.ca.fidget = fidget
	if ai_b != null:
		var ai_controller := BindAiTestController.new()
		ai_controller.cfg = ai_b
		ai_controller.rng.seed = ai_seed
		out.cb = ai_controller
	else:
		out.cb = BindTestController.new()
	out.cb.attack_at = 2
	out.cb.hold = 40
	out.cb.choice = choice_b
	out.cb.delay = delay_b
	out.cb.look_yaw = PI + CROSS_YAW
	out.cb.fidget = fidget
	out.a = fx.spawn(origin, 0.0, id_a if id_a > 0 else 10 + _lane * 2, out.ca, 0)
	out.b = fx.spawn(origin + Vector3(CROSS_SIDE, 0.0, -_distance), PI + CROSS_YAW, id_b if id_b > 0 else 11 + _lane * 2, out.cb, army_b)
	out.a.equipment.shield = null
	out.b.equipment.shield = null
	out.a.equipment.armor = _armor_a
	out.a.bind_started.connect(func(_other: Unit, _point: Vector3) -> void: out.started_a += 1)
	out.a.bind_ended.connect(func(result: int) -> void: out.ended_a.append(result))
	out.b.bind_ended.connect(func(result: int) -> void: out.ended_b.append(result))
	out.a.bind_choice_made.connect(func(choice: int) -> void:
		out.made_a.append(choice)
		out.made_age_a.append(out.a.combat.bind.age))
	out.b.bind_choice_made.connect(func(choice: int) -> void: out.made_b.append(choice))
	out.a.hit_received.connect(func(info: HitInfo) -> void: out.hits_a.append([out.now, info.damage_applied]))
	out.b.hit_received.connect(func(info: HitInfo) -> void: out.hits_b.append([out.now, info.damage_applied]))
	var units: Array[Unit] = [out.a, out.b]
	if order_swapped:
		units = [out.b, out.a]
	var was_winding_a := false
	var was_winding_b := false
	for i: int in ticks:
		out.now = i
		fx.step(units, 1)
		out.states_a.append(out.a.combat_state)
		out.states_b.append(out.b.combat_state)
		out.health_a_min = minf(out.health_a_min, out.a.health_value)
		out.health_b_min = minf(out.health_b_min, out.b.health_value)
		if out.bound_tick < 0 and out.a.combat_state == Unit.CombatState.BOUND and out.b.combat_state == Unit.CombatState.BOUND:
			out.bound_tick = i
			out.distance_when_bound = out.a.global_position.distance_to(out.b.global_position)
			# Tired at the moment of the bind (the blows before it need their stamina): the power of the blade falls with it.
			if stamina_a >= 0.0:
				out.a.stamina.value = stamina_a
			if stamina_b >= 0.0:
				out.b.stamina.value = stamina_b
		# The first tick of a blow that a bind gave: how far into its preparation it already is.
		if out.bound_tick >= 0 and out.follow_skip_a < 0 and out.a.combat_state == Unit.CombatState.WINDUP and not was_winding_a and i > out.bound_tick:
			out.follow_skip_a = out.a.combat.state_ticks
		if out.bound_tick >= 0 and out.follow_skip_b < 0 and out.b.combat_state == Unit.CombatState.WINDUP and not was_winding_b and i > out.bound_tick:
			out.follow_skip_b = out.b.combat.state_ticks
		was_winding_a = out.a.combat_state == Unit.CombatState.WINDUP
		was_winding_b = out.b.combat_state == Unit.CombatState.WINDUP
	return out


func _free(pair: Pair) -> void:
	pair.a.free()
	pair.b.free()


# --- The matrix ---------------------------------------------------------------------------------------------------------------------

func test_the_whole_matrix_of_the_choices_is_the_historical_cycle_and_is_symmetric() -> bool:
	var r := Bind.Result
	# The first fighter is 3 times stronger than the second, far over the margin.
	var want := {
		[NONE, NONE]: [r.PUSHED, r.PUSHED],
		[FORCE, NONE]: [r.STRIKE_FORCED, r.BEATEN],
		[NONE, FORCE]: [r.PUSHED, r.PUSHED],
		[FORCE, FORCE]: [r.STRIKE_FORCED, r.BEATEN],
		# Disengaging beats a force (Durchwechseln), a hold beats a disengagement, a force beats a hold.
		[FORCE, DISENGAGE]: [r.BEATEN, r.STRIKE_FAST],
		[DISENGAGE, FORCE]: [r.STRIKE_FAST, r.BEATEN],
		[DISENGAGE, NONE]: [r.BEATEN, r.STRIKE_HELD],
		[NONE, DISENGAGE]: [r.STRIKE_HELD, r.BEATEN],
		[DISENGAGE, DISENGAGE]: [r.STRIKE_FAST, r.STRIKE_FAST],
		# Breaking is safe, and gives the initiative to whoever did not break.
		[FORCE, BREAK]: [r.STRIKE_INITIATIVE, r.RETREAT],
		[BREAK, FORCE]: [r.RETREAT, r.STRIKE_INITIATIVE],
		[DISENGAGE, BREAK]: [r.STRIKE_INITIATIVE, r.RETREAT],
		[BREAK, DISENGAGE]: [r.RETREAT, r.STRIKE_INITIATIVE],
		[BREAK, NONE]: [r.RETREAT, r.STRIKE_INITIATIVE],
		[NONE, BREAK]: [r.STRIKE_INITIATIVE, r.RETREAT],
		[BREAK, BREAK]: [r.RETREAT, r.RETREAT],
	}
	check_eq(want.size(), 16, "all sixteen pairs of choices")
	for key: Array in want.keys():
		check_eq(Array(Bind.results(key[0], key[1], 3.0, 1.0, rules)), want[key], "choices %s" % [key])
	# Symmetry: swapping the two fighters swaps the two results, whatever the powers.
	for one: int in 4:
		for two: int in 4:
			for powers: Array in [[3.0, 1.0], [1.0, 3.0], [1.0, 1.05]]:
				var straight := Bind.results(one, two, powers[0], powers[1], rules)
				var swapped := Bind.results(two, one, powers[1], powers[0], rules)
				check(straight[0] == swapped[1] and straight[1] == swapped[0], "symmetric for %d, %d, %s" % [one, two, powers])
	# Each choice beats one and loses to one (the cycle): force > hold > disengage > force.
	check(Bind.results(FORCE, NONE, 3.0, 1.0, rules)[0] == r.STRIKE_FORCED, "force beats hold")
	check(Bind.results(NONE, DISENGAGE, 1.0, 3.0, rules)[0] == r.STRIKE_HELD, "hold beats disengage, even weaker")
	check(Bind.results(DISENGAGE, FORCE, 1.0, 3.0, rules)[0] == r.STRIKE_FAST, "disengage beats force, even weaker")
	return true


func test_a_force_needs_the_margin_and_two_forces_within_the_band_lock_again() -> bool:
	var r := Bind.Result
	var margin := rules.force_margin
	check_eq(Array(Bind.results(FORCE, NONE, margin * 1.001, 1.0, rules)), [r.STRIKE_FORCED, r.BEATEN], "just over the margin it wins")
	check_eq(Array(Bind.results(FORCE, NONE, margin * 0.999, 1.0, rules)), [r.PUSHED, r.PUSHED], "just under, nobody wins")
	check_eq(Array(Bind.results(FORCE, FORCE, 1.0, 1.0 + rules.tie_band * 0.9, rules)), [r.PUSHED_HARD, r.PUSHED_HARD], "within the band: a tie, they are thrown apart")
	check_eq(Array(Bind.results(FORCE, FORCE, 1.0, 1.5, rules)), [r.BEATEN, r.STRIKE_FORCED], "outside it the stronger wins")
	return true


func test_the_commands_of_a_bind_travel_and_replay() -> bool:
	var cmd := UnitCommand.new()
	cmd.bind_choice = DISENGAGE
	var copy := UnitCommand.from_array(cmd.to_array())
	check(copy != null and copy.bind_choice == DISENGAGE, "bind_choice survives the flat form (the wire, a replay)")
	check_eq(cmd.duplicate_command().bind_choice, DISENGAGE, "and a copy")
	cmd.bind_choice = 9
	cmd.sanitize()
	check_eq(cmd.bind_choice, 3, "a choice out of range is brought back")
	cmd.bind_choice = -4
	cmd.sanitize()
	check_eq(cmd.bind_choice, 0, "and a negative one")
	var raw := cmd.to_array()
	raw[18] = 1.5
	check(UnitCommand.from_array(raw) == null, "a choice that is not a whole number is refused")
	return true


# --- The bind ------------------------------------------------------------------------------------------------------------------------

func test_blades_of_allies_do_not_bind_and_the_blow_stops_on_them() -> bool:
	var foes := _pair(NONE, NONE)
	check(foes.bound_tick >= 0, "enemies meeting here bind (control)")
	var allies := _pair(FORCE, FORCE, CHOICE_DELAY, CHOICE_DELAY, 130, false, false, -1.0, -1.0, 0, 0, 0)
	check_eq(allies.bound_tick, -1, "allies do not bind")
	check_eq(allies.started_a, 0, "no bind_started")
	check_eq(allies.ended_a, [], "no bind to end")
	check(allies.health_a_min >= 100.0 and allies.health_b_min >= 100.0, "and nobody is hurt by an allied blade")
	check_eq(CombatResolver.bind_count(), 0, "nothing in the resolver")
	check(allies.hits_a.is_empty() and allies.hits_b.is_empty(), "no hit received")
	check(not allies.states_a.has(Unit.CombatState.BOUND) and not allies.states_b.has(Unit.CombatState.BOUND), "no unit was ever bound")
	check_eq(allies.made_a, [], "and no choice was ever taken, so none was paid")
	check(allies.a.stamina_value >= foes.a.stamina_value, "the allied crossing costs no parry stamina (%.1f against %.1f)" % [allies.a.stamina_value, foes.a.stamina_value])
	_free(foes)
	_free(allies)
	return true


func test_two_blades_that_meet_bind_both_fighters_and_nothing_else_happens() -> bool:
	var pair := _pair(NONE, NONE)
	check(pair.bound_tick >= 0, "both fighters are bound")
	check_eq(pair.started_a, 1, "bind_started once")
	check(pair.states_a.has(Unit.CombatState.BOUND) and pair.states_b.has(Unit.CombatState.BOUND), "in the state BOUND")
	check(pair.health_a_min >= 100.0 and pair.health_b_min >= 100.0, "nobody is hurt by it")
	_free(pair)
	return true


func test_with_no_choice_the_window_ends_and_they_are_pushed_apart() -> bool:
	var pair := _pair(NONE, NONE)
	var bound := 0
	for state: int in pair.states_a:
		if state == Unit.CombatState.BOUND:
			bound += 1
	check(bound >= rules.bind_window_ticks - 1 and bound <= rules.bind_window_ticks + 2, "the bind lasts the window (%d ticks of %d)" % [bound, rules.bind_window_ticks])
	check_eq(pair.ended_a, [Bind.Result.PUSHED], "both are pushed apart (a)")
	check_eq(pair.ended_b, [Bind.Result.PUSHED], "(b)")
	var apart := pair.a.global_position.distance_to(pair.b.global_position)
	check(apart > pair.distance_when_bound + 0.3, "and further apart than they were (%.2f m after %.2f m)" % [apart, pair.distance_when_bound])
	var struck := 0
	for i: int in range(pair.bound_tick + 1, pair.states_a.size()):
		for state: int in [pair.states_a[i], pair.states_b[i]]:
			if state == Unit.CombatState.WINDUP or state == Unit.CombatState.ACTIVE or state == Unit.CombatState.STAGGERED:
				struck += 1
	check_eq(struck, 0, "and nobody strikes or is staggered after it began")
	check(pair.health_a_min >= 100.0 and pair.health_b_min >= 100.0, "nobody is hurt")
	check_eq(CombatResolver.bind_count(), 0, "the bind is gone")
	_free(pair)
	return true


## What the bind gave to the winner: the damage the beaten took AFTER the bind ended (the blow that follows really lands), and none for the winner.
func _damage_after_bind(pair: Pair, who_is_a: bool) -> float:
	var total := 0.0
	for hit: Array in (pair.hits_a if who_is_a else pair.hits_b):
		if int(hit[0]) > pair.bound_tick:
			total += float(hit[1])
	return total


## One winning cell of the matrix, played both ways round (the winner is `a`, then `b`): the results, the stagger of the beaten, the blow that
## starts ahead and, above all, that this blow HITS the beaten (every choice must be able to win, damage included).
func _check_winning_cell(winner_choice: int, loser_choice: int, winner_result: int, loser_result: int, skip_ticks: int, label: String,
		winner_stamina: float = -1.0, loser_stamina: float = -1.0) -> void:
	for winner_is_a: bool in [true, false]:
		var pair := _pair(winner_choice, loser_choice, CHOICE_DELAY, CHOICE_DELAY, 200, false, false, winner_stamina, loser_stamina) if winner_is_a \
				else _pair(loser_choice, winner_choice, CHOICE_DELAY, CHOICE_DELAY, 200, false, false, loser_stamina, winner_stamina)
		var tag := "%s (winner is %s)" % [label, "a" if winner_is_a else "b"]
		var winner_ended: Array[int] = pair.ended_a if winner_is_a else pair.ended_b
		var loser_ended: Array[int] = pair.ended_b if winner_is_a else pair.ended_a
		var loser_states: Array[int] = pair.states_b if winner_is_a else pair.states_a
		var winner_skip := pair.follow_skip_a if winner_is_a else pair.follow_skip_b
		check_eq(winner_ended, [winner_result], "%s: result of the winner" % tag)
		check_eq(loser_ended, [loser_result], "%s: result of the loser" % tag)
		if loser_result == Bind.Result.BEATEN:
			check(loser_states.has(Unit.CombatState.STAGGERED), "%s: the beaten is staggered" % tag)
		check_eq(winner_skip, skip_ticks, "%s: the blow of the winner starts %d ticks into its preparation" % [tag, skip_ticks])
		var loser_damage := _damage_after_bind(pair, not winner_is_a)
		var winner_damage := _damage_after_bind(pair, winner_is_a)
		check(loser_damage > 0.0, "%s: the follow-up blow HITS the loser (%.1f damage)" % [tag, loser_damage])
		check_eq(winner_damage, 0.0, "%s: and the winner takes nothing" % tag)
		_free(pair)


func test_forcing_against_a_blade_that_holds_beats_it_and_the_blow_that_follows_lands() -> bool:
	# The holder is tired and the forcer fresh: the force has the margin. (At equal power nobody wins: see the next test.)
	_check_winning_cell(FORCE, NONE, Bind.Result.STRIKE_FORCED, Bind.Result.BEATEN, rules.force_skip_ticks, "force over a hold", 100.0, 30.0)
	var pair := _pair(FORCE, NONE, CHOICE_DELAY, CHOICE_DELAY, 130, false, false, 100.0, 30.0)
	check_eq(pair.made_a, [FORCE], "the choice was taken")
	check(pair.a.stamina_value < 100.0, "and the forcer paid for the force")
	var control := _pair(NONE, NONE, CHOICE_DELAY, CHOICE_DELAY, 130, false, false, 100.0, 30.0)
	check(pair.b.stamina_value < control.b.stamina_value - 5.0, "the beaten paid stamina (%.1f left, %.1f if nobody had won)" % [pair.b.stamina_value, control.b.stamina_value])
	_free(control)
	_free(pair)
	return true


func test_a_force_against_an_equal_hold_wins_nothing() -> bool:
	var pair := _pair(FORCE, NONE)
	check_eq(pair.ended_a, [Bind.Result.PUSHED], "same power: nobody beats the other (a)")
	check_eq(pair.ended_b, [Bind.Result.PUSHED], "(b)")
	check(pair.a.stamina_value < 100.0, "but the force was paid")
	_free(pair)
	return true


func test_the_winner_of_a_bind_steps_in_and_his_blow_lands_at_the_distances_binds_really_start_from() -> bool:
	# Two swords that reach 1.4 m bind when the fighters are 1.5 to 1.8 m apart (21 binds of 22 in the duels of AIs): the blow that a won bind gives would fall short
	# if the winner waited, so it follows with a step (`follow_step`, the *Nachreisen*). Every winning cell, at 1.6 and 1.7 m, and the step is what makes it land.
	for distance: float in [1.6, 1.7]:
		_distance = distance
		_check_winning_cell(FORCE, NONE, Bind.Result.STRIKE_FORCED, Bind.Result.BEATEN, rules.force_skip_ticks, "force over a hold at %.1f m" % distance, 100.0, 30.0)
		_check_winning_cell(NONE, DISENGAGE, Bind.Result.STRIKE_HELD, Bind.Result.BEATEN, rules.hold_skip_ticks, "hold over a disengagement at %.1f m" % distance)
		_check_winning_cell(DISENGAGE, FORCE, Bind.Result.STRIKE_FAST, Bind.Result.BEATEN, rules.disengage_skip_ticks, "disengagement over a force at %.1f m" % distance)
	_distance = CROSS_DISTANCE
	return true


func test_holding_beats_a_disengagement_and_the_blow_that_follows_lands() -> bool:
	_check_winning_cell(NONE, DISENGAGE, Bind.Result.STRIKE_HELD, Bind.Result.BEATEN, rules.hold_skip_ticks, "hold over a disengagement")
	return true


func test_disengaging_beats_a_force_and_the_blow_that_follows_lands() -> bool:
	_check_winning_cell(DISENGAGE, FORCE, Bind.Result.STRIKE_FAST, Bind.Result.BEATEN, rules.disengage_skip_ticks, "disengagement over a force")
	# A strong forcer is still beaten: the disengagement does not depend on the power.
	var pair := _pair(DISENGAGE, FORCE, CHOICE_DELAY, CHOICE_DELAY, 200, false, false, 30.0, 100.0)
	check_eq(pair.ended_a, [Bind.Result.STRIKE_FAST], "even tired, against a stronger blade")
	check(_damage_after_bind(pair, false) > 0.0, "and the blow lands")
	_free(pair)
	return true


func test_the_blade_of_the_other_no_longer_stops_the_blow_that_follows_a_disengagement() -> bool:
	var pair := _pair(DISENGAGE, FORCE)
	check_eq(pair.a.combat.blade_ignore_id, pair.b.get_instance_id(), "the blow of the winner ignores the blade it just left")
	check_eq(pair.b.combat.blade_ignore_id, 0, "and the other has no such thing")
	_free(pair)
	return true


func test_breaking_steps_back_and_gives_the_initiative_to_the_other() -> bool:
	var pair := _pair(BREAK, NONE)
	check_eq(pair.ended_a, [Bind.Result.RETREAT], "the one who breaks steps back")
	check_eq(pair.ended_b, [Bind.Result.STRIKE_INITIATIVE], "the other has the initiative")
	var apart := pair.a.global_position.distance_to(pair.b.global_position)
	check(apart > pair.distance_when_bound + 0.3, "the distance grows (%.2f m from %.2f m)" % [apart, pair.distance_when_bound])
	check(pair.states_a.has(Unit.CombatState.STAGGERED), "the one who broke is out of tempo for a while")
	check(not pair.states_b.has(Unit.CombatState.STAGGERED), "and the other is not")
	check_eq(pair.follow_skip_b, -1, "the initiative is not a blow: nothing is started for the other")
	check_eq(pair.follow_skip_a, -1, "and the one who broke does not strike")
	check(pair.hits_a.is_empty() and pair.hits_b.is_empty(), "nobody is hurt: the fighter chooses what he does with it")
	check(rules.break_stamina > 6.0, "breaking costs more than the 6 it once did (%.0f)" % rules.break_stamina)
	_free(pair)
	return true


func test_after_a_break_the_one_with_the_initiative_can_follow_and_strike_and_the_one_who_broke_cannot_flip_it() -> bool:
	# a breaks; b follows after (a light blow pressed after the bind, with a step); a hammers the attack button from the end of the bind.
	var pair := _pair_after_break(true, true)
	var hit_at: int = pair.hits_a[0][0] if not pair.hits_a.is_empty() else -1
	check(hit_at >= 0, "the fighter with the initiative hits the one who broke")
	check(pair.hits_b.is_empty(), "and the one who broke does not hit him back: he cannot flip the initiative")
	check(pair.follow_skip_b >= rules.initiative_skip_ticks, "the blow starts ahead in its preparation (%d)" % pair.follow_skip_b)
	var stagger_from := pair.states_a.find(Unit.CombatState.STAGGERED, pair.bound_tick)
	var windup_from := pair.states_a.find(Unit.CombatState.WINDUP, stagger_from)
	check(stagger_from > 0 and windup_from - stagger_from >= rules.break_recover_ticks, "the one who broke cannot start a blow before his recovery is over (%d ticks)" % (windup_from - stagger_from))
	check(hit_at < windup_from, "and the other's blow lands before his own is even begun (tick %d, his windup at %d)" % [hit_at, windup_from])
	_free(pair)
	# The same without the follow (b returns to guard): nobody is hurt, nobody strikes.
	var calm := _pair_after_break(false, false)
	check(calm.hits_a.is_empty() and calm.hits_b.is_empty(), "if the fighter with the initiative does not follow, nothing happens")
	check_eq(calm.follow_skip_b, -1, "his blow is not started for him")
	_free(calm)
	# The one who broke, free again (no hammering before the end of his recovery), may strike: the initiative was a lead, not a lock.
	check(rules.break_recover_ticks < rules.initiative_ticks, "the window of the initiative outlasts the recovery of the one who broke")
	return true


func test_a_fighter_who_is_struck_loses_the_initiative_he_held() -> bool:
	var fighter := fx.spawn(_origin(), 0.0, 90, null, 0)
	fighter.combat.initiative_ticks_left = rules.initiative_ticks
	fighter.combat._stagger(10)
	check_eq(fighter.combat.initiative_ticks_left, 0, "the lead in time is lost with the blow received (or the loss of tempo)")
	fighter.free()
	return true


## a breaks; b follows after (`follow`: presses a light blow in the window); a hammers attack from the end of the bind (`hammer`).
func _pair_after_break(follow: bool, hammer: bool) -> Pair:
	# Built by hand: `_pair` cannot give the controllers the extra behaviour, so the same set-up is made here.
	var origin := _origin()
	var out := Pair.new()
	out.ca = BindTestController.new()
	out.ca.attack_at = 2
	out.ca.hold = 40
	out.ca.choice = BREAK
	out.ca.delay = CHOICE_DELAY
	out.ca.spam_after_bind = hammer
	out.cb = BindTestController.new()
	out.cb.attack_at = 2
	out.cb.hold = 40
	out.cb.choice = NONE
	out.cb.look_yaw = PI + CROSS_YAW
	out.cb.aim_after_bind = atan2(CROSS_SIDE, -CROSS_DISTANCE) + TAU # once the bind is over he faces the one who broke
	out.cb.follow_after = 2 if follow else -1
	out.a = fx.spawn(origin, 0.0, 10 + _lane * 2, out.ca, 0)
	out.b = fx.spawn(origin + Vector3(CROSS_SIDE, 0.0, -_distance), PI + CROSS_YAW, 11 + _lane * 2, out.cb, 1)
	out.a.equipment.shield = null
	out.b.equipment.shield = null
	out.a.hit_received.connect(func(info: HitInfo) -> void: out.hits_a.append([out.now, info.damage_applied]))
	out.b.hit_received.connect(func(info: HitInfo) -> void: out.hits_b.append([out.now, info.damage_applied]))
	var units: Array[Unit] = [out.a, out.b]
	var was_winding_a := false
	var was_winding_b := false
	for i: int in 200:
		out.now = i
		fx.step(units, 1)
		out.states_a.append(out.a.combat_state)
		out.states_b.append(out.b.combat_state)
		if out.bound_tick < 0 and out.a.combat_state == Unit.CombatState.BOUND and out.b.combat_state == Unit.CombatState.BOUND:
			out.bound_tick = i
		if out.bound_tick >= 0 and out.follow_skip_a < 0 and out.a.combat_state == Unit.CombatState.WINDUP and not was_winding_a and i > out.bound_tick and out.a.combat.bind == null:
			out.follow_skip_a = out.a.combat.state_ticks
		if out.bound_tick >= 0 and out.follow_skip_b < 0 and out.b.combat_state == Unit.CombatState.WINDUP and not was_winding_b and i > out.bound_tick and out.b.combat.bind == null:
			out.follow_skip_b = out.b.combat.state_ticks
		was_winding_a = out.a.combat_state == Unit.CombatState.WINDUP
		was_winding_b = out.b.combat_state == Unit.CombatState.WINDUP
	return out


func test_a_break_met_by_a_force_or_a_disengagement_gives_the_initiative_too() -> bool:
	for other: int in [FORCE, DISENGAGE]:
		var pair := _pair(BREAK, other)
		check_eq(pair.ended_a, [Bind.Result.RETREAT], "break against %d: steps back" % other)
		check_eq(pair.ended_b, [Bind.Result.STRIKE_INITIATIVE], "and the other has the initiative")
		_free(pair)
	return true


func test_two_disengagements_trade_blows_and_two_breaks_part_them() -> bool:
	var trade := _pair(DISENGAGE, DISENGAGE)
	check_eq(trade.ended_a, [Bind.Result.STRIKE_FAST], "both slip")
	check_eq(trade.ended_b, [Bind.Result.STRIKE_FAST], "both slip (b)")
	check(trade.follow_skip_a == rules.disengage_skip_ticks and trade.follow_skip_b == rules.disengage_skip_ticks, "both blows start ahead")
	_free(trade)
	var part := _pair(BREAK, BREAK)
	check_eq(part.ended_a, [Bind.Result.RETREAT], "both step back")
	var apart := part.a.global_position.distance_to(part.b.global_position)
	check(apart > part.distance_when_bound + 0.8, "twice as far apart (%.2f m from %.2f m)" % [apart, part.distance_when_bound])
	_free(part)
	return true


func test_a_choice_costs_stamina_and_the_cost_follows_the_equipment() -> bool:
	for choice: int in [FORCE, DISENGAGE, BREAK]:
		var with_choice := _pair(choice, NONE)
		var without := _pair(NONE, NONE)
		var spent := without.a.stamina_value - with_choice.a.stamina_value
		check(spent > 0.5 * Bind.cost_of(choice, rules), "choice %d has a cost (%.1f)" % [choice, spent])
		_free(with_choice)
		_free(without)
	return true


func test_the_cost_of_a_choice_follows_the_armour_worn() -> bool:
	# Two breaks cost nothing else than the break itself; the armour that tires (stamina_cost_mult) makes it dearer.
	var spent: Array[float] = []
	for armor_path: String in ["", "res://game/data/combat/plate_full.tres"]:
		_armor_a = load(armor_path) as ArmorData if armor_path != "" else null
		var with_break := _pair(BREAK, BREAK, CHOICE_DELAY, CHOICE_DELAY, 64, false, false, 100.0, 100.0)
		var without := _pair(NONE, NONE, CHOICE_DELAY, CHOICE_DELAY, 64, false, false, 100.0, 100.0)
		spent.append(without.a.stamina_value - with_break.a.stamina_value)
		_free(with_break)
		_free(without)
	_armor_a = null
	var mult := (load("res://game/data/combat/plate_full.tres") as ArmorData).stamina_cost_mult
	check(mult > 1.1, "the full plate tires (x%.2f)" % mult)
	check(absf(spent[0] - rules.break_stamina) < 1.0, "a break costs its rule bare (%.1f of %.1f)" % [spent[0], rules.break_stamina])
	check(absf(spent[1] - rules.break_stamina * mult) < 1.0, "and the armour's multiplier more in plate (%.1f of %.1f)" % [spent[1], rules.break_stamina * mult])
	return true


func test_a_force_met_with_a_choice_made_early_is_resolved_early() -> bool:
	# Both have chosen: the bind is resolved at once (after the reading time), not after the grace that waits for a slow second choice.
	var pair := _pair(BREAK, BREAK, CHOICE_DELAY, CHOICE_DELAY + 1)
	var ended_at := -1
	for i: int in range(pair.bound_tick + 1, pair.states_a.size()):
		if pair.states_a[i] != Unit.CombatState.BOUND:
			ended_at = i - pair.bound_tick
			break
	check(ended_at > 0, "it ended")
	check(ended_at <= rules.bind_read_ticks + 3, "two early choices end it right after the reading time (%d ticks, reading %d)" % [ended_at, rules.bind_read_ticks])
	check(ended_at < CHOICE_DELAY + rules.commit_grace_ticks, "well before the grace of the first one would have ended it (%d)" % (CHOICE_DELAY + rules.commit_grace_ticks))
	_free(pair)
	return true


func test_a_failed_force_costs_more_than_a_force() -> bool:
	var pair := _pair(FORCE, NONE)
	var plain := _pair(NONE, NONE)
	var extra := plain.a.stamina_value - pair.a.stamina_value
	check(extra >= rules.force_stamina + rules.failed_force_stamina - 1.0, "a force that wins nothing paid the surcharge too (%.1f)" % extra)
	_free(pair)
	_free(plain)
	return true


func test_the_first_choice_is_the_only_one_and_a_late_second_one_is_not_heard() -> bool:
	# `a` chooses disengage at once, then (the controller keeps asking) nothing else counts; b forces far too late (past the grace).
	var pair := _pair(DISENGAGE, FORCE, rules.bind_read_ticks, rules.bind_read_ticks + rules.commit_grace_ticks + 8)
	check_eq(pair.made_a, [DISENGAGE], "a fighter's choice is taken once, however many times the command repeats it")
	check_eq(pair.made_b, [], "the late force is not even taken")
	check_eq(pair.ended_a, [Bind.Result.BEATEN], "the resolution does not wait for the slow one: he who held, and was left, wins (a is beaten)")
	check_eq(pair.ended_b, [Bind.Result.STRIKE_HELD], "he held, and the other left the iron: his blow follows (b)")
	_free(pair)
	return true


func test_the_grace_runs_from_the_end_of_the_reading_when_the_first_choice_is_earlier() -> bool:
	# a presses at once (heard at the first tick it can be); b waits for the end of the reading and presses a little before the
	# grace is over, counted from the end of the reading: his choice must still be heard, whatever the early press of the other.
	var read: int = rules.bind_read_ticks
	# A press at `delay` is taken one tick later (the command is read, then the choice stored), so a first choice at the end of the reading
	# (age `read`) is one tick younger than the reading: the last press heard is two ticks before read + grace.
	var inside := _pair(DISENGAGE, FORCE, CHOICE_DELAY, read + rules.commit_grace_ticks - 2)
	check_eq(inside.made_b, [FORCE], "the reading time is not part of the grace of an early press: the late force is heard")
	check_eq(inside.ended_a, [Bind.Result.STRIKE_FAST], "and the two choices resolve together (a)")
	_free(inside)
	var edge := _pair(DISENGAGE, FORCE, CHOICE_DELAY, read + rules.commit_grace_ticks - 1)
	check_eq(edge.made_b, [], "one tick later he is out of time")
	_free(edge)
	return true


func test_a_human_who_presses_very_early_does_not_deprive_the_ai_of_its_choice() -> bool:
	# The human forces from the first tick it can be heard (the press is asked at ticks 1 to 8); the AI reads for 12 to 20 ticks.
	# Counted from the human's press the AI would be out of time (easy: 20 > 4 + 12); counted from the end of the reading it is heard.
	var heard := 0
	var chose_something := 0
	for level: String in ["easy", "normal", "hard"]:
		var cfg := load("res://game/data/ai/duel_ai_%s.tres" % level) as DuelAIDifficulty
		for press: int in range(1, 9):
			for ai_seed: int in [1, 2, 3, 4]:
				var pair := _pair(FORCE, NONE, press, 0, 80, false, false, -1.0, -1.0, 0, 0, 1, cfg, ai_seed)
				var ai: DuelBind = (pair.cb as BindAiTestController).ai
				check(ai._decided, "%s decides (human press at %d, seed %d)" % [level, press, ai_seed])
				if ai._choice != NONE:
					chose_something += 1
					if pair.made_b == [ai._choice]:
						heard += 1
					else:
						check(false, "%s: his choice %d is heard (human press at %d, seed %d): made %s" % [level, ai._choice, press, ai_seed, pair.made_b])
				_free(pair)
	check(chose_something > 30, "the AI really chose something in most cases (%d of 96)" % chose_something)
	check_eq(heard, chose_something, "and every one of its choices was heard")
	return true


func test_a_choice_just_inside_the_grace_is_simultaneous_and_one_tick_later_is_not() -> bool:
	var inside := _pair(DISENGAGE, FORCE, rules.bind_read_ticks, rules.bind_read_ticks + rules.commit_grace_ticks - 1)
	check_eq(inside.ended_a, [Bind.Result.STRIKE_FAST], "the force a little after the disengagement still counts (a)")
	check_eq(inside.ended_b, [Bind.Result.BEATEN], "and is beaten by it (b)")
	_free(inside)
	var edge := _pair(DISENGAGE, FORCE, rules.bind_read_ticks, rules.bind_read_ticks + rules.commit_grace_ticks)
	# The grace runs from the later of the first choice and the end of the reading time: the first choice is made at the end of the
	# reading, the two choices are `grace` ticks apart, so the resolution comes before the second is heard.
	check_eq(edge.made_b, [], "at exactly the grace he is out of time: the force is not taken")
	check_eq(edge.ended_b, [Bind.Result.STRIKE_HELD], "and he held, so the other left a hold: he strikes")
	_free(edge)
	var past := _pair(DISENGAGE, FORCE, rules.bind_read_ticks, rules.bind_read_ticks + rules.commit_grace_ticks + 1)
	check_eq(past.made_b, [], "one tick later he is out of time: his force is not taken")
	check_eq(past.ended_b, [Bind.Result.STRIKE_HELD], "he held")
	_free(past)
	return true


func test_a_choice_in_the_first_ticks_is_not_heard_so_hammering_a_button_forces_nothing() -> bool:
	# The controller asks for the force at every tick from the first one of the bind.
	var pair := _pair(FORCE, NONE, 0, 0)
	check_eq(pair.made_a, [FORCE], "the choice is taken, once")
	check_eq(pair.made_age_a, [rules.bind_choice_delay_ticks], "at the first tick that is heard, not before")
	_free(pair)
	return true


func test_nothing_is_resolved_before_the_time_to_read_the_iron() -> bool:
	var pair := _pair(FORCE, FORCE, 0, 0, 200, false, false, -1.0, -1.0)
	var first_bound: int = pair.bound_tick
	var ended_at := -1
	for i: int in pair.states_a.size():
		if i > first_bound and pair.states_a[i] != Unit.CombatState.BOUND:
			ended_at = i
			break
	check(first_bound > 0 and ended_at > 0, "the pair bound and was freed")
	check(ended_at - first_bound >= rules.bind_read_ticks, "even two instant choices wait for the reading time (%d ticks, minimum %d)" % [ended_at - first_bound, rules.bind_read_ticks])
	_free(pair)
	return true


func test_a_choice_the_stamina_cannot_pay_is_not_taken() -> bool:
	var pair := _pair(FORCE, NONE, CHOICE_DELAY, CHOICE_DELAY, 130, false, false, 6.0)
	check_eq(pair.made_a, [], "too little stamina for it: the force is not made")
	check_eq(pair.ended_a, [Bind.Result.PUSHED], "the window ends and they are pushed apart")
	_free(pair)
	return true


func test_the_buttons_of_a_blow_a_dodge_and_a_jump_mean_nothing_in_a_bind() -> bool:
	var pair := _pair(NONE, NONE, CHOICE_DELAY, CHOICE_DELAY, 130, false, true)
	var bound := 0
	for state: int in pair.states_a:
		if state == Unit.CombatState.BOUND:
			bound += 1
	check(bound >= rules.bind_window_ticks - 1, "pressing attack, dodge and jump does not leave the bind (%d ticks)" % bound)
	check_eq(pair.ended_a, [Bind.Result.PUSHED], "and the window ends as it does")
	_free(pair)
	return true


func test_a_button_pressed_in_a_bind_is_not_remembered_when_it_ends() -> bool:
	# A press of the blow (or the dodge) in a bind is not kept for later: nothing starts by itself when the window is over.
	var pair := _pair(NONE, NONE, CHOICE_DELAY, CHOICE_DELAY, 130, false, true)
	var last_bound := -1
	for i: int in pair.states_a.size():
		if pair.states_a[i] == Unit.CombatState.BOUND:
			last_bound = i
	check(last_bound > 0, "the pair was bound")
	for i: int in range(last_bound + 1, mini(last_bound + 14, pair.states_a.size())):
		var state: int = pair.states_a[i]
		check(state != Unit.CombatState.WINDUP and state != Unit.CombatState.ACTIVE and state != Unit.CombatState.DODGING, "tick +%d after the bind: state %d is not a remembered blow or dodge" % [i - last_bound, state])
	_free(pair)
	return true


func test_a_bound_fighter_walks_at_a_fifth_of_his_pace() -> bool:
	var probe := _pair(NONE, NONE)
	var bound_tick := probe.bound_tick
	_free(probe)
	check(bound_tick > 0, "the probe pair binds")
	var pair := _pair(NONE, NONE, CHOICE_DELAY, CHOICE_DELAY, bound_tick + 4)
	pair.ca.walk = Vector2(1.0, 0.0)
	check_eq(pair.a.combat_state, Unit.CombatState.BOUND, "bound")
	var units: Array[Unit] = [pair.a, pair.b]
	var before := pair.a.global_position
	fx.step(units, 6)
	var walked := pair.a.global_position.distance_to(before)
	var free_pace := pair.a.stats.walk_speed * 6.0 * Unit.TICK_DELTA
	check(walked > 0.0, "he still moves a little (%.3f m)" % walked)
	check(walked < free_pace * 0.5, "but at a slow pace, that of the bind (%.3f m in 6 ticks, free: %.3f m)" % [walked, free_pace])
	_free(pair)
	return true


func test_no_stamina_comes_back_in_a_bind() -> bool:
	var origin := _origin()
	var unit := fx.spawn(origin, 0.0, 800 + _lane, null, 0)
	var units: Array[Unit] = [unit]
	fx.step(units, 2)
	unit.stamina.consume(50.0)
	unit.stamina._ticks_since_use = 1000 # long enough for the regeneration to be on
	var before := unit.stamina.value
	fx.step(units, 5)
	check(unit.stamina.value > before, "a rested unit gets its stamina back")
	unit.stamina.consume(50.0)
	unit.stamina._ticks_since_use = 1000
	unit.combat.state = Unit.CombatState.BOUND
	var held := unit.stamina.value
	unit.stamina.tick()
	check_eq(unit.stamina.value, held, "nothing comes back while the blades are bound")
	unit.combat.state = Unit.CombatState.IDLE
	unit.free()
	return true


func test_the_same_bind_whatever_the_order_the_units_tick_in() -> bool:
	var one := _pair(DISENGAGE, FORCE, 3, 4, 130, false)
	var two := _pair(DISENGAGE, FORCE, 3, 4, 130, true)
	check_eq(one.ended_a, two.ended_a, "the same result for a")
	check_eq(one.ended_b, two.ended_b, "and for b")
	check_eq(one.bound_tick, two.bound_tick, "bound at the same tick")
	check_eq(one.states_a, two.states_a, "the same states for a, tick for tick")
	check_eq(one.states_b, two.states_b, "and for b")
	check_eq(snappedf(one.a.stamina_value, 0.0001), snappedf(two.a.stamina_value, 0.0001), "the same stamina")
	_free(one)
	_free(two)
	return true


## Two blows cross (light or heavy, many places and timings): returns what happened to the physical fighter P and Q, whichever ids they carry.
func _crossing(distance: float, side: float, yaw: float, hold_p: int, hold_q: int, at_q: int, id_p: int, id_q: int) -> Array:
	var origin := _origin()
	var p := fx.spawn(origin, 0.0, id_p, ScriptedController.new().attack(60, hold_p), 0)
	var q := fx.spawn(origin + Vector3(side, 0.0, -distance), PI + yaw, id_q, ScriptedController.new().look(0, PI + yaw).attack(at_q, hold_q), 1)
	p.equipment.shield = null
	q.equipment.shield = null
	var bound := [false]
	p.bind_started.connect(func(_o: Unit, _pt: Vector3) -> void: bound[0] = true)
	var units: Array[Unit] = [p, q]
	fx.step(units, 130)
	# The damage taken, not the health left: another suite may have left the shared default stats with another maximum.
	var out := [bound[0], snappedf(p.health.max_value - p.health_value, 0.1), snappedf(q.health.max_value - q.health_value, 0.1), snappedf(p.stamina_value, 0.1), snappedf(q.stamina_value, 0.1)]
	p.free()
	q.free()
	CombatResolver.reset()
	return out


func test_blows_that_cross_give_the_same_result_whichever_unit_ids_the_fighters_carry() -> bool:
	var scenarios := 0
	var with_effect := 0
	var binds := 0
	# [hold of P, hold of Q, tick at which Q strikes]: P strikes at tick 60 (a heavy blow is 32 ticks longer to land than a light one).
	var timings: Array = [[1, 1, 60], [1, 1, 58], [40, 40, 60], [40, 1, 92], [1, 40, 28], [1, 40, 26], [1, 40, 30]]
	for distance: float in [1.2, 1.4, 1.8]:
		for side: float in [-0.3, 0.6]:
			for yaw: float in [-0.3, 0.0, 0.3]:
				for timing: Array in timings:
					var at_q: int = timing[2]
					var straight := _crossing(distance, side, yaw, timing[0], timing[1], at_q, 10, 11)
					var swapped := _crossing(distance, side, yaw, timing[0], timing[1], at_q, 11, 10)
					scenarios += 1
					if straight[1] > 0.0 or straight[2] > 0.0 or straight[0]:
						with_effect += 1
					if straight[0]:
						binds += 1
					check_eq(swapped, straight, "d %.1f side %.1f yaw %.1f blows %s: the same with the ids swapped" % [distance, side, yaw, timing])
	check(with_effect > scenarios / 2, "the sample means something: %d of %d scenarios have an effect" % [with_effect, scenarios])
	check(binds >= 3, "and has binds in it (%d)" % binds)
	return true


func test_at_the_same_sub_step_a_meeting_of_blades_comes_before_a_blow_on_the_body() -> bool:
	# The order is shield, blade, body (TECH 5.13), at the same sub-step of the swing, wherever in the tick it is found: the example of the second
	# review (light blows, Q two ticks early, 0.6 m to the side, turned -0.3 rad; at 1.4 m for the first sword, 1.2 m for the modelled one, 13.5 cm shorter): the blades meet, the body is not hit first.
	var result := _crossing(1.2, -0.6, -0.3, 1, 1, 58, 10, 11)
	check(result[0], "the blades bind (%s)" % [result])
	check_eq(result[2], 0.0, "and the fighter whose blade met the other is not hit in the same sub-step")
	var swapped := _crossing(1.2, -0.6, -0.3, 1, 1, 58, 11, 10)
	check_eq(swapped, result, "the same with the ids swapped")
	return true


func test_two_blows_that_cross_meet_once_whatever_the_outcome() -> bool:
	# One meeting per pair and per round, and one per pair and per swing, however it ends (bind, one carried away): a pair found from both of its units
	# would be judged twice, and blades that stay over each other would meet again at every tick.
	var seen_outcomes := {}
	var duplicates := 0
	var met_again := 0
	var contacts_total := 0
	for distance: float in [1.6, 2.0]:
		for side: float in [-0.6, -0.3, 0.3, 0.6]:
			for yaw: float in [-0.3, 0.0, 0.3]:
				for timing: Array in [[1, 1, 60], [1, 1, 62], [40, 1, 90], [1, 40, 30], [40, 40, 60]]:
					var origin := _origin()
					var p := fx.spawn(origin, 0.0, 10, ScriptedController.new().attack(60, timing[0]), 0)
					var q := fx.spawn(origin + Vector3(side, 0.0, -distance), PI + yaw, 11, ScriptedController.new().look(0, PI + yaw).attack(timing[2], timing[1]), 1)
					p.equipment.shield = null
					q.equipment.shield = null
					var units: Array[Unit] = [p, q]
					var in_scenario := 0
					for tick: int in 130:
						fx.step(units, 1)
						if MeleeSweep.blade_contacts.size() > 1:
							duplicates += 1
						for contact: BladeContact in MeleeSweep.blade_contacts:
							contacts_total += 1
							in_scenario += 1
							seen_outcomes[contact.outcome] = true
					if in_scenario > 1:
						met_again += 1
					p.free()
					q.free()
					CombatResolver.reset()
	check_eq(duplicates, 0, "never two contacts for the same pair in a round")
	check_eq(met_again, 0, "and the same two blows meet only once in all their swing")
	check(contacts_total > 10, "the sample has meetings in it (%d)" % contacts_total)
	check(seen_outcomes.has(ParryJudge.Outcome.OVERPOWER) and seen_outcomes.has(ParryJudge.Outcome.BIND), "and both a carried-away blade and a bind")
	return true


## Two fighters 1.6 m apart (a heavy blow of `a`; `b` strikes too or holds a sword guard); a wall between them if `walled`. Returns the blade meetings
## (contacts) and whether they bound.
func _meeting(b_strikes: bool, walled: bool) -> Dictionary:
	var origin := _origin()
	var wall: StaticBody3D = null
	if walled:
		wall = StaticBody3D.new()
		wall.collision_layer = 1
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(6.0, 3.0, 0.1)
		shape.shape = box
		wall.add_child(shape)
		wall.position = origin + Vector3(0.0, 1.5, -0.3)
		fx.root.add_child(wall)
		await tree.physics_frame
		await tree.physics_frame
	var ca := BindTestController.new()
	ca.attack_at = 2
	ca.hold = 40
	var cb := BindTestController.new()
	cb.look_yaw = PI + (CROSS_YAW if b_strikes else 0.0)
	if b_strikes:
		cb.attack_at = 2
		cb.hold = 40
	else:
		cb.guard = true
	var a := fx.spawn(origin, 0.0, 10, ca, 0)
	var b := fx.spawn(origin + (Vector3(CROSS_SIDE, 0.0, -CROSS_DISTANCE) if b_strikes else Vector3(0.0, 0.0, -CROSS_DISTANCE)), PI + (CROSS_YAW if b_strikes else 0.0), 11, cb, 1)
	a.equipment.shield = null
	b.equipment.shield = null
	var out := {"contacts": 0, "bound": false}
	a.bind_started.connect(func(_o: Unit, _p: Vector3) -> void: out["bound"] = true)
	var units: Array[Unit] = [a, b]
	for tick: int in 80:
		fx.step(units, 1)
		out["contacts"] += MeleeSweep.blade_contacts.size()
	a.free()
	b.free()
	if wall != null:
		wall.free()
	CombatResolver.reset()
	return out


func test_a_wall_between_two_blades_that_cross_or_a_blade_and_a_guard_stops_the_meeting() -> bool:
	var open_cross: Dictionary = await _meeting(true, false)
	check(open_cross["bound"] and open_cross["contacts"] > 0, "control: two crossing blows with nothing between them bind (%s)" % [open_cross])
	var walled_cross: Dictionary = await _meeting(true, true)
	check(not walled_cross["bound"] and walled_cross["contacts"] == 0, "a wall between them: the blades do not meet through it (%s)" % [walled_cross])
	var open_guard: Dictionary = await _meeting(false, false)
	check(open_guard["contacts"] > 0, "control: a blow on a sword guard meets it (%s)" % [open_guard])
	var walled_guard: Dictionary = await _meeting(false, true)
	check(walled_guard["contacts"] == 0 and not walled_guard["bound"], "a wall between the blow and the guard: no meeting (%s)" % [walled_guard])
	return true


func test_a_blow_on_the_blade_of_an_ally_stops_there_and_hurts_nobody() -> bool:
	# `b` holds a sword guard in the line of the blow of `a`, both of the same army: the blade stops the blow, nothing binds, nobody pays or is hurt.
	var origin := _origin()
	var ca := BindTestController.new()
	ca.attack_at = 2
	ca.hold = 40
	var cb := BindTestController.new()
	cb.guard = true
	cb.look_yaw = PI
	var a := fx.spawn(origin, 0.0, 10, ca, 0)
	var b := fx.spawn(origin + Vector3(0.0, 0.0, -CROSS_DISTANCE), PI, 11, cb, 0)
	a.equipment.shield = null
	b.equipment.shield = null
	var bound := [false]
	a.bind_started.connect(func(_o: Unit, _p: Vector3) -> void: bound[0] = true)
	var units: Array[Unit] = [a, b]
	var hurt := 0.0
	for tick: int in 90:
		fx.step(units, 1)
		hurt = maxf(hurt, (a.health.max_value - a.health_value) + (b.health.max_value - b.health_value))
	check(not bound[0], "no bind between allies")
	check_eq(hurt, 0.0, "and the blow was stopped on the allied blade, not carried through to the body")
	a.free()
	b.free()
	CombatResolver.reset()
	return true


func test_a_death_frees_the_bind() -> bool:
	var origin := _origin()
	var ca := BindTestController.new()
	ca.attack_at = 2
	ca.hold = 40
	var cb := BindTestController.new()
	cb.attack_at = 2
	cb.hold = 40
	cb.look_yaw = PI + CROSS_YAW
	var a := fx.spawn(origin, 0.0, 10 + _lane * 2, ca, 0)
	var b := fx.spawn(origin + Vector3(CROSS_SIDE, 0.0, -CROSS_DISTANCE), PI + CROSS_YAW, 11 + _lane * 2, cb, 1)
	a.equipment.shield = null
	b.equipment.shield = null
	var units: Array[Unit] = [a, b]
	var ticks := 0
	while ticks < 120 and not (a.combat_state == Unit.CombatState.BOUND and b.combat_state == Unit.CombatState.BOUND):
		fx.step(units, 1)
		ticks += 1
	check(a.combat_state == Unit.CombatState.BOUND, "bound before it is cut short")
	var ended_a: Array[int] = []
	var ended_b: Array[int] = []
	a.bind_ended.connect(func(result: int) -> void: ended_a.append(result))
	b.bind_ended.connect(func(result: int) -> void: ended_b.append(result))
	a.combat.kill()
	fx.step(units, 3)
	check_eq(ended_a, [Bind.Result.STAND], "the one who died tells the bind is over (the HUD, the arm and the sparks hold nothing of it)")
	check_eq(ended_b, [Bind.Result.STAND], "and so does the survivor")
	check_eq(b.combat.bind, null, "the survivor has no bind any more")
	check(b.combat_state != Unit.CombatState.BOUND, "and is free (%d)" % b.combat_state)
	check_eq(CombatResolver.bind_count(), 0, "nothing is left in the resolver")
	a.free()
	b.free()
	return true



## The lowest share of its force each blow kept while two blows crossed (P, Q): 1.0 is a blow that went through nothing.
func _crossing_mult(distance: float, side: float, yaw: float, hold_p: int, hold_q: int, at_q: int, id_p: int, id_q: int) -> Array:
	var origin := _origin()
	var p := fx.spawn(origin, 0.0, id_p, ScriptedController.new().attack(60, hold_p), 0)
	var q := fx.spawn(origin + Vector3(side, 0.0, -distance), PI + yaw, id_q, ScriptedController.new().look(0, PI + yaw).attack(at_q, hold_q), 1)
	p.equipment.shield = null
	q.equipment.shield = null
	var bound := [false]
	p.bind_started.connect(func(_o: Unit, _pt: Vector3) -> void: bound[0] = true)
	var units: Array[Unit] = [p, q]
	var lowest := [1.0, 1.0]
	for i: int in 130:
		fx.step(units, 1)
		if p.combat_state == Unit.CombatState.ACTIVE:
			lowest[0] = minf(lowest[0], p.combat.blow_mult)
		if q.combat_state == Unit.CombatState.ACTIVE:
			lowest[1] = minf(lowest[1], q.combat.blow_mult)
	p.free()
	q.free()
	CombatResolver.reset()
	return [bound[0], lowest[0], lowest[1]]


func test_the_stronger_of_two_crossed_blows_goes_on_with_a_share_of_its_force() -> bool:
	# A heavy blow crosses a light one without binding (far over the ratio): it ends nothing, but the iron it went through took some of its force.
	for geometry: Array in [[1.7, -0.3, -0.3], [2.0, -0.3, -0.3], [2.0, 0.0, -0.3]]:
		var result := _crossing_mult(geometry[0], geometry[1], geometry[2], 1, 40, 24, 10, 11)
		check(not result[0], "no bind %s" % [geometry])
		check(is_equal_approx(result[2], rules.overpower_damage_mult), "the heavy blow goes on with %.0f %% of its force %s: %.2f" % [rules.overpower_damage_mult * 100.0, geometry, result[2]])
		check_eq(result[1], 1.0, "the light one, which was crossed, kept all of its force until it ended (it went through nothing)")
		var swapped := _crossing_mult(geometry[0], geometry[1], geometry[2], 1, 40, 24, 11, 10)
		check_eq(swapped, result, "the same with the ids swapped %s" % [geometry])
	return true


## Three fighters: P strikes at the two of the other army, Q and R, who stand either side of the line (each at its place, `[forward distance, side, yaw]`)
## and strike at the same tick. Returns what happened to each *physical* fighter, whichever ids they carry:
## [P bound with Q, P bound with R, damage P, Q, R, stamina P, Q, R].
func _three(place_q: Array, place_r: Array, hold_p: int, hold_q: int, hold_r: int, id_p: int, id_q: int, id_r: int) -> Array:
	var origin := _origin()
	var p := fx.spawn(origin, 0.0, id_p, ScriptedController.new().attack(60, hold_p), 0)
	var q := fx.spawn(origin + Vector3(-place_q[1], 0.0, -place_q[0]), PI + place_q[2], id_q, ScriptedController.new().look(0, PI + place_q[2]).attack(60, hold_q), 1)
	var r := fx.spawn(origin + Vector3(place_r[1], 0.0, -place_r[0]), PI + place_r[2], id_r, ScriptedController.new().look(0, PI + place_r[2]).attack(60, hold_r), 1)
	for unit: Unit in [p, q, r]:
		unit.equipment.shield = null
	var with := [false, false]
	p.bind_started.connect(func(other: Unit, _pt: Vector3) -> void:
		if other == q:
			with[0] = true
		elif other == r:
			with[1] = true)
	var units: Array[Unit] = [p, q, r]
	fx.step(units, 130)
	var out := [with[0], with[1]]
	for unit: Unit in [p, q, r]:
		out.append(snappedf(unit.health.max_value - unit.health_value, 0.1))
	for unit: Unit in [p, q, r]:
		out.append(snappedf(unit.stamina_value, 0.1))
	for unit: Unit in [p, q, r]:
		unit.free()
	CombatResolver.reset()
	return out


func test_three_fighters_give_the_same_result_whichever_ids_they_carry() -> bool:
	# P strikes at Q and R, who strike at the same tick: the blades meet in the same sub-steps, and the order in which the meetings are decided
	# must come from the blades (how hard, where), not from the ids.
	var scenarios := 0
	var with_effect := 0
	var binds := 0
	for place_q: Array in [[1.5, 0.3, -0.3], [1.8, 0.6, 0.3], [1.2, 0.9, -0.3]]:
		for place_r: Array in [[1.5, 0.3, 0.3], [1.2, 0.6, -0.3], [1.8, 0.9, 0.3]]:
			for holds: Array in [[1, 1, 1], [1, 40, 1], [40, 1, 1]]:
				var straight := _three(place_q, place_r, holds[0], holds[1], holds[2], 10, 11, 12)
				var swapped := _three(place_q, place_r, holds[0], holds[1], holds[2], 10, 12, 11)
				var rotated := _three(place_q, place_r, holds[0], holds[1], holds[2], 12, 10, 11)
				scenarios += 1
				if straight[0] or straight[1] or straight[2] > 0.0 or straight[3] > 0.0 or straight[4] > 0.0:
					with_effect += 1
				if straight[0] or straight[1]:
					binds += 1
				check_eq(swapped, straight, "%s %s %s: the same with the ids of Q and R swapped" % [place_q, place_r, holds])
				check_eq(rotated, straight, "%s %s %s: the same with the ids rotated" % [place_q, place_r, holds])
	check(with_effect > scenarios / 2, "the sample means something: %d of %d have an effect" % [with_effect, scenarios])
	return true


func test_meetings_of_blades_at_the_same_sub_step_are_ordered_by_what_they_are_before_the_ids() -> bool:
	var fighters: Array[Unit] = []
	for id: int in [31, 30, 33, 32]:
		fighters.append(fx.spawn(_origin(), 0.0, id, null, 0))
	# Two meetings of the same sub-step with the same fighter: the harder first, whatever the ids of the others.
	for ids_swapped: bool in [false, true]:
		var a := MeleeSweep.CrossHit.new()
		var b := MeleeSweep.CrossHit.new()
		a.lo = fighters[0]
		b.lo = fighters[0]
		a.hi = fighters[2] if ids_swapped else fighters[3]
		b.hi = fighters[3] if ids_swapped else fighters[2]
		a.n = 5
		b.n = 5
		a.relative_speed = 4.0
		b.relative_speed = 6.0
		check(MeleeSweep._cross_before(b, a) and not MeleeSweep._cross_before(a, b), "the harder meeting first (ids swapped: %s)" % ids_swapped)
		# Equal speeds: the place in the world decides.
		a.relative_speed = 5.0
		b.relative_speed = 5.0
		a.point = Vector3(1.0, 1.0, 2.0)
		b.point = Vector3(0.5, 1.0, 2.0)
		check(MeleeSweep._cross_before(b, a) and not MeleeSweep._cross_before(a, b), "then the place (ids swapped: %s)" % ids_swapped)
	# Same everything: only then the ids.
	var c := MeleeSweep.CrossHit.new()
	var d := MeleeSweep.CrossHit.new()
	c.lo = fighters[0]
	d.lo = fighters[0]
	c.hi = fighters[2]
	d.hi = fighters[3]
	check(MeleeSweep._cross_before(d, c) != MeleeSweep._cross_before(c, d), "only a complete tie falls back on the ids, and it is still a strict order")
	for fighter: Unit in fighters:
		fighter.free()
	return true

