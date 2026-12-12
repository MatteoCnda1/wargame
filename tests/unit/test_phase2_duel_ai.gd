extends TestSuite
## Phase 2: the duel AI (DuelAIController). Fights are played with manually ticked units, so
## thousands of ticks take milliseconds. Same style as the other phase 2 suites.

const PRESETS: Array[String] = ["easy", "normal", "hard"]

var fx: Phase2Fixture
var _next_id: int = 5000


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()


func _difficulty(preset: String) -> DuelAIDifficulty:
	return load("res://game/data/ai/duel_ai_%s.tres" % preset) as DuelAIDifficulty


func _ai(preset: String, rng_seed: int) -> DuelAIController:
	var controller := DuelAIController.new()
	controller.difficulty = _difficulty(preset)
	controller.rng_seed = rng_seed
	return controller


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e6
	return stats


func _id() -> int:
	_next_id += 1
	return _next_id


## Two units face to face at `origin`, 8 m apart. The first one is army 0, the second army 1.
func _pair(origin: Vector3, first: UnitController, second: UnitController, stats: UnitStats = null) -> Array[Unit]:
	var a := fx.spawn(origin, 0.0, _id(), first, 0, stats)
	var b := fx.spawn(origin + Vector3(0.0, 0.0, -8.0), PI, _id(), second, 1, stats)
	var units: Array[Unit] = [a, b]
	return units


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		unit.free()


func test_presets_are_ordered_from_easy_to_hard() -> bool:
	var easy := _difficulty("easy")
	var normal := _difficulty("normal")
	var hard := _difficulty("hard")
	check(easy != null and normal != null and hard != null, "the three presets load")
	check(easy.reaction_ticks > normal.reaction_ticks and normal.reaction_ticks > hard.reaction_ticks, "reaction time: easy > normal > hard")
	check(easy.block_chance < normal.block_chance and normal.block_chance < hard.block_chance, "block chance grows with the difficulty")
	check(easy.dodge_chance < normal.dodge_chance and normal.dodge_chance < hard.dodge_chance, "dodge chance grows with the difficulty")
	check(easy.aggression < normal.aggression and normal.aggression < hard.aggression, "aggression grows with the difficulty")
	check(easy.guard_stance_chance < hard.guard_stance_chance, "anticipation grows with the difficulty")
	for preset: DuelAIDifficulty in [easy, normal, hard]:
		check(preset.block_chance + preset.dodge_chance * preset.heavy_dodge_multiplier <= 1.5, "%s: chances stay sane" % preset.display_name)
		check(preset.preferred_distance > preset.engage_distance, "%s: it stands just outside its own striking range" % preset.display_name)
		check(preset.retreat_stamina_ratio < preset.resume_stamina_ratio, "%s: stamina thresholds have a hysteresis" % preset.display_name)
	return true


func test_ai_walks_up_to_a_dummy_and_kills_it() -> bool:
	for preset: String in PRESETS:
		var ai := _ai(preset, 11)
		var dummy := DummyController.new()
		var units := _pair(Vector3(100.0, 0.0, 0.0), ai, dummy)
		var fighter := units[0]
		var victim := units[1]
		var closest := INF
		var killed_at := -1
		for tick: int in 1500:
			fx.step(units, 1)
			closest = minf(closest, fighter.global_position.distance_to(victim.global_position))
			if victim.is_dead:
				killed_at = tick
				break
		check(closest < 2.2, "%s: the AI walks up to its target (closest %.2f m)" % [preset, closest])
		check(killed_at >= 0 and killed_at < 1200, "%s: the dummy dies in a bounded time (tick %d)" % [preset, killed_at])
		check(fighter.health_value == fighter.health.max_value, "%s: the dummy never hurts the AI" % preset)
		check(not fighter.stamina.exhausted, "%s: a dummy fight does not exhaust it" % preset)
		_free(units)
	return true


