extends TestSuite
## Phase 3, the duel AI in a bind (docs/TECH.md 5.13, step 4): it feels the iron for a time that depends on its difficulty, estimates who has the lever,
## then forces, disengages or breaks; the better the fighter the better it reads; the same seed gives the same choices; what its stamina cannot pay
## it does not choose; and the controller sends the choice as a command, like a player.

var fx: Phase2Fixture
var rules: ParryRules
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	Unit.report_setup_errors = false
	rules = load("res://game/data/combat/parry_rules.tres") as ParryRules


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


func _difficulty(name: String) -> DuelAIDifficulty:
	return load("res://game/data/ai/duel_ai_%s.tres" % name) as DuelAIDifficulty


## Two units in a bind made by hand: `me` has `lever_me` against `lever_other` (force 1.0 each), both rested.
func _bound(lever_me: float, lever_other: float) -> Array:
	_lane += 1
	var origin := Vector3(-600.0 + float(_lane) * 20.0, 0.0, 0.0)
	var me := fx.spawn(origin, 0.0, 900 + _lane * 2, null, 0)
	var other := fx.spawn(origin + Vector3(0.0, 0.0, -1.5), PI, 901 + _lane * 2, null, 1)
	var bind := Bind.new()
	bind.a = me
	bind.b = other
	bind.force_a = 1.0
	bind.force_b = 1.0
	bind.lever_a = lever_me
	bind.lever_b = lever_other
	bind.ticks_left = rules.bind_window_ticks
	me.combat.bind = bind
	other.combat.bind = bind
	me.combat.state = Unit.CombatState.BOUND
	other.combat.state = Unit.CombatState.BOUND
	return [me, other, bind]


## What the AI of `level` chooses over `count` bound fighters (a seed each): [force, disengage, break, none].
func _tally(level: String, lever_me: float, lever_other: float, count: int = 300) -> Array:
	var made := [0, 0, 0, 0]
	var setup := _bound(lever_me, lever_other)
	var me: Unit = setup[0]
	var cfg := _difficulty(level)
	me.combat.state_ticks = 99
	for seed_value: int in count:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value + 1
		var ai := DuelBind.new()
		var choice := ai.choose(me, rng, cfg)
		made[3 if choice == 0 else choice - 1] += 1
	(setup[0] as Unit).free()
	(setup[1] as Unit).free()
	return made


func test_the_ai_forces_with_the_lever_and_breaks_without_it() -> bool:
	for level: String in ["easy", "normal", "hard"]:
		var strong := _tally(level, 1.0, 0.35)
		var weak := _tally(level, 0.35, 1.0)
		check(strong[0] > strong[2] and strong[0] > strong[1], "%s: fort sur faible, it mostly forces (%s)" % [level, strong])
		check(weak[2] > weak[0] and weak[2] > weak[1], "%s: faible sur fort, it mostly breaks (%s)" % [level, weak])
	return true


func test_the_ai_that_is_the_better_fighter_reads_the_lever_better() -> bool:
	var right := {}
	for level: String in ["easy", "normal", "hard"]:
		var strong := _tally(level, 1.0, 0.35, 600)
		var weak := _tally(level, 0.35, 1.0, 600)
		right[level] = (strong[0] + weak[2]) / 1200.0
	check(right["hard"] > right["normal"] and right["normal"] > right["easy"], "right choices easy %.2f < normal %.2f < hard %.2f" % [right["easy"], right["normal"], right["hard"]])
	check(right["hard"] > 0.85, "the hard one is right nearly always (%.2f)" % right["hard"])
	check(right["easy"] < 0.8, "the easy one often is not (%.2f)" % right["easy"])
	return true


func test_a_balanced_bind_gives_the_disengagement_to_the_fighter_who_likes_it() -> bool:
	var share := {}
	for level: String in ["easy", "normal", "hard"]:
		var tally := _tally(level, 1.0, 1.0, 600)
		share[level] = float(tally[1]) / 600.0
	check(share["hard"] > share["normal"] and share["normal"] > share["easy"], "disengagements easy %.2f < normal %.2f < hard %.2f" % [share["easy"], share["normal"], share["hard"]])
	return true


