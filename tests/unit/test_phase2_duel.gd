extends TestSuite
## Phase 2: scripted duels (two units fighting for real), determinism and controller swaps.

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	# Two runs of the same duel live side by side with the same unit ids (determinism is checked on it).
	Unit.report_setup_errors = false


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


## The fighter: sprints to the target, a 3-hit chain, a heavy attack, a light attack into a
## raised shield, then raises its own shield against the target's counter-attack. It steps in between
## the blows: every blow that lands shoves the one it hits a little (HitReactionRules), and the opponent never follows.
func _fighter_script() -> ScriptedController:
	return ScriptedController.new() \
		.move(0, Vector2(0.0, 1.0)).sprint(8, true).sprint(70, false).stop(72) \
		.attack(78).attack(104).attack(130) \
		.move(150, Vector2(0.0, 1.0)).stop(160) \
		.attack(190, 30) \
		.move(262, Vector2(0.0, 1.0)).stop(272) \
		.attack(285) \
		.block(332, true).block(400, false) \
		.move(402, Vector2(0.0, 1.0)).stop(412) \
		.attack(420)


## The opponent: stands, raises its shield for a while, then swings once.
func _opponent_script() -> ScriptedController:
	return ScriptedController.new().block(240, true).block(330, false).attack(340)


func _tough_stats() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 600.0
	return stats


## Plays the duel in the world and returns its log: signals, per-tick states and the end state.
func _start_duel(origin: Vector3) -> Dictionary:
	var fighter := fx.spawn(origin, 0.0, 700, _fighter_script(), 0, _tough_stats(), false)
	var opponent := fx.spawn(origin + Vector3(0.0, 0.0, -8.0), PI, 701, _opponent_script(), 1, _tough_stats(), false)
	var log := {"fighter": fighter, "opponent": opponent, "origin": origin, "hits": [], "points": [], "events": [], "ticks": []}
	for unit: Unit in [fighter, opponent]:
		var events: Array = log["events"]
		var tag := "F" if unit == fighter else "O"
		unit.hit_received.connect(func(info: HitInfo) -> void:
			(log["hits"] as Array).append(info.to_array())
			(log["points"] as Array).append(info.point - origin))
		unit.blocked.connect(func(info: HitInfo) -> void: events.append([tag, "blocked", info.tick, info.damage]))
		unit.died.connect(func(info: HitInfo) -> void: events.append([tag, "died", info.tick]))
		unit.combat_state_changed.connect(func(state: int) -> void: events.append([tag, "state", unit.sim_tick, state]))
		unit.attack_started.connect(func(kind: int, combo: int) -> void: events.append([tag, "attack", unit.sim_tick, kind, combo]))
	return log


func _sample(log: Dictionary) -> void:
	var fighter: Unit = log["fighter"]
	var opponent: Unit = log["opponent"]
	var origin: Vector3 = log["origin"]
	(log["ticks"] as Array).append([fighter.combat_state, fighter.health_value, fighter.stamina_value, opponent.combat_state, opponent.health_value, opponent.stamina_value,
		snappedf((fighter.global_position - origin).z, 0.001), snappedf((opponent.global_position - origin).z, 0.001)])


