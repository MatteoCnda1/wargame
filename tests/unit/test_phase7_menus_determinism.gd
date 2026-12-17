extends TestSuite
## The same settings give the same battle (docs/TECH.md 5.13): two matches of the same setup, AI against AI, have the same
## soldiers, in the same places, with the same health, after the same number of ticks; another seed does not (the seed is
## really used). A replayed match (the rematch) is that same setup again.

const TICKS: int = 720

var _flow: GameFlow


func after_all() -> void:
	await _free_flow()


func _free_flow() -> void:
	if _flow != null and is_instance_valid(_flow):
		tree.paused = false
		tree.root.remove_child(_flow)
		_flow.free()
		await tree.process_frame
	_flow = null


## Two armies of AI soldiers on the flat map, nobody for the player: the camera watches.
func _setup(rng_seed: int) -> MatchSetup:
	var setup := MatchCatalog.current().default_setup(&"battle", rng_seed)
	setup.map_id = &"training_ground"
	setup.local_player_id = 0
	for entry: ArmySetup in setup.armies:
		entry.player_id = 0
		entry.size = 4
	return setup


## Plays a match for exactly TICKS physics ticks and returns what the sim looks like then.
func _play(setup: MatchSetup) -> Array:
	await _free_flow()
	_flow = GameFlow.new()
	_flow.real_exit = false
	_flow.loading_min_override = 0.0
	tree.root.add_child(_flow)
	await tree.process_frame
	_flow.execute(MatchCommand.start(1, setup))
	var started := await wait_until(func() -> bool: return _flow.state == GameFlow.State.PLAYING, 30.0)
	check(started, "the match starts")
	if not started:
		return []
	var rules := _flow.session.rules
	while rules.elapsed_ticks < TICKS and not rules.ended:
		await tree.physics_frame
	return _digest(_flow.session.soldiers)


func _digest(soldiers: Array[Unit]) -> Array:
	var ordered := soldiers.duplicate()
	ordered.sort_custom(func(a: Unit, b: Unit) -> bool: return a.unit_id < b.unit_id)
	var out: Array = []
	for unit: Unit in ordered:
		var p := unit.global_position
		out.append([unit.unit_id, unit.army_id, p.x, p.y, p.z, unit.look_yaw, unit.health.value, unit.stamina.value,
			int(unit.combat.state), unit.combat.state_ticks])
	return out


func test_same_setup_same_battle() -> bool:
	var first := await _play(_setup(2024))
	var second := await _play(_setup(2024))
	check_eq(first.size(), 8, "eight soldiers each time")
	check(first == second, "the same setup gives the same positions, health and states after %d ticks" % TICKS)
	if first != second:
		for i: int in mini(first.size(), second.size()):
			if first[i] != second[i]:
				push_error("first difference: %s vs %s" % [first[i], second[i]])
				break
	return true


func test_another_seed_is_another_battle() -> bool:
	var first := await _play(_setup(2024))
	var other := await _play(_setup(2025))
	check(first != other, "another seed gives another battle")
	return true


func test_a_setup_replayed_from_a_dictionary_is_the_same() -> bool:
	var setup := _setup(77)
	var again := MatchSetup.from_dict(setup.to_dict())
	var plan_a := MatchPlan.build(setup, MatchCatalog.current())
	var plan_b := MatchPlan.build(again, MatchCatalog.current())
	var same: bool = plan_a.size() == plan_b.size()
	for i: int in mini(plan_a.size(), plan_b.size()):
		same = same and plan_a[i].to_array() == plan_b[i].to_array()
	check(same, "a setup written down and read back places the same soldiers with the same seeds")
	return true


## « Recommencer » of the pause menu keeps the seed (decision of 17/12/2026): the match played again goes the same way, tick for tick;
## the rematch (a new seed) is another battle.
func test_restart_keeps_the_seed_and_replays_the_same_battle() -> bool:
	# A human takes the first army (a spectator has no pause menu, so no « Recommencer »); he stands still, the battle stays the same.
	var setup := _setup(2024)
	setup.local_player_id = 1
	setup.armies[0].player_id = 1
	var first := await _play(setup)
	var seed_before := _flow.last_setup.rng_seed
	check(_flow.execute(MatchCommand.restart(1)), "Recommencer is accepted")
	check(await wait_until(func() -> bool: return _flow.state == GameFlow.State.PLAYING, 30.0), "the match starts again")
	check_eq(_flow.last_setup.rng_seed, seed_before, "with the same seed")
	var rules := _flow.session.rules
	while rules.elapsed_ticks < TICKS and not rules.ended:
		await tree.physics_frame
	var again := _digest(_flow.session.soldiers)
	check(first == again, "the same soldiers, places, health and states after %d ticks as the first time" % TICKS)
	check(_flow.execute(MatchCommand.restart(1, 2025)), "a rematch with another seed")
	check(await wait_until(func() -> bool: return _flow.state == GameFlow.State.PLAYING, 30.0), "starts")
	rules = _flow.session.rules
	while rules.elapsed_ticks < TICKS and not rules.ended:
		await tree.physics_frame
	check(first != _digest(_flow.session.soldiers), "while a new seed is another battle")
	return true