func test_the_ai_feels_the_iron_before_it_chooses_and_the_better_fighter_is_quicker() -> bool:
	var first := {}
	for level: String in ["easy", "normal", "hard"]:
		var setup := _bound(1.0, 0.35)
		var me: Unit = setup[0]
		var cfg := _difficulty(level)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var ai := DuelBind.new()
		first[level] = -1
		for ticks: int in 30:
			me.combat.state_ticks = ticks
			if ai.choose(me, rng, cfg) != 0:
				first[level] = ticks
				break
		check_eq(first[level], cfg.bind_read_ticks, "%s chooses after bind_read_ticks (%d)" % [level, cfg.bind_read_ticks])
		(setup[0] as Unit).free()
		(setup[1] as Unit).free()
	check(first["hard"] < first["normal"] and first["normal"] < first["easy"], "hard is quicker than normal, which is quicker than easy")
	check(first["easy"] < rules.bind_window_ticks, "and all of them decide before the window ends")
	# Whoever reads fastest chooses first: the slowest must still be heard, so the gap between two levels stays under the grace; and nobody decides
	# before the iron has been read (the rules' reading time) or the choice would not be heard.
	check(first["easy"] - first["hard"] < rules.commit_grace_ticks, "the slowest AI chooses within the grace of the quickest (%d < %d ticks)" % [first["easy"] - first["hard"], rules.commit_grace_ticks])
	check(first["hard"] >= rules.bind_read_ticks, "no level decides before the reading time of the rules (%d)" % rules.bind_read_ticks)
	return true


func test_the_same_seed_gives_the_same_choice_and_it_is_kept() -> bool:
	var setup := _bound(1.0, 1.0)
	var me: Unit = setup[0]
	me.combat.state_ticks = 99
	var cfg := _difficulty("normal")
	var one := RandomNumberGenerator.new()
	one.seed = 77
	var two := RandomNumberGenerator.new()
	two.seed = 77
	var ai_one := DuelBind.new()
	var ai_two := DuelBind.new()
	var first := ai_one.choose(me, one, cfg)
	check_eq(first, ai_two.choose(me, two, cfg), "same seed, same choice")
	for i: int in 5:
		check_eq(ai_one.choose(me, one, cfg), first, "and the choice is kept for the whole bind, whatever the generator does")
	(setup[0] as Unit).free()
	(setup[1] as Unit).free()
	return true


func test_a_choice_the_stamina_cannot_pay_is_not_made() -> bool:
	var setup := _bound(1.0, 0.35)
	var me: Unit = setup[0]
	me.combat.state_ticks = 99
	me.stamina.consume(me.stamina.value - (rules.force_stamina - 1.0))
	var cfg := _difficulty("hard").duplicate() as DuelAIDifficulty
	cfg.bind_mistake = 0.0
	cfg.bind_read_error = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var choice := DuelBind.new().choose(me, rng, cfg)
	check_eq(choice, Bind.Choice.NONE, "too tired to force: it holds, which costs nothing")
	me.stamina.consume(me.stamina.value)
	var none := DuelBind.new().choose(me, rng, cfg)
	check_eq(none, Bind.Choice.NONE, "and with nothing left, it does nothing")
	(setup[0] as Unit).free()
	(setup[1] as Unit).free()
	return true


func test_a_decision_to_hold_is_made_once_and_does_not_draw_again() -> bool:
	# Holding is a choice: the generator is not asked again every tick of the bind (it used to re-roll as long as the answer was "nothing").
	var setup := _bound(1.0, 1.0)
	var me: Unit = setup[0]
	me.combat.state_ticks = 99
	me.stamina.consume(me.stamina.value) # nothing to pay a force with: it holds
	var cfg := _difficulty("normal").duplicate() as DuelAIDifficulty
	cfg.bind_mistake = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var ai := DuelBind.new()
	check_eq(ai.choose(me, rng, cfg), Bind.Choice.NONE, "it holds")
	var state := rng.state
	for i: int in 10:
		ai.choose(me, rng, cfg)
	check_eq(rng.state, state, "and no more random number is drawn for this bind")
	(setup[0] as Unit).free()
	(setup[1] as Unit).free()
	return true