func test_scripted_duel_gives_the_expected_hits_and_is_deterministic() -> bool:
	var first := _start_duel(Vector3(2000.0, 0.0, 0.0))
	var second := _start_duel(Vector3(2100.0, 0.0, 0.0))
	for i: int in 460:
		await tree.physics_frame
		_sample(first)
		_sample(second)
	var fighter: Unit = first["fighter"]
	var opponent: Unit = first["opponent"]
	var hits: Array = first["hits"]

	# Who hit whom: [tick, attacker, target, zone, type, damage, blocked, broken, kind, combo, lethal, point...]
	var fighter_hits: Array = hits.filter(func(hit: Array) -> bool: return hit[2] == opponent.unit_id)
	var opponent_hits: Array = hits.filter(func(hit: Array) -> bool: return hit[2] == fighter.unit_id)
	check_eq(fighter_hits.size(), 6, "fighter lands 3 light hits, 1 heavy hit, 1 hit on the raised shield and ends on the 420 swing (got %d)" % fighter_hits.size())
	check_eq(opponent_hits.size(), 1, "opponent lands its one swing")
	if fighter_hits.size() >= 5:
		check_eq(fighter_hits.slice(0, 3).map(func(hit: Array) -> int: return hit[9]), [0, 1, 2], "the chain lands combo 0, 1, 2 in order")
		check_eq(fighter_hits.slice(0, 3).map(func(hit: Array) -> bool: return hit[6]), [true, false, false], "the first cut of the chain meets the opponent's carried shield (the blade stops there, TECH 5.10); the next two reach the body")
		check_eq(fighter_hits[3][8], int(Unit.AttackKind.HEAVY), "then the heavy attack")
		check(absf(float(fighter_hits[3][5]) - 66.0 * _zone_mult(fighter_hits[3][3])) < 0.001, "heavy hit damage = 66 x zone")
		check(fighter_hits[4][6], "the swing at tick 285 hits the raised shield")
		check(float(fighter_hits[4][5]) < 0.2 * 30.0 * 2.0, "and only the chip damage goes through")
		var previous_tick := -1
		for hit: Array in fighter_hits:
			check(int(hit[0]) > previous_tick, "hits are in chronological order")
			previous_tick = int(hit[0])
	if opponent_hits.size() == 1:
		check(opponent_hits[0][6], "the opponent's swing hit the fighter's raised shield")
	var kinds := (first["events"] as Array).filter(func(event: Array) -> bool: return event[1] == "blocked")
	check_eq(kinds.size(), 4, "four blocked impacts: the carried shield stops the first cut, the raised shields stop the two swings and the last one")
	var staggers := (first["events"] as Array).filter(func(event: Array) -> bool: return event[0] == "O" and event[1] == "state" and event[3] == Unit.CombatState.STAGGERED)
	check_eq(staggers.size(), 1, "the heavy hit staggered the opponent once")
	check(opponent.health_value < 600.0 and fighter.health_value == 600.0 - float(opponent_hits[0][5]), "health follows the hits")

	# Determinism: the second duel, played at the same time somewhere else, is identical.
	var first_diff := -1
	var ticks_a: Array = first["ticks"]
	var ticks_b: Array = second["ticks"]
	for i: int in mini(ticks_a.size(), ticks_b.size()):
		var same: bool = (ticks_a[i] as Array).slice(0, 6) == (ticks_b[i] as Array).slice(0, 6)
		# Positions: the same to 2 mm (a float at 2 km has a 0.1 mm step, they are snapped to the millimetre, and a shove is the sum of many of them).
		for k: int in [6, 7]:
			same = same and absf(float(ticks_a[i][k]) - float(ticks_b[i][k])) < 0.002
		if not same:
			first_diff = i
			break
	check(first_diff < 0, "per-tick states, health, stamina are identical and positions agree to 2 mm in both duels (first difference at %d)" % first_diff)
	check_eq(first["events"], second["events"], "signals fire at the same ticks in both duels")
	check_eq(first["hits"], second["hits"], "hits (tick, attacker, target, zone, damage...) are identical in both duels")
	var points_a: Array = first["points"]
	var points_b: Array = second["points"]
	check_eq(points_a.size(), points_b.size(), "same number of impact points")
	for i: int in mini(points_a.size(), points_b.size()):
		check((points_a[i] as Vector3).distance_to(points_b[i]) < 0.005, "impact point %d is the same up to float rounding at 100 m" % i)
	check((first["ticks"] as Array).size() == 460, "460 ticks recorded")
	for log: Dictionary in [first, second]:
		(log["fighter"] as Unit).free()
		(log["opponent"] as Unit).free()
	return true


func _zone_mult(zone: int) -> float:
	return [2.0, 1.0, 0.6, 0.7][zone]


func test_the_same_duel_stepped_by_hand_matches_itself() -> bool:
	var runs: Array = []
	for repetition: int in 2:
		var first_tick := CombatResolver.tick
		var origin := Vector3(2300.0 + 100.0 * float(repetition), 0.0, 0.0)
		var fighter := fx.spawn(origin, 0.0, 800, ScriptedController.new().attack(2).attack(28).attack(54), 0, _tough_stats())
		var opponent := fx.spawn(origin + Vector3(0.0, 0.0, -1.4), PI, 801, ScriptedController.new().block(40, true), 1, _tough_stats())
		var units: Array[Unit] = [fighter, opponent]
		var log: Array = []
		# HitInfo.tick is the global simulation tick: made relative to the start of this run.
		fighter.hit_landed.connect(func(info: HitInfo) -> void:
			var entry := info.to_array()
			entry[0] = int(entry[0]) - first_tick
			log.append(entry))
		for i: int in 150:
			fx.step(units)
			log.append([fighter.combat_state, opponent.combat_state, opponent.health_value, opponent.stamina_value])
		runs.append(log)
		fighter.free()
		opponent.free()
	check_eq(runs[0], runs[1], "two hand-stepped duels give exactly the same log")
	var hit_count := (runs[0] as Array).filter(func(entry: Array) -> bool: return entry.size() == HitInfo.new().to_array().size()).size()
	check(hit_count >= 2, "and something actually happened (%d hits)" % hit_count)
	return true