func test_ai_beats_a_dummy_that_keeps_its_shield_up() -> bool:
	var ai := _ai("normal", 4)
	var dummy := DummyController.new()
	dummy.block = true
	dummy.face_target = NodePath()
	var units := _pair(Vector3(200.0, 0.0, 0.0), ai, dummy)
	var victim := units[1]
	victim.get_node("Controller") if false else null
	# The dummy always faces the AI (as a player blocking would).
	var killed_at := -1
	for tick: int in 3600:
		var off := units[0].global_position - victim.global_position
		dummy.face_target = NodePath()
		victim.look_yaw = atan2(-off.x, -off.z)
		dummy._facing_yaw = victim.look_yaw
		fx.step(units, 1)
		if victim.is_dead:
			killed_at = tick
			break
	check(killed_at >= 0, "a permanently guarding opponent is beaten within a minute (tick %d)" % killed_at)
	_free(units)
	return true


## Light attacks, over and over, from an opponent that always faces the AI.
func _defence_rate(preset: String, seeds: int, heavy_every: int, period: int) -> Dictionary:
	var swings := 0
	var unblocked := 0
	var blocked := 0
	var dodges := 0
	for s: int in seeds:
		var ai := _ai(preset, 77 + s)
		var attacker := DuelAttackLoopController.new()
		attacker.period = period
		attacker.heavy_every = heavy_every
		var units := _pair(Vector3(300.0, 0.0, 0.0), ai, attacker, _tough())
		attacker.target = units[0]
		var counts := [0, 0, 0, 0]
		units[1].attack_started.connect(func(_kind: int, _combo: int) -> void: counts[0] += 1)
		units[1].hit_landed.connect(func(info: HitInfo) -> void:
			if info.blocked:
				counts[1] += 1
			else:
				counts[2] += 1)
		units[0].combat_state_changed.connect(func(state: int) -> void:
			if state == Unit.CombatState.DODGING:
				counts[3] += 1)
		fx.step(units, 3000)
		swings += counts[0]
		blocked += counts[1]
		unblocked += counts[2]
		dodges += counts[3]
		_free(units)
	return {"swings": swings, "unblocked": unblocked, "blocked": blocked, "dodges": dodges,
		"rate": 1.0 - float(unblocked) / float(maxi(1, swings))}


func test_harder_ai_blocks_or_dodges_more_of_the_hits() -> bool:
	var easy := _defence_rate("easy", 4, 0, 50)
	var normal := _defence_rate("normal", 4, 0, 50)
	var hard := _defence_rate("hard", 4, 0, 50)
	print("  defence vs light spam: easy %.0f%% (%d blocked, %d dodges), normal %.0f%% (%d, %d), hard %.0f%% (%d, %d)" % [
		easy["rate"] * 100.0, easy["blocked"], easy["dodges"], normal["rate"] * 100.0, normal["blocked"], normal["dodges"],
		hard["rate"] * 100.0, hard["blocked"], hard["dodges"]])
	check(easy["swings"] > 40 and hard["swings"] > 40, "the attacker really swung (%d / %d swings)" % [easy["swings"], hard["swings"]])
	check(hard["rate"] > easy["rate"] + 0.15, "hard answers clearly more swings than easy")
	check(hard["rate"] >= normal["rate"] and normal["rate"] >= easy["rate"], "the trend easy <= normal <= hard holds")
	check(hard["rate"] > 0.4, "hard answers a good share of the swings (%.0f%%)" % (hard["rate"] * 100.0))
	check(hard["blocked"] > 10 and hard["dodges"] > 10, "hard both blocks and dodges")
	check(easy["blocked"] + easy["dodges"] < hard["blocked"] + hard["dodges"], "easy defends less often than hard")
	# Heavy attacks are readable (long windup): the dodge rate must not collapse.
	var hard_heavy := _defence_rate("hard", 3, 2, 70)
	check(hard_heavy["rate"] > 0.35, "hard also copes with heavy attacks (%.0f%%)" % (hard_heavy["rate"] * 100.0))
	return true