func test_the_choices_of_the_ai_are_a_mix_that_follows_the_lever() -> bool:
	# Over many binds with the same lever, the stronger leans on force, the weaker on breaking or slipping, the middle on holding.
	var counts := {}
	for case_name: String in ["strong", "weak", "even"]:
		var mine := 3.0 if case_name == "strong" else (0.3 if case_name == "weak" else 1.0)
		var setup := _bound(mine, 1.0)
		var me: Unit = setup[0]
		me.combat.state_ticks = 99
		var cfg := _difficulty("hard").duplicate() as DuelAIDifficulty
		cfg.bind_mistake = 0.0
		cfg.bind_read_error = 0.0
		var tally := [0, 0, 0, 0]
		for seed_value: int in 200:
			var rng := RandomNumberGenerator.new()
			rng.seed = seed_value
			tally[DuelBind.new().choose(me, rng, cfg)] += 1
		counts[case_name] = tally
		(setup[0] as Unit).free()
		(setup[1] as Unit).free()
	check(counts["strong"][Bind.Choice.FORCE] > 100, "the strong forces most of the time %s" % [counts["strong"]])
	check(counts["strong"][Bind.Choice.FORCE] > 190, "(only a mistake takes it off the force; none is set here)")
	check(counts["weak"][Bind.Choice.BREAK] > 100, "the weak mostly breaks %s" % [counts["weak"]])
	check(counts["even"][Bind.Choice.NONE] > 100, "the even matched hold %s" % [counts["even"]])
	check(counts["even"][Bind.Choice.DISENGAGE] > 0, "and sometimes slip, by taste")
	return true


func test_the_ai_guards_and_parries_with_the_sword_alone() -> bool:
	# Without a shield the AI used to never put its guard up (docs/TECH.md 5.10, 5.13): now the sword is a guard like the shield.
	var guarded := 0
	var parried := 0
	for seed_value: int in 3:
		var controller := DuelAIController.new()
		controller.difficulty = _difficulty("hard")
		controller.rng_seed = 40 + seed_value
		var attacker := DuelAttackLoopController.new()
		attacker.period = 50
		var tough := UnitStats.new()
		tough.max_health = 1.0e6
		var origin := Vector3(-300.0 + float(seed_value) * 40.0, 0.0, 0.0)
		var ai_unit := fx.spawn(origin, 0.0, 700 + seed_value * 2, controller, 0, tough)
		var foe := fx.spawn(origin + Vector3(0.0, 0.0, -2.0), PI, 701 + seed_value * 2, attacker, 1, tough)
		ai_unit.equipment.shield = null
		foe.equipment.shield = null
		attacker.target = ai_unit
		var units: Array[Unit] = [ai_unit, foe]
		for tick: int in 1500:
			fx.step(units, 1)
			if ai_unit.combat_state == Unit.CombatState.BLOCKING:
				guarded += 1
			for contact: BladeContact in MeleeSweep.blade_contacts:
				if contact.target == ai_unit or contact.attacker == ai_unit:
					parried += 1
		ai_unit.free()
		foe.free()
		CombatResolver.reset()
	check(guarded > 100, "the AI with a sword alone puts its guard up (%d ticks)" % guarded)
	check(parried > 0, "and its blade meets the blows (%d contacts)" % parried)
	return true