func test_controller_swap_has_no_side_effect() -> bool:
	var script := func() -> ScriptedController:
		return ScriptedController.new().attack(5).attack(30)
	var origin := Vector3(2600.0, 0.0, 0.0)
	# Reference: runs its script to the end. Subject: same script, but the controller is swapped at tick 12.
	var reference := fx.spawn(origin, 0.0, 810, script.call(), 0)
	var subject := fx.spawn(origin + Vector3(20.0, 0.0, 0.0), 0.0, 811, script.call(), 0)
	var units: Array[Unit] = [reference, subject]
	var changed: Array[UnitController] = []
	subject.controller_changed.connect(func(controller: UnitController) -> void: changed.append(controller))
	fx.step(units, 12)
	var before := [subject.combat_state, subject.state_progress, subject.health_value, subject.stamina_value, subject.combo_index, subject.attack_kind]
	var old_controller := subject.set_controller(DummyController.new())
	var after := [subject.combat_state, subject.state_progress, subject.health_value, subject.stamina_value, subject.combo_index, subject.attack_kind]
	check_eq(after, before, "swapping the controller changes nothing in the unit's state")
	check(old_controller is ScriptedController, "the old controller is handed back")
	check(old_controller.get_parent() == null, "and it is detached from the unit")
	check_eq(changed.size(), 1, "controller_changed emitted once")
	check(subject.controller is DummyController, "the new controller is in place")
	# The dummy controller sends no more commands: the swing in progress completes as it would have,
	# and the second attack of the script (tick 30) is not played.
	var reference_states: Array[int] = []
	var subject_states: Array[int] = []
	for i: int in 60:
		fx.step(units)
		reference_states.append(reference.combat_state)
		subject_states.append(subject.combat_state)
	check_eq(subject_states.slice(0, 18), reference_states.slice(0, 18), "the swing in progress finishes identically")
	check(reference_states.slice(18).has(Unit.CombatState.WINDUP), "the reference plays its second attack")
	check(not subject_states.slice(18).has(Unit.CombatState.WINDUP), "the subject, now idle-controlled, does not")
	check(old_controller.is_inside_tree() == false, "the detached controller stays out of the tree")
	old_controller.free()

	# A swap to a controller that acts takes effect on the very next tick.
	var driven := fx.spawn(origin + Vector3(40.0, 0.0, 0.0), 0.0, 812, DummyController.new(), 0)
	var driven_units: Array[Unit] = [driven]
	fx.step(driven_units, 10)
	check_eq(driven.combat_state, Unit.CombatState.IDLE, "a dummy stands still")
	var dummy := driven.set_controller(ScriptedController.new().block(driven.sim_tick, true))
	fx.step(driven_units, 1)
	check_eq(driven.combat_state, Unit.CombatState.BLOCKING, "the new controller acts on the next tick")
	dummy.free()
	# Swapping from a held heavy charge releases the button (documented side effect of a handover).
	var charging := fx.spawn(origin + Vector3(60.0, 0.0, 0.0), 0.0, 813, ScriptedController.new().attack(1, 300), 0)
	var charging_units: Array[Unit] = [charging]
	fx.step(charging_units, 30)
	check_eq(charging.combat_state, Unit.CombatState.WINDUP, "charging")
	charging.set_controller(DummyController.new()).free()
	fx.step(charging_units, 30)
	check(charging.combat_state != Unit.CombatState.WINDUP, "after the handover the charge is released")
	for unit: Unit in [reference, subject, driven, charging]:
		unit.free()
	return true


func test_player_to_bot_handover_after_death_keeps_the_unit_valid() -> bool:
	# Phase 3 will give a dead player's army a new body: the controller moves to another unit.
	var origin := Vector3(2900.0, 0.0, 0.0)
	var first := fx.spawn(origin, 0.0, 820, ScriptedController.new().move(0, Vector2(0.0, 1.0)), 0)
	var second := fx.spawn(origin + Vector3(20.0, 0.0, 0.0), 0.0, 821, DummyController.new(), 0)
	var units: Array[Unit] = [first, second]
	fx.step(units, 20)
	first.combat.kill()
	check(first.is_dead, "first unit is dead")
	var controller := first.set_controller(null)
	check(controller is ScriptedController, "controller recovered from the dead unit")
	second.set_controller(controller).free()
	fx.step(units, 20)
	check(second.last_command.move == Vector2(0.0, 1.0), "the controller now drives the other unit")
	check(first.is_dead and first.controller == null, "the corpse has no controller")
	for unit: Unit in [first, second]:
		unit.free()
	return true