func _trace_fight(preset_a: String, preset_b: String, seed_a: int, seed_b: int, ticks: int) -> Dictionary:
	var units := _pair(Vector3(400.0, 0.0, 0.0), _ai(preset_a, seed_a), _ai(preset_b, seed_b))
	var trace: Array = []
	var finished := -1
	for tick: int in ticks:
		fx.step(units, 1)
		trace.append([units[0].combat_state, units[1].combat_state, units[0].health_value, units[1].health_value,
			units[0].stamina_value, units[1].stamina_value,
			snappedf(units[0].global_position.x, 0.0001), snappedf(units[0].global_position.z, 0.0001),
			snappedf(units[1].global_position.x, 0.0001), snappedf(units[1].global_position.z, 0.0001),
			snappedf(units[0].look_yaw, 0.0001), snappedf(units[1].look_yaw, 0.0001)])
		if finished < 0 and (units[0].is_dead or units[1].is_dead):
			finished = tick
			break
	var result := {"trace": trace, "finished": finished, "winner": 0 if units[1].is_dead else (1 if units[0].is_dead else -1)}
	_free(units)
	return result


func test_same_seed_gives_the_same_fight_to_the_tick() -> bool:
	var first := _trace_fight("normal", "hard", 21, 22, 3000)
	var second := _trace_fight("normal", "hard", 21, 22, 3000)
	check_eq(first["trace"], second["trace"], "two fights with the same seeds are identical tick for tick")
	check(first["finished"] > 100, "the fight is a real one (ended at tick %d)" % first["finished"])
	var signatures := {}
	for s: int in 6:
		var other := _trace_fight("normal", "normal", 100 + s, 200 + s, 3000)
		signatures[str((other["trace"] as Array).hash()) + str(other["finished"])] = true
	check(signatures.size() >= 5, "different seeds give different fights (%d distinct out of 6)" % signatures.size())
	return true


func test_seed_defaults_to_the_unit_id() -> bool:
	var seeds: Array[int] = []
	for unit_id: int in [901, 902, 901]:
		var ai := _ai("normal", 0)
		var unit := fx.spawn(Vector3(450.0, 0.0, 0.0), 0.0, unit_id, ai, 0)
		seeds.append(ai._rng.seed)
		unit.free()
	check(seeds[0] != 0 and seeds[1] != 0, "an AI without seed gets one from its unit")
	check(seeds[0] != seeds[1], "different units, different fighters")
	check_eq(seeds[0], seeds[2], "the same unit id always gets the same fighter")
	return true


func test_no_exhaustion_loop_and_no_nan() -> bool:
	for preset: String in PRESETS:
		var units := _pair(Vector3(500.0, 0.0, 0.0), _ai(preset, 5), _ai(preset, 6), _tough())
		var exhausted_ticks := 0
		var low_ticks := 0
		var bad := false
		for tick: int in 4000:
			fx.step(units, 1)
			for unit: Unit in units:
				if unit.stamina.exhausted:
					exhausted_ticks += 1
				if unit.stamina_value < 15.0:
					low_ticks += 1
				var cmd := unit.last_command
				if not (is_finite(unit.global_position.x) and is_finite(unit.global_position.z) and is_finite(unit.stamina_value) \
						and is_finite(unit.health_value) and is_finite(cmd.look_yaw) and is_finite(cmd.move.x) and is_finite(cmd.move.y)):
					bad = true
		check(not bad, "%s: no NaN in positions, resources or commands" % preset)
		var total := 2 * 4000
		print("  %s: exhausted %.1f%% of the time, below 15 stamina %.1f%%" % [preset, 100.0 * float(exhausted_ticks) / float(total), 100.0 * float(low_ticks) / float(total)])
		check(exhausted_ticks < total / 50, "%s: exhaustion stays rare (%d ticks of %d)" % [preset, exhausted_ticks, total])
		check(low_ticks < total / 10, "%s: the AI manages its stamina (%d ticks below 15)" % [preset, low_ticks])
		_free(units)
	return true


