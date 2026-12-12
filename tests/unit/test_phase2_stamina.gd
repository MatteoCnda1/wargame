extends TestSuite
## Phase 2: stamina spending, exhaustion and delayed regeneration (units ticked by hand).

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()


## Easy numbers: sprinting costs exactly 1 per tick, regeneration gives 0.5 per tick after 30 ticks.
func _stats() -> UnitStats:
	var stats := UnitStats.new()
	stats.sprint_cost_per_second = 60.0
	stats.stamina_regen_per_second = 30.0
	stats.stamina_regen_delay_ticks = 30
	stats.exhaustion_recover_threshold = 25.0
	return stats


func _unit(script: ScriptedController, stats: UnitStats = null) -> Unit:
	_lane += 1
	return fx.spawn(Vector3(-900.0 + float(_lane) * 25.0, 0.0, 0.0), 0.0, 500 + _lane, script, 0, stats if stats != null else _stats())


func test_sprinting_spends_stamina_every_tick() -> bool:
	var unit := _unit(ScriptedController.new().move(0, Vector2(0.0, 1.0)).sprint(0, true))
	var units: Array[Unit] = [unit]
	fx.step(units, 5) # settles on the floor
	var sprint_ticks := 0
	var start := unit.stamina_value
	for i: int in 40:
		var before := unit.stamina_value
		fx.step(units)
		if unit.is_sprinting:
			sprint_ticks += 1
			check(absf(before - unit.stamina_value - 1.0) < 0.0001, "sprint tick costs exactly 1 stamina (tick %d, cost %s)" % [i, before - unit.stamina_value])
	check_eq(sprint_ticks, 40, "sprinting every tick while stamina lasts")
	check(absf(start - unit.stamina_value - 40.0) < 0.0001, "40 sprint ticks = 40 stamina")
	unit.free()
	return true


func test_sprint_needs_forward_motion_and_does_not_spend_otherwise() -> bool:
	var standing := _unit(ScriptedController.new().sprint(0, true))
	var backward := _unit(ScriptedController.new().move(0, Vector2(0.0, -1.0)).sprint(0, true))
	var units: Array[Unit] = [standing, backward]
	fx.step(units, 30)
	check(not standing.is_sprinting and standing.stamina_value == 100.0, "holding sprint without moving costs nothing")
	check(not backward.is_sprinting and backward.stamina_value == 100.0, "you cannot sprint backwards")
	standing.free()
	backward.free()
	return true


func test_exhaustion_blocks_sprint_and_attacks_until_the_threshold() -> bool:
	var unit := _unit(ScriptedController.new().move(0, Vector2(0.0, 1.0)).sprint(0, true))
	var exhausted_count: Array[int] = [0]
	unit.exhausted.connect(func() -> void: exhausted_count[0] += 1)
	var units: Array[Unit] = [unit]
	var last_spend_tick := -1
	var guard := 0
	while not unit.stamina.exhausted and guard < 400:
		var before := unit.stamina_value
		fx.step(units)
		if unit.stamina_value < before:
			last_spend_tick = unit.sim_tick - 1
		guard += 1
	check(unit.stamina.exhausted, "stamina ran out")
	check_eq(unit.stamina_value, 0.0, "stamina is exactly zero")
	check_eq(exhausted_count[0], 1, "exhausted signal emitted once")
	check(guard >= 95 and guard <= 105, "about 100 ticks of sprint empty 100 stamina (took %d)" % guard)
	# The sprint key is still held: the unit falls back to the run gait.
	fx.step(units, 3)
	check(not unit.is_sprinting, "no sprint while exhausted")
	check_eq(exhausted_count[0], 1, "no second exhausted signal")
	# Let go of everything and ask for an attack while exhausted.
	unit.set_controller(ScriptedController.new().attack(unit.sim_tick + 5)).free()
	fx.step(units, 20)
	check_eq(unit.combat_state, Unit.CombatState.IDLE, "an exhausted unit cannot attack")
	check_eq(unit.stamina_value, 0.0, "and the regeneration is still on hold")
	# Regeneration: nothing for 30 ticks after the last spending, then 0.5 per tick.
	var rest_start := unit.sim_tick
	var regen_started := -1
	var recovered := -1
	for i: int in 200:
		var before := unit.stamina_value
		fx.step(units)
		if regen_started < 0 and unit.stamina_value > before:
			regen_started = unit.sim_tick - 1
		if recovered < 0 and not unit.stamina.exhausted:
			recovered = unit.sim_tick - 1
			break
	check_eq(regen_started - last_spend_tick, 30, "regeneration starts 30 ticks after the last spending (started %d, last spending %d, rest began %d)" % [regen_started, last_spend_tick, rest_start])
	check_eq(recovered - regen_started, 49, "exhaustion ends once stamina reaches 25 (50 ticks of 0.5)")
	check(unit.stamina_value >= 25.0 and unit.stamina_value < 26.0, "stamina just above the threshold (%s)" % unit.stamina_value)
	# Now an attack goes through.
	unit.set_controller(ScriptedController.new().attack(unit.sim_tick + 1)).free()
	fx.step(units, 4)
	check_eq(unit.combat_state, Unit.CombatState.WINDUP, "the unit attacks again once recovered")
	unit.free()
	return true


