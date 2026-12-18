extends TestSuite
## The end-of-match rules, apart from any menu (docs/TECH.md 5.14): last army standing, the player's army dead, the time
## limit, the forced end, who killed whom, the Favor tiers, and that a match ends once.

var _fx: Phase2Fixture


func before_all() -> void:
	_fx = Phase2Fixture.new()
	_fx.greybox = true
	await _fx.setup(tree)


func after_all() -> void:
	await _fx.teardown()


## Two armies of `per_army` soldiers: army 0 is the player's (player 1 plays its first soldier), army 1 the foe's.
func _make(per_army: int, duration: int = 0, mode_id: StringName = &"battle") -> Dictionary:
	var catalog := MatchCatalog.current()
	var setup := catalog.default_setup(mode_id, 11)
	setup.duration_seconds = duration
	var soldiers: Array[Unit] = []
	for entry: ArmySetup in setup.armies:
		for k: int in per_army:
			var unit := _fx.spawn(Vector3(float(entry.army_id) * 30.0, 0.0, float(k) * 2.0), 0.0, entry.army_id * 1000 + k + 1, null, entry.army_id)
			if entry.is_human() and k == 0:
				unit.player_id = entry.player_id
			soldiers.append(unit)
	var rules := MatchRules.new()
	tree.root.add_child(rules)
	rules.begin(setup, catalog.mode(mode_id), soldiers)
	return {"rules": rules, "soldiers": soldiers, "setup": setup}


func _free(made: Dictionary) -> void:
	(made.rules as MatchRules).free()
	for unit: Unit in made.soldiers:
		if is_instance_valid(unit):
			unit.free()


func _kill(victim: Unit, killer: Unit = null) -> void:
	var info: HitInfo = null
	if killer != null:
		info = HitInfo.new()
		info.attacker = killer
		info.target = victim
		info.friendly = killer.army_id == victim.army_id
	victim.combat.kill(info)


func _ticks(rules: MatchRules, count: int) -> void:
	for i: int in count:
		rules._physics_process(1.0 / 60.0)


func test_last_army_standing_wins() -> bool:
	var made := _make(2)
	var rules: MatchRules = made.rules
	var soldiers: Array[Unit] = made.soldiers
	var results: Array[MatchResult] = []
	rules.match_ended.connect(func(r: MatchResult) -> void: results.append(r))
	var eliminated: Array[int] = []
	rules.army_eliminated.connect(func(id: int) -> void: eliminated.append(id))
	_ticks(rules, 3)
	check(results.is_empty(), "nothing ends while both armies stand")
	check_eq(rules.alive_count(1), 2, "two soldiers of the foe")
	# army 1 kills both of army 2 (soldiers[0] is the player, army 1).
	_kill(soldiers[2], soldiers[0])
	_kill(soldiers[3], soldiers[1])
	_ticks(rules, 2)
	check_eq(results.size(), 1, "the match ends once")
	var result := results[0]
	check_eq(result.reason, MatchResult.Reason.LAST_ARMY, "because one army is left")
	check_eq(result.winner_army_id, 0, "the player's army wins")
	check_eq(result.outcome, MatchResult.Outcome.VICTORY, "which is victory for the player")
	check_eq(eliminated, [1], "army 2 was announced eliminated")
	var army2 := result.army_entry(1)
	check_eq(army2.deaths, 2, "army 2 lost two")
	check_eq(result.army_entry(0).kills, 2, "army 1 killed two")
	check_eq(result.player.kills, 1, "the player killed one of them")
	_ticks(rules, 5)
	check_eq(results.size(), 1, "and it does not end again")
	check(result.duration_ticks > 0, "the duration is counted")
	_free(made)
	return true


func test_player_army_dead_is_a_defeat() -> bool:
	var made := _make(2)
	var rules: MatchRules = made.rules
	var soldiers: Array[Unit] = made.soldiers
	var results: Array[MatchResult] = []
	rules.match_ended.connect(func(r: MatchResult) -> void: results.append(r))
	_kill(soldiers[0], soldiers[2])
	_ticks(rules, 2)
	check(results.is_empty(), "the player's death alone does not end it: he takes another soldier (GDD 3)")
	check_eq(rules.result, null, "no result yet")
	_kill(soldiers[1], soldiers[3])
	_ticks(rules, 2)
	check_eq(results.size(), 1, "his army is gone: the match ends")
	check_eq(results[0].outcome, MatchResult.Outcome.DEFEAT, "defeat")
	check_eq(results[0].winner_army_id, 1, "the foe won")
	check_eq(results[0].player.soldiers_lost, 1, "the player's own soldier lost is counted (only the one he played)")
	_free(made)
	return true


func test_everybody_dead_is_a_draw() -> bool:
	var made := _make(1)
	var rules: MatchRules = made.rules
	var soldiers: Array[Unit] = made.soldiers
	_kill(soldiers[0])
	_kill(soldiers[1])
	_ticks(rules, 2)
	check(rules.result != null, "it ends")
	check_eq(rules.result.outcome, MatchResult.Outcome.DRAW, "a draw")
	check_eq(rules.result.winner_army_id, -1, "no winner")
	_free(made)
	return true


