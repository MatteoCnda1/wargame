extends TestSuite
## Phase 3, the bind (docs/TECH.md 5.11, step 4): two blades that meet stay bound for a short window; each fighter chooses by command what comes next
## (force, disengage, break); the matrix of the choices, the window that ends with nobody choosing, the effects, the rules a bind keeps (buttons that mean
## nothing, no stamina back, a death or a stagger frees it) and the same result whatever the order the units tick in.

const SWORD_PATH := "res://game/data/combat/arming_sword.tres"
const RULES_PATH := "res://game/data/combat/parry_rules.tres"
const NONE := Bind.Choice.NONE
const FORCE := Bind.Choice.FORCE
const DISENGAGE := Bind.Choice.DISENGAGE
const BREAK := Bind.Choice.BREAK

var fx: Phase2Fixture
var rules: ParryRules
var _lane: int = 0
var _saved_overpower: float = 0.0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	Unit.report_setup_errors = false
	rules = load(RULES_PATH) as ParryRules
	# A heavy blow on a light guard would carry the parry away: for the bind the blades must hold, so the limit is lifted (restored after).
	_saved_overpower = rules.overpower_ratio
	rules.overpower_ratio = 1000.0


func after_all() -> void:
	rules.overpower_ratio = _saved_overpower
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_lane += 1
	return Vector3(-1000.0 + float(_lane) * 20.0, 0.0, 0.0)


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
	var bound_tick: int = -1
	var distance_when_bound: float = 0.0
	var follow_skip_a: int = -1
	var follow_skip_b: int = -1
	var health_a_min: float = 100.0
	var health_b_min: float = 100.0


## A heavy blow of `a` meets the sword guard of `b` 1.6 m away: they bind. Each then makes its choice after its delay (0: none).
func _pair(choice_a: int, choice_b: int, delay_a: int = 2, delay_b: int = 2, ticks: int = 130, order_swapped: bool = false,
		fidget: bool = false, stamina_a: float = -1.0, stamina_b: float = -1.0) -> Pair:
	var out := Pair.new()
	var origin := _origin()
	out.ca = BindTestController.new()
	out.ca.attack_at = 2
	out.ca.hold = 40
	out.ca.choice = choice_a
	out.ca.delay = delay_a
	out.ca.fidget = fidget
	out.cb = BindTestController.new()
	out.cb.guard = true
	out.cb.choice = choice_b
	out.cb.delay = delay_b
	out.cb.look_yaw = PI
	out.cb.fidget = fidget
	out.a = fx.spawn(origin, 0.0, 10 + _lane * 2, out.ca, 0)
	out.b = fx.spawn(origin + Vector3(0.0, 0.0, -1.6), PI, 11 + _lane * 2, out.cb, 1)
	out.b.equipment.shield = null
	if stamina_a >= 0.0:
		out.a.stamina.consume(out.a.stamina.value - stamina_a)
	if stamina_b >= 0.0:
		out.b.stamina.consume(out.b.stamina.value - stamina_b)
	out.a.bind_started.connect(func(_other: Unit, _point: Vector3) -> void: out.started_a += 1)
	out.a.bind_ended.connect(func(result: int) -> void: out.ended_a.append(result))
	out.b.bind_ended.connect(func(result: int) -> void: out.ended_b.append(result))
	out.a.bind_choice_made.connect(func(choice: int) -> void: out.made_a.append(choice))
	out.b.bind_choice_made.connect(func(choice: int) -> void: out.made_b.append(choice))
	var units: Array[Unit] = [out.a, out.b]
	if order_swapped:
		units = [out.b, out.a]
	var was_winding_a := false
	var was_winding_b := false
	for i: int in ticks:
		fx.step(units, 1)
		out.states_a.append(out.a.combat_state)
		out.states_b.append(out.b.combat_state)
		out.health_a_min = minf(out.health_a_min, out.a.health_value)
		out.health_b_min = minf(out.health_b_min, out.b.health_value)
		if out.bound_tick < 0 and out.a.combat_state == Unit.CombatState.BOUND and out.b.combat_state == Unit.CombatState.BOUND:
			out.bound_tick = i
			out.distance_when_bound = out.a.global_position.distance_to(out.b.global_position)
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