func test_stamina_regenerates_up_to_the_maximum() -> bool:
	var unit := _unit(ScriptedController.new())
	var units: Array[Unit] = [unit]
	fx.step(units, 2)
	unit.stamina.consume(40.0)
	fx.step(units, 30 + 40) # 30 ticks of delay, then 40 ticks x 0.5
	check(absf(unit.stamina_value - 80.0) < 0.0001, "regeneration after the delay (got %s)" % unit.stamina_value)
	fx.step(units, 200)
	check_eq(unit.stamina_value, 100.0, "never above the maximum")
	unit.free()
	return true


func test_regeneration_is_slower_while_blocking() -> bool:
	var idle := _unit(ScriptedController.new())
	var blocker := _unit(ScriptedController.new().block(0, true))
	var units: Array[Unit] = [idle, blocker]
	fx.step(units, 2)
	idle.stamina.consume(50.0)
	blocker.stamina.consume(50.0)
	fx.step(units, 30 + 20)
	var idle_gain := idle.stamina_value - 50.0
	var blocker_gain := blocker.stamina_value - 50.0
	check(absf(idle_gain - 10.0) < 0.0001, "idle regenerates 0.5 per tick (got %s)" % idle_gain)
	check(absf(blocker_gain - 4.0) < 0.0001, "blocking regenerates at 40 pct (got %s)" % blocker_gain)
	idle.free()
	blocker.free()
	return true


func test_armor_penalty_on_stamina_cost() -> bool:
	var bare := _unit(ScriptedController.new().move(0, Vector2(0.0, 1.0)).sprint(0, true))
	var plated := _unit(ScriptedController.new().move(0, Vector2(0.0, 1.0)).sprint(0, true))
	plated.equipment.armor = load("res://game/data/combat/plate_full.tres") as ArmorData
	var units: Array[Unit] = [bare, plated]
	fx.step(units, 5)
	var bare_start := bare.stamina_value
	var plated_start := plated.stamina_value
	fx.step(units, 20)
	var bare_cost := bare_start - bare.stamina_value
	var plated_cost := plated_start - plated.stamina_value
	check(absf(plated_cost / bare_cost - 1.35) < 0.01, "full plate multiplies the cost by 1.35 (ratio %s)" % (plated_cost / bare_cost))
	bare.free()
	plated.free()
	return true


func test_jump_and_dodge_spend_stamina() -> bool:
	var jumper := _unit(ScriptedController.new().jump(10))
	var dodger := _unit(ScriptedController.new().dodge(10, Vector2(1.0, 0.0)))
	var units: Array[Unit] = [jumper, dodger]
	fx.step(units, 12)
	check(absf(jumper.stamina_value - 92.0) < 0.0001, "a jump costs 8 with the default stats (got %s)" % jumper.stamina_value)
	check(absf(dodger.stamina_value - 82.0) < 0.0001, "a dodge costs 18 (got %s)" % dodger.stamina_value)
	jumper.free()
	dodger.free()
	return true