func test_decisions_do_not_oscillate() -> bool:
	for preset: String in PRESETS:
		var controllers: Array[DuelAIController] = [_ai(preset, 31), _ai(preset, 32)]
		var units := _pair(Vector3(600.0, 0.0, 0.0), controllers[0], controllers[1], _tough())
		var windows: Array = [[], []]
		var worst := 0
		var last_intents := [controllers[0].decision.intent, controllers[1].decision.intent]
		var changes := 0
		var move_flips := 0
		var last_side := [0.0, 0.0]
		var worst_log := ""
		var history: Array = [[], []]
		for tick: int in 3600:
			fx.step(units, 1)
			for i: int in 2:
				var changed := 0
				if controllers[i].decision.intent != last_intents[i]:
					history[i].append("%d:%s(%s)" % [tick, controllers[i].intent_name(), controllers[i].decision.reason])
					last_intents[i] = controllers[i].decision.intent
					changed = 1
					changes += 1
				# A sideways direction reversing at once is an oscillation too.
				var side := units[i].last_command.move.x
				if side != 0.0:
					if side * last_side[i] < 0.0:
						move_flips += 1
					last_side[i] = side
				var window: Array = windows[i]
				window.append(changed)
				if window.size() > 60:
					window.pop_front()
				var in_window := 0
				for value: int in window:
					in_window += value
				if in_window > worst:
					worst = in_window
					worst_log = "t%d unit %d: %s" % [tick, i, history[i].slice(-8)]
		var per_second := float(changes) / 2.0 / 60.0
		print("  %s: %.2f intent changes per second and unit, worst second %d, sideways reversals %d  %s" % [preset, per_second, worst, move_flips, worst_log])
		check(per_second < 2.5, "%s: fewer than 2.5 intent changes per second on average" % preset)
		check(worst <= 6, "%s: at most 6 intent changes in any second (got %d)" % [preset, worst])
		check(move_flips <= 2 * 3600 / 40, "%s: the strafe direction does not flip at every opportunity (%d)" % [preset, move_flips])
		_free(units)
	return true


func test_a_dead_unit_gets_no_more_orders() -> bool:
	var ai := _ai("normal", 8)
	var dummy := DummyController.new()
	var units := _pair(Vector3(700.0, 0.0, 0.0), ai, dummy)
	fx.step(units, 90)
	var before := ai.commands_produced
	check(before >= 90, "the AI produced a command per tick while alive (%d)" % before)
	units[0].combat.kill()
	fx.step(units, 120)
	check(units[0].is_dead, "the AI unit is dead")
	check_eq(ai.commands_produced, before, "a dead unit's controller is not asked for orders any more")
	_free(units)
	# Its opponent dies: the AI stands down, attacks nothing, moves nowhere.
	var survivor_ai := _ai("hard", 9)
	var corpse := DummyController.new()
	var pair := _pair(Vector3(800.0, 0.0, 0.0), survivor_ai, corpse)
	fx.step(pair, 60)
	pair[1].combat.kill()
	var swings := [0]
	pair[0].attack_started.connect(func(_kind: int, _combo: int) -> void: swings[0] += 1)
	fx.step(pair, 20)
	var position := pair[0].global_position
	fx.step(pair, 300)
	check_eq(swings[0], 0, "the AI does not hit a dead opponent")
	check(pair[0].global_position.distance_to(position) < 0.2, "and it stands still")
	check_eq(survivor_ai.decision.intent, DuelDecision.Intent.NONE, "with no target the intent is NONE")
	_free(pair)
	return true


func test_it_only_targets_the_other_army() -> bool:
	var ai := _ai("normal", 12)
	var origin := Vector3(900.0, 0.0, 0.0)
	var me := fx.spawn(origin, 0.0, _id(), ai, 0)
	var friend := fx.spawn(origin + Vector3(1.5, 0.0, -2.0), 0.0, _id(), DummyController.new(), 0)
	var enemy := fx.spawn(origin + Vector3(0.0, 0.0, -15.0), PI, _id(), DummyController.new(), 1)
	var units: Array[Unit] = [me, friend, enemy]
	fx.step(units, 40)
	check(ai.target == enemy, "the nearest friend is ignored, the enemy is the target")
	var friend_hurt := [0]
	friend.hit_received.connect(func(_info: HitInfo) -> void: friend_hurt[0] += 1)
	fx.step(units, 600)
	check_eq(friend_hurt[0], 0, "no friendly fire")
	_free(units)
	return true