func test_time_limit_goes_to_the_larger_army_or_is_a_draw() -> bool:
	var made := _make(3, 1)
	var rules: MatchRules = made.rules
	var soldiers: Array[Unit] = made.soldiers
	_kill(soldiers[3], soldiers[0]) # army 2 has two left, army 1 three
	_ticks(rules, Unit.TICK_RATE - 2)
	check(rules.result == null, "the clock is not out yet")
	_ticks(rules, 3)
	check(rules.result != null, "the time is up")
	check_eq(rules.result.reason, MatchResult.Reason.TIME_UP, "for that reason")
	check_eq(rules.result.winner_army_id, 0, "the army with more survivors wins")
	_free(made)
	var tied := _make(2, 1)
	var tied_rules: MatchRules = tied.rules
	_ticks(tied_rules, Unit.TICK_RATE + 1)
	check_eq(tied_rules.result.reason, MatchResult.Reason.TIME_UP, "equal armies: time up as well")
	check_eq(tied_rules.result.winner_army_id, -1, "without a winner")
	check_eq(tied_rules.result.outcome, MatchResult.Outcome.DRAW, "a draw")
	_free(tied)
	return true


func test_forced_end_and_friendly_fire() -> bool:
	var made := _make(2)
	var rules: MatchRules = made.rules
	var soldiers: Array[Unit] = made.soldiers
	_kill(soldiers[1], soldiers[0]) # friendly fire
	_ticks(rules, 1)
	rules.force_end(1)
	check(rules.ended and rules.result != null, "a forced end ends it")
	check_eq(rules.result.reason, MatchResult.Reason.FORCED, "for that reason")
	check_eq(rules.result.outcome, MatchResult.Outcome.DEFEAT, "army 2 won: defeat for the player")
	check_eq(rules.result.army_entry(0).friendly_kills, 1, "the friendly kill is counted apart")
	check_eq(rules.result.army_entry(0).kills, 0, "not as a kill")
	check_eq(rules.result.player.kills, 0, "nor as the player's")
	var first := rules.result
	rules.force_end(0)
	check_eq(rules.result, first, "the first result stays")
	_free(made)
	return true


func test_favor_tiers_are_collected() -> bool:
	var made := _make(2)
	var rules: MatchRules = made.rules
	var soldiers: Array[Unit] = made.soldiers
	_ticks(rules, 2)
	soldiers[0].favor_tier_reached.emit(2, 31.5)
	soldiers[2].favor_tier_reached.emit(1, 12.0)
	soldiers[0].favor_tier_reached.emit(3, 80.0)
	rules.note_takeover()
	rules.force_end(0)
	var result := rules.result
	check_eq(result.favor_tiers.size(), 3, "three tier events kept, in order")
	check_eq(result.favor_tiers[0].tier, 2, "the first one is the first reached")
	check_eq(result.army_entry(0).best_tier, 3, "best tier of army 1")
	check_eq(result.army_entry(1).best_tier, 1, "best tier of army 2")
	check_eq(result.player.best_tier, 3, "the player's best tier is his own soldier's")
	check_eq(result.player.takeovers, 1, "a takeover is counted")
	check(absf(float(result.player.favor_peak) - 80.0) < 0.01, "and his Favor peak")
	_free(made)
	return true


func test_a_watched_match_has_no_victory() -> bool:
	var catalog := MatchCatalog.current()
	var setup := catalog.default_setup(&"battle", 3)
	setup.local_player_id = 0
	for entry: ArmySetup in setup.armies:
		entry.player_id = 0
	var soldiers: Array[Unit] = [
		_fx.spawn(Vector3(0, 0, 0), 0.0, 1, null, 0), _fx.spawn(Vector3(5, 0, 0), 0.0, 1001, null, 1)]
	var rules := MatchRules.new()
	tree.root.add_child(rules)
	rules.begin(setup, catalog.mode(&"battle"), soldiers)
	_kill(soldiers[1], soldiers[0])
	_ticks(rules, 2)
	check(rules.result != null, "it ends")
	check_eq(rules.result.outcome, MatchResult.Outcome.WATCHED, "nobody to win or lose: watched")
	check_eq(rules.result.winner_army_id, 0, "army 1 still won")
	rules.free()
	for unit: Unit in soldiers:
		unit.free()
	return true


## Three armies: when the player's falls while two others stand, it is a defeat (and there is no winner yet to name).
func test_player_army_dead_among_three_is_a_defeat() -> bool:
	var catalog := MatchCatalog.current()
	var setup := catalog.default_setup(&"battle", 3)
	setup.armies.append(ArmySetup.make(2, 0, &"balanced", 1))
	var soldiers: Array[Unit] = [
		_fx.spawn(Vector3(0, 0, 0), 0.0, 1, null, 0), _fx.spawn(Vector3(10, 0, 0), 0.0, 1001, null, 1), _fx.spawn(Vector3(20, 0, 0), 0.0, 2001, null, 2)]
	soldiers[0].player_id = 1
	var rules := MatchRules.new()
	tree.root.add_child(rules)
	rules.begin(setup, catalog.mode(&"battle"), soldiers)
	_kill(soldiers[0], soldiers[1])
	_ticks(rules, 2)
	check(rules.result != null, "the match ends")
	check_eq(rules.result.reason, MatchResult.Reason.PLAYER_ARMY_DEAD, "because the player's army fell")
	check_eq(rules.result.outcome, MatchResult.Outcome.DEFEAT, "a defeat, not a draw")
	check_eq(rules.result.winner_army_id, -1, "with no winner named (two armies still stand)")
	rules.free()
	for unit: Unit in soldiers:
		unit.free()
	return true