## How many of `count` AIs of `level` (a seed each) strike the fighter who has just broken the bind and is out of tempo (staggered for the recovery).
func _follows_after_a_break(level: String, count: int) -> int:
	var struck := 0
	for seed_value: int in count:
		var controller := DuelAIController.new()
		controller.difficulty = _difficulty(level)
		controller.rng_seed = 100 + seed_value
		var tough := UnitStats.new()
		tough.max_health = 1.0e6
		var origin := Vector3(-900.0 + float(seed_value % 40) * 20.0, 0.0, 0.0)
		var ai_unit := fx.spawn(origin, 0.0, 800 + seed_value * 2, controller, 0, tough)
		var breaker := fx.spawn(origin + Vector3(0.0, 0.0, -1.5), PI, 801 + seed_value * 2, null, 1, tough)
		ai_unit.equipment.shield = null
		breaker.equipment.shield = null
		var attacked := [false]
		ai_unit.attack_started.connect(func(_kind: int, _combo: int) -> void: attacked[0] = true)
		var units: Array[Unit] = [ai_unit, breaker]
		fx.step(units, 30) # the two have seen each other
		attacked[0] = false
		breaker.combat._stagger(rules.break_recover_ticks) # what a break leaves: out of tempo
		fx.step(units, rules.initiative_ticks)
		if attacked[0]:
			struck += 1
		ai_unit.free()
		breaker.free()
		CombatResolver.reset()
	return struck


func test_the_ai_with_the_initiative_of_a_break_decides_to_follow_by_its_difficulty() -> bool:
	var easy := _follows_after_a_break("easy", 40)
	var normal := _follows_after_a_break("normal", 40)
	var hard := _follows_after_a_break("hard", 40)
	check(easy > 0 and hard > 0, "it does follow sometimes, and not always (easy %d, normal %d, hard %d of 40)" % [easy, normal, hard])
	check(hard < 40 and easy < 40, "and it can also return to guard")
	check(hard > easy, "the harder the AI the more often it takes the lead it was given (%d > %d)" % [hard, easy])
	return true


func test_what_a_guard_of_the_bare_sword_costs_the_ai_is_the_parry_cost_and_decides_if_it_can_pay() -> bool:
	var setup := _bound(1.0, 1.0)
	var me: Unit = setup[0]
	me.equipment.shield = null
	var cfg := _difficulty("hard")
	var decision := DuelDecision.new()
	decision.setup(me, cfg, RandomNumberGenerator.new(), DuelPerception.new())
	me.equipment.armor = null
	var plain := decision._block_cost(Unit.AttackKind.LIGHT, 0)
	check_eq(plain, me.combat.parry.parry_stamina_cost, "the bare blade pays what a parry costs")
	check(plain > 0.0, "and it is not free (%.1f)" % plain)
	# The armour makes every effort dearer: the guard too.
	var armor := ArmorData.new()
	armor.stamina_cost_mult = 1.5
	me.equipment.armor = armor
	check(is_equal_approx(decision._block_cost(Unit.AttackKind.LIGHT, 0), plain * 1.5), "heavier armour makes it dearer (x1.5)")
	me.equipment.armor = null
	# It guards only if it can pay the parry (and a little more).
	me.stamina.value = plain + 1.5
	check(decision._can_afford_block(Unit.AttackKind.LIGHT, 0), "with the parry and a little more it can afford the guard")
	me.stamina.value = plain + 0.5
	check(not decision._can_afford_block(Unit.AttackKind.LIGHT, 0), "with a little less it cannot")
	(setup[0] as Unit).free()
	(setup[1] as Unit).free()
	return true


func test_the_controller_sends_the_choice_as_a_command_and_nothing_else() -> bool:
	var setup := _bound(1.0, 0.35)
	var me: Unit = setup[0]
	var other: Unit = setup[1]
	var controller := DuelAIController.new()
	controller.difficulty = _difficulty("hard")
	controller.rng_seed = 11
	me.set_controller(controller)
	controller.set_target(other)
	var chosen := 0
	var attacked := false
	for tick: int in 20:
		me.combat.state_ticks = tick
		var cmd := controller.produce(me, tick)
		attacked = attacked or cmd.attack_pressed or cmd.dodge or cmd.jump
		if cmd.bind_choice != 0 and chosen == 0:
			chosen = cmd.bind_choice
			check_eq(tick, controller.difficulty.bind_read_ticks, "chosen when it has felt the iron")
	check(chosen != 0, "the controller made a choice (%d)" % chosen)
	check(not attacked, "and pressed no other button")
	check_eq(UnitCommand.from_array(controller.produce(me, 21).to_array()).bind_choice, controller.produce(me, 22).bind_choice, "the command travels like any other")
	me.set_controller(null)
	controller.free()
	me.free()
	other.free()
	return true