func test_perception_is_late_by_the_reaction_time() -> bool:
	var ai := _ai("normal", 3)
	var script := ScriptedController.new().attack(20)
	var units := _pair(Vector3(1000.0, 0.0, 0.0), ai, script)
	var attacker := units[1]
	# Put the attacker in front of the AI so that it is visible and in range.
	attacker.global_position = units[0].global_position + Vector3(0.0, 0.0, -1.4)
	# The attacker is ticked first: the AI then sees its state as it is at the end of the same tick.
	units.reverse()
	var real: Array[int] = []
	var seen: Array[int] = []
	var delays: Array[int] = []
	for tick: int in 60:
		fx.step(units, 1)
		real.append(attacker.combat_state)
		seen.append(ai.perception.opp_state)
		delays.append(ai.perception.delay)
	var matches := 0
	var compared := 0
	for tick: int in range(40, 60):
		compared += 1
		if seen[tick] == real[tick - delays[tick]]:
			matches += 1
	check_eq(matches, compared, "the AI sees the opponent's state exactly `delay` ticks late (delay %d..%d)" % [delays.min(), delays.max()])
	check(real.has(Unit.CombatState.WINDUP), "the opponent really attacked")
	var first_real := real.find(Unit.CombatState.WINDUP)
	var first_seen := seen.find(Unit.CombatState.WINDUP)
	check_eq(first_seen - first_real, delays[first_seen], "the windup is noticed after the reaction time")
	_free(units)
	return true


## Nothing may depend on the order in which the tree ticks the units (docs/TECH.md 5): the same
## fights, ticked in the opposite order, must keep every property tested above.
func test_results_hold_when_the_tick_order_is_reversed() -> bool:
	var wins := [0, 0]
	for s: int in 6:
		var controllers: Array[DuelAIController] = [_ai("normal", 300 + s), _ai("normal", 400 + s)]
		var units := _pair(Vector3(1100.0, 0.0, 0.0), controllers[0], controllers[1])
		var reversed: Array[Unit] = [units[1], units[0]]
		var ended := -1
		var exhausted := 0
		for tick: int in 4000:
			fx.step(reversed, 1)
			for unit: Unit in units:
				if unit.stamina.exhausted:
					exhausted += 1
			if units[0].is_dead or units[1].is_dead:
				ended = tick
				break
		check(ended > 100 and ended < 4000, "reversed order, fight %d: ends in a bounded time (tick %d)" % [s, ended])
		check(exhausted < 120, "reversed order, fight %d: no exhaustion loop (%d ticks)" % [s, exhausted])
		wins[0 if units[1].is_dead else 1] += 1
		_free(units)
	check(wins[0] >= 1 and wins[1] >= 1, "reversed order: neither side wins every fight %s" % [wins])
	var easy := _defence_rate_ordered("easy", 4, true)
	var hard := _defence_rate_ordered("hard", 4, true)
	check(hard > easy + 0.15, "reversed order: hard still defends clearly more than easy (%.2f vs %.2f)" % [hard, easy])
	return true


func _defence_rate_ordered(preset: String, seeds: int, reverse: bool) -> float:
	var swings := 0
	var unblocked := 0
	for s: int in seeds:
		var ai := _ai(preset, 77 + s)
		var attacker := DuelAttackLoopController.new()
		var units := _pair(Vector3(1200.0, 0.0, 0.0), ai, attacker, _tough())
		attacker.target = units[0]
		var counts := [0, 0]
		units[1].attack_started.connect(func(_kind: int, _combo: int) -> void: counts[0] += 1)
		units[1].hit_landed.connect(func(info: HitInfo) -> void:
			if not info.blocked:
				counts[1] += 1)
		var order := units.duplicate()
		if reverse:
			order.reverse()
		var typed: Array[Unit] = []
		typed.assign(order)
		fx.step(typed, 3000)
		swings += counts[0]
		unblocked += counts[1]
		_free(units)
	return 1.0 - float(unblocked) / float(maxi(1, swings))