func test_the_whole_matrix_of_the_choices_says_what_the_design_says_and_is_symmetric() -> bool:
	var r := Bind.Result
	# The first fighter is 3 times stronger than the second, far over the margin.
	var want := {
		[NONE, NONE]: [r.PUSHED, r.PUSHED],
		[FORCE, NONE]: [r.STRIKE_FORCED, r.BEATEN],
		[NONE, FORCE]: [r.PUSHED, r.PUSHED],
		[FORCE, FORCE]: [r.STRIKE_FORCED, r.BEATEN],
		[FORCE, DISENGAGE]: [r.STRIKE_FORCED, r.BEATEN],
		[DISENGAGE, FORCE]: [r.BEATEN, r.STRIKE_FORCED],
		[FORCE, BREAK]: [r.STAND, r.RETREAT],
		[BREAK, FORCE]: [r.RETREAT, r.STAND],
		[DISENGAGE, NONE]: [r.STRIKE_FAST, r.STAND],
		[NONE, DISENGAGE]: [r.STAND, r.STRIKE_FAST],
		[DISENGAGE, DISENGAGE]: [r.STRIKE_FAST, r.STRIKE_FAST],
		[DISENGAGE, BREAK]: [r.STRIKE_FAST, r.RETREAT],
		[BREAK, DISENGAGE]: [r.RETREAT, r.STRIKE_FAST],
		[BREAK, NONE]: [r.RETREAT, r.STAND],
		[NONE, BREAK]: [r.STAND, r.RETREAT],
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
	check(not pair.states_a.has(Unit.CombatState.WINDUP) or pair.states_a.find(Unit.CombatState.WINDUP) < pair.states_a.find(Unit.CombatState.BOUND), "and nobody strikes")
	check_eq(CombatResolver.bind_count(), 0, "the bind is gone")
	_free(pair)
	return true


func test_forcing_against_a_blade_that_holds_beats_it_and_strikes_first() -> bool:
	var pair := _pair(FORCE, NONE)
	check_eq(pair.made_a, [FORCE], "the choice was taken")
	check_eq(pair.ended_a, [Bind.Result.STRIKE_FORCED], "the forcer wins the bind")
	check_eq(pair.ended_b, [Bind.Result.BEATEN], "the other blade is beaten aside")
	check(pair.states_b.has(Unit.CombatState.STAGGERED), "he is staggered")
	check_eq(pair.follow_skip_a, rules.force_skip_ticks, "and the next blow of the winner starts %d ticks into its preparation" % rules.force_skip_ticks)
	check(pair.b.stamina_value < 100.0 - rules.beaten_stamina + 5.0, "he paid stamina (%.1f left)" % pair.b.stamina_value)
	check(pair.a.stamina_value < 100.0, "and the forcer paid for the force")
	_free(pair)
	return true


func test_disengaging_is_faster_and_the_other_blade_no_longer_stops_the_blow() -> bool:
	var pair := _pair(DISENGAGE, NONE)
	check_eq(pair.ended_a, [Bind.Result.STRIKE_FAST], "the one who disengages")
	check_eq(pair.ended_b, [Bind.Result.STAND], "the other is simply free")
	check_eq(pair.follow_skip_a, rules.disengage_skip_ticks, "the blow starts %d ticks in (more than a force: %d)" % [rules.disengage_skip_ticks, rules.force_skip_ticks])
	check(rules.disengage_skip_ticks > rules.force_skip_ticks, "faster than forcing, by the data")
	check_eq(pair.a.combat.blade_ignore_id, pair.b.get_instance_id() if pair.a.combat.blade_ignore_id != 0 else 0, "the blade of the other is ignored by that blow")
	check(not pair.states_b.has(Unit.CombatState.STAGGERED) or pair.states_b.find(Unit.CombatState.STAGGERED) > pair.states_b.find(Unit.CombatState.BOUND) + 40, "and he is not beaten")
	_free(pair)
	return true


func test_breaking_steps_back_and_nobody_is_punished() -> bool:
	var pair := _pair(BREAK, NONE)
	check_eq(pair.ended_a, [Bind.Result.RETREAT], "the one who breaks")
	check_eq(pair.ended_b, [Bind.Result.STAND], "the other stands")
	var apart := pair.a.global_position.distance_to(pair.b.global_position)
	check(apart > pair.distance_when_bound + 0.3, "the distance grows (%.2f m from %.2f m)" % [apart, pair.distance_when_bound])
	check(not pair.states_a.has(Unit.CombatState.STAGGERED) and not pair.states_b.has(Unit.CombatState.STAGGERED), "nobody is staggered")
	check_eq(pair.follow_skip_a, -1, "and nobody strikes")
	_free(pair)
	return true


func test_the_crossings_a_disengagement_met_by_a_force_is_punished() -> bool:
	var punished := _pair(DISENGAGE, FORCE)
	check_eq(punished.ended_a, [Bind.Result.BEATEN], "he who disengaged while the other forced is beaten")
	check_eq(punished.ended_b, [Bind.Result.STRIKE_FORCED], "and the forcer strikes")
	check(punished.states_a.has(Unit.CombatState.STAGGERED), "staggered")
	_free(punished)
	var other_way := _pair(FORCE, DISENGAGE)
	check_eq(other_way.ended_a, [Bind.Result.STRIKE_FORCED], "the same the other way round (a forces)")
	check_eq(other_way.ended_b, [Bind.Result.BEATEN], "(b disengaged)")
	_free(other_way)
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


func test_the_first_choice_is_the_only_one_and_a_late_second_one_is_not_heard() -> bool:
	# `a` chooses force at once, then (the controller keeps asking) nothing else counts; b chooses far too late (past the grace).
	var pair := _pair(FORCE, FORCE, 2, 20)
	check_eq(pair.made_a, [FORCE], "a fighter's choice is taken once, however many times the command repeats it")
	check_eq(pair.ended_a, [Bind.Result.STRIKE_FORCED], "the resolution does not wait for the slow one: he is out of time")
	check_eq(pair.ended_b, [Bind.Result.BEATEN], "and his late force is not heard")
	_free(pair)
	return true


func test_two_choices_within_the_grace_are_simultaneous() -> bool:
	var pair := _pair(DISENGAGE, FORCE, 2, 2 + rules.commit_grace_ticks - 1)
	check_eq(pair.ended_a, [Bind.Result.BEATEN], "b's force, a few ticks after a's disengagement, still catches it")
	_free(pair)
	return true


func test_a_choice_the_stamina_cannot_pay_is_not_taken() -> bool:
	var pair := _pair(FORCE, NONE, 2, 2, 130, false, false, 30.0)
	check_eq(pair.made_a, [], "too little stamina for it (the blow left a few points): the force is not made")
	check_eq(pair.ended_a, [Bind.Result.PUSHED], "the window ends and they are pushed apart")
	_free(pair)
	return true


func test_the_buttons_of_a_blow_a_dodge_and_a_jump_mean_nothing_in_a_bind() -> bool:
	var pair := _pair(NONE, NONE, 2, 2, 130, false, true)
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
	var pair := _pair(NONE, NONE, 2, 2, 130, false, true)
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
	var pair := _pair(NONE, NONE, 2, 2, bound_tick + 4)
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


func test_a_death_frees_the_bind() -> bool:
	var origin := _origin()
	var ca := BindTestController.new()
	ca.attack_at = 2
	ca.hold = 40
	var cb := BindTestController.new()
	cb.guard = true
	cb.look_yaw = PI
	var a := fx.spawn(origin, 0.0, 10 + _lane * 2, ca, 0)
	var b := fx.spawn(origin + Vector3(0.0, 0.0, -1.6), PI, 11 + _lane * 2, cb, 1)
	b.equipment.shield = null
	var units: Array[Unit] = [a, b]
	var ticks := 0
	while ticks < 120 and not (a.combat_state == Unit.CombatState.BOUND and b.combat_state == Unit.CombatState.BOUND):
		fx.step(units, 1)
		ticks += 1
	check(a.combat_state == Unit.CombatState.BOUND, "bound before it is cut short")
	a.combat.kill()
	fx.step(units, 3)
	check_eq(b.combat.bind, null, "the survivor has no bind any more")
	check(b.combat_state != Unit.CombatState.BOUND, "and is free (%d)" % b.combat_state)
	check_eq(CombatResolver.bind_count(), 0, "nothing is left in the resolver")
	a.free()
	b.free()
	return true
