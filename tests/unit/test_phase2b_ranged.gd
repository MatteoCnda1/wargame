extends TestSuite
## Phase 2b: the bow and the crossbow through the real simulation (UnitRanged, ProjectileSystem, the hit zones, the
## solid shield, the quiver). The maths of the flight alone is in test_phase2b_ballistics.

var fx: Phase2Fixture
var _lane: int = 0
## What the tests hung on the signals of the (static) projectile system: removed after each scenario, because a
## lambda left on a static signal when the script is unloaded takes the engine down at exit.
var _listeners: Array[Array] = []


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true # the geometry of the zones is the one of the greybox; the mannequin has its own tests below
	await fx.setup(tree)


func after_all() -> void:
	_unlisten()
	await fx.teardown()
	ProjectileSystem.reset()


func _listen(source: Signal, callable: Callable) -> void:
	source.connect(callable)
	_listeners.append([source, callable])


func _unlisten() -> void:
	for pair: Array in _listeners:
		var source: Signal = pair[0]
		var callable: Callable = pair[1]
		if source.is_connected(callable):
			source.disconnect(callable)
	_listeners.clear()


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


## A fresh corner of the world: the units of the previous scenario are freed, nothing flies, nothing is stuck.
func _begin(fixed_lane: int = -1) -> Vector3:
	_lane += 1
	_unlisten()
	ProjectileSystem.reset()
	return Vector3(-2000.0 + 60.0 * (_lane if fixed_lane < 0 else fixed_lane), 0.0, 0.0)


func _ranged_unit(origin: Vector3, yaw: float, unit_id: int, controller: UnitController, army: int, slot: int, stats: UnitStats = null) -> Unit:
	var unit := fx.spawn(origin, yaw, unit_id, controller, army, stats if stats != null else _tough())
	unit.equipment.slot = slot
	unit.ranged.reset()
	unit.ranged.set_nocked(true) # the tests of the draw start with an arrow on the string; the nocking has its own
	unit.solid.reset()
	return unit


func _collect(events_out: Array) -> void:
	_listen(ProjectileSystem.events.impact, func(contact: ProjectileSystem.Contact, info: HitInfo) -> void:
		events_out.append([contact.shot.uid, contact.fate, snappedf(contact.point.x, 0.0001), snappedf(contact.point.y, 0.0001),
			snappedf(contact.point.z, 0.0001), contact.zone, snappedf(info.damage, 0.0001) if info != null else -1.0,
			contact.unit.unit_id if contact.unit != null else -1, info.friendly if info != null else false]))


func _no_drag_data(speed: float = 40.0) -> ProjectileData:
	var data := (load("res://game/data/ranged/arrow_war.tres") as ProjectileData).duplicate() as ProjectileData
	data.drag_area = 0.0
	data.reference_speed = speed
	return data


# --- Flight against the closed form ------------------------------------------------------------------------

func test_the_flight_lands_where_the_closed_form_says_without_drag() -> bool:
	var origin := _begin()
	var shooter := _ranged_unit(origin, 0.0, 1, DummyController.new(), 0, 0)
	var data := _no_drag_data()
	var rules := ProjectileSystem.rules
	var results: Array = []
	_listen(ProjectileSystem.events.impact, func(contact: ProjectileSystem.Contact, _info: HitInfo) -> void: results.append(contact))
	var speed := 40.0
	for pitch_degrees: float in [5.0, 20.0, 45.0]:
		results.clear()
		var pitch := deg_to_rad(pitch_degrees)
		var start := origin + Vector3(0.0, 1.5, 0.0)
		var velocity := Vector3(0.0, sin(pitch), -cos(pitch)) * speed
		ProjectileSystem.launch(shooter, data, start, velocity, 0, 1.0)
		fx.step([shooter] as Array[Unit], 400)
		check_eq(results.size(), 1, "one landing at %d degrees" % pitch_degrees)
		if results.is_empty():
			continue
		var contact: ProjectileSystem.Contact = results[0]
		check_eq(contact.fate, ProjectileSystem.Fate.WORLD, "%d degrees: it lands on the ground" % pitch_degrees)
		var vy := speed * sin(pitch)
		var t := (vy + sqrt(vy * vy + 2.0 * rules.gravity * 1.5)) / rules.gravity
		var expected_z := start.z - speed * cos(pitch) * t
		check(absf(contact.point.z - expected_z) < 0.05, "%d degrees: range %.3f against %.3f" % [pitch_degrees, contact.point.z - start.z, expected_z - start.z])
		check(absf(contact.point.y) < 0.02, "%d degrees: on the floor (y %.3f)" % [pitch_degrees, contact.point.y])
		ProjectileSystem.reset()
	shooter.free()
	return true


func test_the_flight_with_drag_matches_the_reference_integrator() -> bool:
	var origin := _begin()
	var shooter := _ranged_unit(origin, 0.0, 1, DummyController.new(), 0, 0)
	var data := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	var rules := ProjectileSystem.rules
	var k := data.drag_k(rules.air_density)
	var results: Array = []
	_listen(ProjectileSystem.events.impact, func(contact: ProjectileSystem.Contact, _info: HitInfo) -> void: results.append(contact))
	for case: Array in [[53.0, 6.0], [53.0, 25.0], [30.0, 15.0]]:
		results.clear()
		var speed: float = case[0]
		var pitch := deg_to_rad(case[1])
		var start := origin + Vector3(0.0, 1.6, 0.0)
		ProjectileSystem.launch(shooter, data, start, Vector3(0.0, sin(pitch), -cos(pitch)) * speed, 0, 1.0)
		fx.step([shooter] as Array[Unit], 600)
		check_eq(results.size(), 1, "one landing (%s)" % [case])
		if results.is_empty():
			continue
		var contact: ProjectileSystem.Contact = results[0]
		var landed_range := start.z - contact.point.z
		# The reference: the same integrator on its own, to the horizontal distance the system found.
		var reference := Ballistics.fly_to_range(speed, pitch, k, rules.gravity, landed_range)
		var height_at_landing := 1.6 + reference[0]
		check(absf(height_at_landing) < 0.1, "%s: the closed loop agrees the shot is at the ground there (%.3f m)" % [case, height_at_landing])
		ProjectileSystem.reset()
	shooter.free()
	return true


# --- A bow shot, end to end --------------------------------------------------------------------------------

## The shooter at the origin looking to -Z, a target `distance` in front of it (greybox zones, chest height).
func _duel(distance: float, shooter_slot: int, script: ScriptedController, target_army: int = 1, target_stats: UnitStats = null) -> Array[Unit]:
	var origin := _begin()
	var shooter := _ranged_unit(origin, 0.0, 10, script, 0, shooter_slot)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 900, DummyController.new(), target_army, target_stats if target_stats != null else _tough())
	return [shooter, target] as Array[Unit]


func test_a_drawn_bow_shoots_an_arrow_that_hits_the_zone_in_front() -> bool:
	var script := ScriptedController.new().look(0, 0.0, -0.015).attack(2, 110)
	var units := _duel(28.0, Unit.WeaponSlot.BOW, script)
	var hits: Array = []
	units[1].hit_received.connect(func(info: HitInfo) -> void: hits.append(info))
	var loosed: Array = []
	units[0].projectile_loosed.connect(func(index: int, tension: float, _muzzle: Vector3, velocity: Vector3) -> void: loosed.append([index, tension, velocity.length()]))
	var ammo_before := units[0].ranged.ammo_left()
	fx.step(units, 300)
	check_eq(loosed.size(), 1, "one arrow loosed")
	check_eq(hits.size(), 1, "and it hit")
	if not hits.is_empty() and not loosed.is_empty():
		var info: HitInfo = hits[0]
		check(info.projectile, "the hit is a projectile")
		check_eq(info.attacker, units[0], "the shooter is known")
		check(not info.friendly, "an enemy")
		check(info.damage > 0.0, "it hurts")
		check(info.impact_speed > 40.0, "at speed (%.1f m/s)" % info.impact_speed)
		check(loosed[0][1] >= 0.99, "from a full draw")
		check(loosed[0][2] > 50.0 and loosed[0][2] < 56.0, "a longbow leaves at 50-55 m/s (%.1f)" % loosed[0][2])
	check_eq(units[0].ranged.ammo_left(), ammo_before - 1, "one arrow gone from the quiver")
	check_eq(ProjectileSystem.stuck.size(), 1, "one arrow is stuck")
	if not ProjectileSystem.stuck.is_empty():
		check_eq(ProjectileSystem.stuck[0].host_kind, ProjectileSystem.HostKind.BODY, "in the body")
	_free(units)
	return true


func test_an_arrow_of_the_own_army_wounds_and_says_so() -> bool:
	var script := ScriptedController.new().look(0, 0.0, -0.015).attack(2, 110)
	var units := _duel(28.0, Unit.WeaponSlot.BOW, script, 0)
	var hits: Array = []
	units[1].hit_received.connect(func(info: HitInfo) -> void: hits.append(info))
	fx.step(units, 300)
	check_eq(hits.size(), 1, "a friend in the line of fire is hit")
	if not hits.is_empty():
		var info: HitInfo = hits[0]
		check(info.friendly, "and the hit is flagged friendly")
		check(info.damage > 0.0, "it hurts all the same")
		check_eq(info.attacker, units[0], "the shooter is known")
	_free(units)
	return true


func test_a_short_draw_is_weaker_and_slower_than_a_full_one() -> bool:
	var results: Array = []
	for hold: int in [24, 120]:
		var script := ScriptedController.new().look(0, 0.0, -0.03).attack(2, hold)
		var units := _duel(15.0, Unit.WeaponSlot.BOW, script)
		var speed: Array = [0.0]
		var damage: Array = [0.0]
		units[0].projectile_loosed.connect(func(_i: int, _t: float, _m: Vector3, velocity: Vector3) -> void: speed[0] = velocity.length())
		units[1].hit_received.connect(func(info: HitInfo) -> void: damage[0] = info.damage)
		fx.step(units, 300)
		results.append([speed[0], damage[0]])
		_free(units)
	check(results[0][0] > 0.0 and results[0][0] < results[1][0], "a quarter draw is slower (%.1f against %.1f m/s)" % [results[0][0], results[1][0]])
	check(results[0][1] < results[1][1], "and does less damage (%.2f against %.2f)" % [results[0][1], results[1][1]])
	return true


# --- Nocking: the hand takes an arrow from the bag first ----------------------------------------------------

## An archer with a bare string (the way a unit really starts).
func _bare_archer(script: ScriptedController, distance: float = 30.0) -> Array[Unit]:
	var units := _duel(distance, Unit.WeaponSlot.BOW, script)
	units[0].ranged.set_nocked(false)
	return units


func test_the_first_arrow_is_taken_from_the_bag_and_nocked_before_the_draw() -> bool:
	var script := ScriptedController.new().look(0, 0.0, -0.015).attack(2, 400)
	var units := _bare_archer(script)
	var shooter := units[0]
	var data := shooter.equipment.bow
	check(not shooter.ranged.nocked, "a bare string at the start")
	var nocked_at: Array = []
	shooter.arrow_nocked.connect(func() -> void: nocked_at.append(shooter.sim_tick))
	var states: Array[int] = []
	for i: int in 300:
		fx.step(units, 1)
		states.append(shooter.ranged.state)
	var runs := Phase2Fixture.runs(states)
	check_eq(runs[1][0], UnitRanged.State.NOCKING, "the first thing after the press is the nocking")
	check(absi(int(runs[1][1]) - data.nock_ticks) <= 1, "it lasts the nock_ticks of the weapon (%d for %d)" % [runs[1][1], data.nock_ticks])
	check_eq(runs[2][0], UnitRanged.State.DRAWING, "then the draw")
	check_eq(nocked_at.size() >= 1, true, "the nocking is announced")
	_free(units)
	return true


func test_released_during_the_nocking_the_arrow_stays_on_the_string_and_the_next_press_draws_at_once() -> bool:
	var data_ticks := 0
	var script := ScriptedController.new().look(0, 0.0, -0.015).attack(2, 40).attack(200, 300)
	var units := _bare_archer(script)
	var shooter := units[0]
	data_ticks = shooter.equipment.bow.nock_ticks
	var loosed: Array = []
	shooter.projectile_loosed.connect(func(index: int, _t: float, _m: Vector3, _v: Vector3) -> void: loosed.append(shooter.sim_tick))
	fx.step(units, 20)
	check_eq(shooter.ranged.state, UnitRanged.State.NOCKING, "nocking")
	fx.step(units, 30) # released at tick 42, the nocking goes on without the finger
	check_eq(shooter.ranged.state, UnitRanged.State.NOCKING, "still nocking after the release")
	fx.step(units, data_ticks)
	check_eq(shooter.ranged.state, UnitRanged.State.READY, "nocked and waiting")
	check(shooter.ranged.nocked, "an arrow is on the string")
	check(loosed.is_empty(), "nothing was shot")
	fx.step(units, 200 - shooter.sim_tick)
	fx.step(units, 4)
	check_eq(shooter.ranged.state, UnitRanged.State.DRAWING, "the next press draws at once, no second nocking")
	_free(units)
	return true


func test_the_string_is_bare_after_a_shot_and_the_next_arrow_is_nocked_again() -> bool:
	var script := ScriptedController.new().look(0, 0.0, -0.015).attack(2, 400)
	var units := _bare_archer(script)
	var shooter := units[0]
	var data := shooter.equipment.bow
	var loosed: Array[int] = []
	shooter.projectile_loosed.connect(func(_i: int, _t: float, _m: Vector3, _v: Vector3) -> void: loosed.append(shooter.sim_tick))
	fx.step(units, data.nock_ticks + data.draw_ticks + 20)
	check_eq(loosed.size(), 0, "held: not shot yet")
	script.at(shooter.sim_tick + 1, {"attack_released": true})
	fx.step(units, 6)
	check_eq(loosed.size(), 1, "the arrow is loosed on release")
	check(not shooter.ranged.nocked, "and the string is bare")
	fx.step(units, data.recovery_ticks)
	check_eq(shooter.ranged.state, UnitRanged.State.READY, "ready again")
	script.at(shooter.sim_tick + 1, {"attack_pressed": true})
	fx.step(units, 4)
	check_eq(shooter.ranged.state, UnitRanged.State.NOCKING, "a new press sends the hand to the bag again")
	_free(units)
	return true


func test_a_jump_a_sprint_a_dodge_a_stagger_or_a_change_of_weapon_stop_the_nocking() -> bool:
	for cause: String in ["jump", "sprint", "dodge", "stagger", "weapon"]:
		var script := ScriptedController.new().look(0, 0.0, -0.015).attack(2, 400)
		var units := _bare_archer(script)
		var shooter := units[0]
		var cancelled: Array = [0]
		shooter.draw_cancelled.connect(func() -> void: cancelled[0] += 1)
		var ammo := shooter.ranged.ammo_left()
		fx.step(units, 30)
		check_eq(shooter.ranged.state, UnitRanged.State.NOCKING, "%s: nocking" % cause)
		match cause:
			"jump":
				script.at(shooter.sim_tick + 1, {"jump": true})
			"sprint":
				script.at(shooter.sim_tick + 1, {"sprint": true, "move": Vector2(0.0, 1.0)})
			"dodge":
				script.dodge(shooter.sim_tick + 1, Vector2(1.0, 0.0))
			"stagger":
				shooter.combat.call("_stagger", 30)
			"weapon":
				script.at(shooter.sim_tick + 1, {"select_weapon": Unit.WeaponSlot.CROSSBOW})
		fx.step(units, 4)
		check(shooter.ranged.state != UnitRanged.State.NOCKING or cause == "weapon", "%s: the nocking stopped" % cause)
		check(not shooter.ranged.nocked, "%s: nothing on the string" % cause)
		check_eq(shooter.ranged.ammo_left(), ammo, "%s: no arrow was used up" % cause)
		_free(units)
	return true


func test_the_rate_of_fire_of_a_longbow_stays_credible() -> bool:
	# Worst case for the target (the archer shoots as fast as the machine lets him): nock, draw, loose at once, again.
	# Realistic case: a second at full draw to aim. Sources of the order of magnitude: docs/TECH.md 5.6.
	var script := ScriptedController.new().look(0, 0.0, -0.015)
	for k: int in 6:
		script.attack(2 + 260 * k, 2 + 90 + 96 + 1) # held for exactly the nocking and the draw: loosed as it gets full
	var units := _bare_archer(script, 40.0)
	var shooter := units[0]
	shooter.ranged.set_ammo(&"arrow", 30)
	var loosed: Array[int] = []
	shooter.projectile_loosed.connect(func(_i: int, _t: float, _m: Vector3, _v: Vector3) -> void: loosed.append(shooter.sim_tick))
	fx.step(units, 1500)
	var data := shooter.equipment.bow
	var minimum_cycle := data.nock_ticks + data.draw_ticks + data.recovery_ticks
	var per_minute_rapid := 3600.0 / float(minimum_cycle)
	var per_minute_aimed := 3600.0 / float(minimum_cycle + 90) # one and a half seconds at full draw
	check(loosed.size() >= 4, "several arrows shot (%d)" % loosed.size())
	check(per_minute_rapid <= 20.0, "rapid fire stays under 20 arrows a minute (%.1f)" % per_minute_rapid)
	check(per_minute_rapid >= 12.0, "and is not slower than the historical rate (%.1f)" % per_minute_rapid)
	check(per_minute_aimed >= 6.0 and per_minute_aimed <= 12.5, "aimed fire is in the 6 to 12 a minute usually quoted (%.1f)" % per_minute_aimed)
	_free(units)
	return true


# --- The air limit and the sights do not depend on who ticks first (review fixes) ---------------------------------

func _two_archers_at_the_limit(reverse: bool) -> Array:
	var rules := ProjectileSystem.rules
	var saved := rules.max_in_flight
	rules.max_in_flight = 1
	var origin := _begin(0)
	var specs: Array = []
	for i: int in 2:
		var script := ScriptedController.new().look(0, 0.0, -0.015).attack(2, 112)
		specs.append([10 + i, origin + Vector3(3.0 * i, 0.0, 0.0), script])
	if reverse:
		specs.reverse()
	var units: Array[Unit] = []
	for spec: Array in specs:
		units.append(_ranged_unit(spec[1], 0.0, spec[0], spec[2], 0, Unit.WeaponSlot.BOW))
	var result: Array = []
	var refused: Array = [0]
	_listen(ProjectileSystem.events.refused, func(_shot: ProjectileSystem.Shot) -> void: refused[0] += 1)
	for unit: Unit in units:
		unit.projectile_loosed.connect(func(index: int, _t: float, _m: Vector3, _v: Vector3) -> void: result.append(["loosed", unit.unit_id, index]))
	fx.step(units, 130)
	for unit: Unit in units:
		result.append(["ammo", unit.unit_id, unit.ranged.ammo_left()])
	result.sort()
	result.append(["refused", refused[0]])
	rules.max_in_flight = saved
	_free(units)
	return result


func test_the_limit_of_projectiles_in_the_air_goes_to_the_lowest_unit_id_and_the_other_arrow_comes_back() -> bool:
	var forward := _two_archers_at_the_limit(false)
	var backward := _two_archers_at_the_limit(true)
	check_eq(forward, backward, "the same in both orders of creation")
	check(["loosed", 10, 0] in forward and not (["loosed", 11, 0] in forward), "unit 10 gets the place in the air, unit 11 does not (%s)" % [forward])
	var quiver := UnitRanged.new()
	check(["ammo", 11, 24] in forward and ["ammo", 10, 23] in forward, "unit 11 keeps its arrow, unit 10 spent one (%s)" % [forward])
	check(["refused", 1] in forward, "one shot refused")
	quiver.free()
	return true


func test_the_sights_of_a_shot_do_not_depend_on_which_speed_filled_the_cache_first() -> bool:
	var origin := _begin(0)
	var unit := _ranged_unit(origin, 0.0, 10, DummyController.new(), 0, Unit.WeaponSlot.BOW)
	var data := unit.equipment.bow
	var speeds: Array[float] = [40.0, 40.2, 31.37, 31.4, 25.0]
	UnitRanged.clear_zeroing_cache()
	var forward: Array[float] = []
	for speed: float in speeds:
		forward.append(unit.ranged.zeroing_pitch(data, speed))
	UnitRanged.clear_zeroing_cache()
	var backward: Array[float] = []
	var reversed := speeds.duplicate()
	reversed.reverse()
	for speed: float in reversed:
		backward.append(unit.ranged.zeroing_pitch(data, speed))
	backward.reverse()
	check_eq(backward, forward, "the same sights from a cache filled in the opposite order")
	check(forward[0] > forward[4] or forward[0] < forward[4], "and the sights do change with the speed")
	_free([unit] as Array[Unit])
	return true


func test_a_release_before_the_minimum_draw_shoots_nothing() -> bool:
	var script := ScriptedController.new().attack(2, 2)
	var units := _duel(15.0, Unit.WeaponSlot.BOW, script)
	var before := units[0].ranged.ammo_left()
	var cancelled: Array = [0]
	units[0].draw_cancelled.connect(func() -> void: cancelled[0] += 1)
	fx.step(units, 120)
	check_eq(units[0].ranged.ammo_left(), before, "the arrow is still in the quiver")
	check_eq(ProjectileSystem.in_flight_count() + ProjectileSystem.stuck.size(), 0, "nothing flew")
	check_eq(units[0].ranged.state, UnitRanged.State.READY, "back to ready")
	_free(units)
	return true


func test_holding_the_full_draw_costs_stamina_and_loosens_the_aim() -> bool:
	var script := ScriptedController.new().attack(2, 1000)
	var units := _duel(15.0, Unit.WeaponSlot.BOW, script)
	var shooter := units[0]
	fx.step(units, 130) # the draw is done by now (96 ticks)
	check_eq(shooter.ranged.state, UnitRanged.State.HELD, "the string is held")
	var data := shooter.equipment.bow
	var early := _sway(shooter, units, 10)
	var stamina_early := shooter.stamina.value
	fx.step(units, 360)
	var late := _sway(shooter, units, 10)
	check(shooter.stamina.value < stamina_early, "holding the draw tires (%.1f to %.1f)" % [stamina_early, shooter.stamina.value])
	check(late > early, "the aim sways more after a long hold (%.5f against %.5f rad)" % [late, early])
	check(late <= deg_to_rad(data.tremble_max_degrees + data.tremble_tired_degrees + 0.5) * 1.001, "within the cap (%.5f rad)" % late)
	_free(units)
	return true


## The largest sway seen over `ticks` ticks.
func _sway(shooter: Unit, units: Array[Unit], ticks: int) -> float:
	var worst := 0.0
	for i: int in ticks:
		fx.step(units, 1)
		worst = maxf(worst, shooter.ranged.aim_offset.length())
	return worst


# --- Shield, pick up, cap ----------------------------------------------------------------------------------

func test_a_raised_shield_stops_the_arrow_and_holds_it() -> bool:
	var script := ScriptedController.new().look(0, 0.0, -0.0136).attack(2, 112)
	var guard := ScriptedController.new().look(0, PI).block(0, true)
	var units := _duel(28.0, Unit.WeaponSlot.BOW, script)
	units[1].set_controller(guard).free()
	var impacts: Array = []
	_collect(impacts)
	var blocked: Array = []
	units[1].blocked.connect(func(info: HitInfo) -> void: blocked.append(info))
	var health_before := units[1].health_value
	var lowest: Array = [units[1].stamina_value]
	units[1].stamina_changed.connect(func(value: float, _max: float) -> void: lowest[0] = minf(lowest[0], value))
	var stamina_before := units[1].stamina_value
	fx.step(units, 260)
	check_eq(impacts.size(), 1, "one impact")
	if impacts.is_empty():
		_free(units)
		return true
	check_eq(impacts[0][1], ProjectileSystem.Fate.SHIELD, "it hit the shield")
	check_eq(blocked.size(), 1, "the bearer is told")
	if not blocked.is_empty():
		check(blocked[0].blocked and blocked[0].projectile, "a blocked projectile")
	check_eq(units[1].health_value, health_before, "no wound")
	check(lowest[0] < stamina_before, "the shield pays a little stamina (%.2f)" % (stamina_before - lowest[0]))
	check_eq(ProjectileSystem.stuck.size(), 1, "the arrow is stuck")
	if not ProjectileSystem.stuck.is_empty():
		var item: ProjectileSystem.Stuck = ProjectileSystem.stuck[0]
		check_eq(item.host_kind, ProjectileSystem.HostKind.SHIELD, "in the shield")
		var pose := ProjectileSystem.stuck_pose(item)
		var before_move: Vector3 = pose[0]
		# The arrow follows the shield: the unit steps aside and the tip goes with it.
		units[1].global_position += Vector3(1.0, 0.0, 0.0)
		var moved: Vector3 = ProjectileSystem.stuck_pose(item)[0]
		check(absf((moved - before_move).x - 1.0) < 0.001, "it follows the shield")
		units[1].global_position -= Vector3(1.0, 0.0, 0.0)
	# The enemy cannot pull it out of a living shield; the bearer can, and gets the arrow back.
	units[0].ranged.reset()
	units[0].global_position = units[1].global_position + Vector3(0.0, 0.0, -1.0) # right next to the bearer, within reach
	check_eq(ProjectileSystem.pick_up(units[0]), 0, "an enemy standing next to him does not take it back from a living hostile")
	var held := units[1].ranged.ammo_count(&"arrow")
	check_eq(ProjectileSystem.pick_up(units[1]), 1, "its bearer pulls it out")
	check_eq(units[1].ranged.ammo_count(&"arrow"), held + 1, "and the arrow is in the quiver")
	check(ProjectileSystem.stuck.is_empty(), "nothing stuck any more")
	_free(units)
	return true


func test_an_arrow_in_a_dead_body_can_be_pulled_out_by_anyone() -> bool:
	var script := ScriptedController.new().look(0, 0.0, -0.015).attack(2, 112)
	var weak := UnitStats.new()
	weak.max_health = 1.0
	var units := _duel(28.0, Unit.WeaponSlot.BOW, script, 1, weak)
	units[1].auto_tick = false
	var died: Array = []
	units[1].died.connect(func(info: HitInfo) -> void: died.append(info))
	fx.step(units, 260)
	check_eq(died.size(), 1, "the arrow killed (one health point)")
	if not died.is_empty():
		check(died[0].projectile and died[0].lethal, "a lethal projectile hit")
	check(units[1].is_dead, "dead")
	check_eq(ProjectileSystem.stuck.size(), 1, "the arrow is in the body")
	# The shooter stands next to the body, presses interact.
	units[0].global_position = units[1].global_position + Vector3(0.0, 0.0, 1.0)
	var before := units[0].ranged.ammo_count(&"arrow")
	check_eq(ProjectileSystem.pick_up(units[0]), 1, "taken out of the dead")
	check_eq(units[0].ranged.ammo_count(&"arrow"), before + 1, "and returned")
	_free(units)
	return true


func test_interact_takes_the_arrows_in_reach_and_stops_at_a_full_quiver() -> bool:
	var origin := _begin()
	var script := ScriptedController.new()
	var shooter := _ranged_unit(origin, 0.0, 1, script, 0, Unit.WeaponSlot.BOW)
	var data := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	var units: Array[Unit] = [shooter]
	for i: int in 5:
		ProjectileSystem.launch(shooter, data, origin + Vector3(0.2 * i - 0.4, 1.0, -0.6), Vector3(0.0, -20.0, -1.0), i, 1.0)
	fx.step(units, 30)
	check_eq(ProjectileSystem.stuck.size(), 5, "five arrows in the ground")
	var capacity := shooter.ranged.ammo_capacity(&"arrow")
	shooter.ranged.set_ammo(&"arrow", capacity - 3)
	script.at(shooter.sim_tick + 1, {"interact": true})
	fx.step(units, 4)
	check_eq(shooter.ranged.ammo_count(&"arrow"), capacity, "the quiver is full again")
	check_eq(ProjectileSystem.stuck.size(), 2, "the two it had no room for stay on the ground")
	_free(units)
	return true


func test_the_oldest_stuck_arrows_disappear_beyond_the_cap() -> bool:
	var origin := _begin()
	var shooter := _ranged_unit(origin, 0.0, 1, DummyController.new(), 0, Unit.WeaponSlot.BOW)
	var data := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	var rules := ProjectileSystem.rules
	var saved := rules.max_stuck
	rules.max_stuck = 7
	var removed: Array = []
	_listen(ProjectileSystem.events.stuck_removed, func(item: ProjectileSystem.Stuck) -> void: removed.append(item.seq))
	var units: Array[Unit] = [shooter]
	for i: int in 12:
		ProjectileSystem.launch(shooter, data, origin + Vector3(1.0 * i, 1.0, -5.0), Vector3(0.0, -20.0, -1.0), i, 1.0)
	fx.step(units, 30)
	rules.max_stuck = saved
	check_eq(ProjectileSystem.stuck.size(), 7, "capped at 7")
	check_eq(removed.size(), 5, "five went")
	var seqs: Array = ProjectileSystem.stuck.map(func(item: ProjectileSystem.Stuck) -> int: return item.seq)
	check(seqs.min() > removed.max(), "the ones that went were the oldest (kept %s, gone %s)" % [seqs, removed])
	_free(units)
	return true


# --- Crossbow ----------------------------------------------------------------------------------------------

func test_the_crossbow_shoots_then_reloads_for_its_full_time() -> bool:
	var script := ScriptedController.new().look(0, 0.0, -0.01).attack(2).attack(3)
	var units := _duel(30.0, Unit.WeaponSlot.CROSSBOW, script)
	var shooter := units[0]
	var data := shooter.equipment.crossbow
	var bolts := shooter.ranged.ammo_count(&"bolt")
	var shots: Array = []
	shooter.projectile_loosed.connect(func(_i: int, _t: float, _m: Vector3, velocity: Vector3) -> void: shots.append([shooter.sim_tick, velocity.length()]))
	var finished: Array = []
	shooter.reload_finished.connect(func() -> void: finished.append(shooter.sim_tick))
	var hits: Array = []
	units[1].hit_received.connect(func(info: HitInfo) -> void: hits.append(info))
	check(shooter.ranged.loaded, "it starts with a bolt on the string")
	fx.step(units, 40)
	check_eq(shots.size(), 1, "one bolt shot")
	if not shots.is_empty():
		check(shots[0][1] >= data.full_speed * 0.99, "at its full speed (%.1f m/s)" % shots[0][1])
	check_eq(shooter.ranged.ammo_count(&"bolt"), bolts, "the bolt of the string was already out of the quiver")
	check(not shooter.ranged.loaded, "the string is slack")
	check_eq(shooter.ranged.state, UnitRanged.State.RELOADING, "winding up")
	fx.step(units, 100)
	check(shooter.ranged.reload_progress() > 0.3 and shooter.ranged.reload_progress() < 0.8, "half way (%.2f)" % shooter.ranged.reload_progress())
	check_eq(shots.size(), 1, "a second click does nothing while reloading")
	fx.step(units, 200)
	check_eq(finished.size(), 1, "the reload finished")
	if not finished.is_empty() and not shots.is_empty():
		var took: int = finished[0] - shots[0][0]
		check(took >= data.reload_ticks and took <= data.reload_ticks + data.recovery_ticks + 12, "after the reload time (%d ticks for %d)" % [took, data.reload_ticks])
	check(shooter.ranged.loaded, "loaded again")
	check_eq(shooter.ranged.ammo_count(&"bolt"), bolts - 1, "one bolt out of the quiver")
	check_eq(hits.size(), 1, "the bolt hit")
	_free(units)
	return true


func test_a_jump_interrupts_the_reload_and_the_winding_starts_again() -> bool:
	var script := ScriptedController.new().attack(2).attack(3)
	var units := _duel(30.0, Unit.WeaponSlot.CROSSBOW, script)
	var shooter := units[0]
	var data := shooter.equipment.crossbow
	var interrupted: Array = [0]
	shooter.reload_interrupted.connect(func() -> void: interrupted[0] += 1)
	var finished: Array = []
	shooter.reload_finished.connect(func() -> void: finished.append(shooter.sim_tick))
	fx.step(units, 150)
	check_eq(shooter.ranged.state, UnitRanged.State.RELOADING, "winding up")
	script.at(shooter.sim_tick + 1, {"jump": true})
	var interrupted_at := shooter.sim_tick + 1
	fx.step(units, 4)
	check_eq(interrupted[0], 1, "told that the reload was interrupted")
	check(shooter.ranged.reload_progress() < 0.1, "the progress is lost (%.2f)" % shooter.ranged.reload_progress())
	fx.step(units, data.reload_ticks + 120)
	check_eq(finished.size(), 1, "it finishes after starting over")
	if not finished.is_empty():
		check(finished[0] - interrupted_at >= data.reload_ticks, "a whole new reload (%d ticks)" % (finished[0] - interrupted_at))
	_free(units)
	return true


func test_a_stagger_or_a_change_of_weapon_also_stops_the_reload() -> bool:
	var script := ScriptedController.new().attack(2).attack(3)
	var units := _duel(30.0, Unit.WeaponSlot.CROSSBOW, script)
	var shooter := units[0]
	var interrupted: Array = [0]
	shooter.reload_interrupted.connect(func() -> void: interrupted[0] += 1)
	fx.step(units, 120)
	check_eq(shooter.ranged.state, UnitRanged.State.RELOADING, "winding up")
	script.at(shooter.sim_tick + 1, {"select_weapon": Unit.WeaponSlot.SWORD})
	fx.step(units, 60)
	check_eq(interrupted[0], 1, "the change of weapon stopped it")
	check_eq(shooter.equipment.slot, Unit.WeaponSlot.SWORD, "the sword is in the hand")
	check_eq(shooter.ranged.state, UnitRanged.State.NONE, "no ranged state with the sword")
	check(shooter.solid.has_shield, "and the shield is back in the simulation")
	_free(units)
	return true


func test_no_guard_and_no_sword_with_a_bow_in_the_hands() -> bool:
	var script := ScriptedController.new().block(0, true).attack(30)
	var units := _duel(30.0, Unit.WeaponSlot.BOW, script)
	var shooter := units[0]
	fx.step(units, 60)
	check(not shooter.combat.is_blocking(), "no guard with a bow")
	check_eq(shooter.combat_state, Unit.CombatState.IDLE, "still idle (a click draws the string, it does not swing a sword)")
	check(shooter.solid.slung and not shooter.solid.blocks_movement(), "the shield hangs on the back: it stops arrows but is no obstacle on the ground")
	_free(units)
	return true


# --- Armour ------------------------------------------------------------------------------------------------

func test_a_bolt_goes_through_armour_better_than_an_arrow() -> bool:
	var rules := load("res://game/data/combat/damage_rules.tres") as DamageRules
	var arrow := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	var bolt := load("res://game/data/ranged/bolt_quarrel.tres") as ProjectileData
	var bare := DamageModel.compute_projectile(arrow, 45.0, rules, null, Unit.Zone.TORSO).damage
	check(bare > 0.0, "an arrow hurts an unarmoured man (%.1f)" % bare)
	var last_ratio := 2.0
	for path: String in ["gambeson", "mail", "plate_partial", "plate_full"]:
		var armor := load("res://game/data/combat/%s.tres" % path) as ArmorData
		var arrow_damage := DamageModel.compute_projectile(arrow, 45.0, rules, armor, Unit.Zone.TORSO).damage
		var bolt_damage := DamageModel.compute_projectile(bolt, 45.0, rules, armor, Unit.Zone.TORSO).damage
		var bolt_bare := DamageModel.compute_projectile(bolt, 45.0, rules, null, Unit.Zone.TORSO).damage
		check(arrow_damage <= bare, "%s: armour never makes an arrow worse (%.2f)" % [path, arrow_damage])
		check(bolt_damage / bolt_bare >= arrow_damage / bare - 0.0001, "%s: the bolt keeps a larger share of its damage than the arrow (%.2f against %.2f)" % [path, bolt_damage / bolt_bare, arrow_damage / bare])
		check(bolt_damage > arrow_damage, "%s: and does more in absolute (%.1f against %.1f)" % [path, bolt_damage, arrow_damage])
		last_ratio = arrow_damage / bare
	check(last_ratio < 1.0, "full plate stops some of an arrow (%.2f kept)" % last_ratio)
	var slow := DamageModel.compute_projectile(arrow, 20.0, rules, null, Unit.Zone.TORSO).damage
	check(slow < bare, "a slow arrow hurts less (%.1f against %.1f)" % [slow, bare])
	return true


func test_a_shot_to_the_head_hurts_more_than_one_to_the_leg() -> bool:
	var rules := load("res://game/data/combat/damage_rules.tres") as DamageRules
	var arrow := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	var head := DamageModel.compute_projectile(arrow, 50.0, rules, null, Unit.Zone.HEAD).damage
	var torso := DamageModel.compute_projectile(arrow, 50.0, rules, null, Unit.Zone.TORSO).damage
	var legs := DamageModel.compute_projectile(arrow, 50.0, rules, null, Unit.Zone.LEGS).damage
	check(head > torso and torso > legs, "head %.1f > torso %.1f > legs %.1f" % [head, torso, legs])
	return true


# --- Determinism -------------------------------------------------------------------------------------------

## Three archers shoot at two men (one behind a raised shield) in a crossfire; returns every impact and every hit.
## `reverse`: the units are created and ticked in the opposite order. `bare_shooters`: the archers have no visual at all.
func _volley(reverse: bool, bare_shooters: bool) -> Array:
	var origin := _begin(0)
	var specs: Array = []
	var aims: Array[Vector3] = [Vector3(-1.0, 0.0, -28.0), Vector3(2.0, 0.0, -29.0)]
	for i: int in 3:
		var from := Vector3(3.0 * (i - 1), 0.0, 0.0)
		var to := aims[i % 2]
		var yaw := atan2(-(to.x - from.x), -(to.z - from.z))
		var script := ScriptedController.new().look(0, yaw, -0.0136).attack(2 + 7 * i, 50 + 8 * i).attack(130 + 3 * i, 190)
		specs.append(["archer", 10 + i, origin + from, 0.0, 0, script])
	specs.append(["guard", 900, origin + aims[0], PI, 1, ScriptedController.new().look(0, PI).block(0, true)])
	specs.append(["target", 901, origin + aims[1], PI, 1, DummyController.new()])
	if reverse:
		specs.reverse()
	var units: Array[Unit] = []
	for spec: Array in specs:
		var unit: Unit
		if spec[0] == "archer" and bare_shooters:
			unit = _spawn_bare(spec[2], spec[3], spec[1], spec[5], spec[4])
			unit.equipment.slot = Unit.WeaponSlot.BOW
			unit.ranged.reset()
			unit.ranged.set_nocked(true)
		elif spec[0] == "archer":
			unit = _ranged_unit(spec[2], spec[3], spec[1], spec[5], spec[4], Unit.WeaponSlot.BOW)
		else:
			unit = fx.spawn(spec[2], spec[3], spec[1], spec[5], spec[4], _tough())
		units.append(unit)
	var log: Array = []
	_collect(log)
	var started := CombatResolver.tick
	for unit: Unit in units:
		unit.hit_received.connect(func(info: HitInfo) -> void: log.append(["hit", unit.unit_id, info.tick - started, snappedf(info.damage, 0.0001), info.zone, snappedf(info.impact_speed, 0.001)]))
		unit.blocked.connect(func(info: HitInfo) -> void: log.append(["blocked", unit.unit_id, info.tick - started, info.shot_uid]))
	fx.step(units, 420)
	var stuck: Array = ProjectileSystem.stuck.map(func(item: ProjectileSystem.Stuck) -> Array:
		return [item.uid, item.host_kind, snappedf(item.position.x, 0.0001), snappedf(item.position.y, 0.0001), snappedf(item.position.z, 0.0001)])
	log.append(stuck)
	for unit: Unit in units:
		unit.free()
	return log


func _spawn_bare(position: Vector3, yaw: float, unit_id: int, controller: UnitController, army: int) -> Unit:
	var unit := UnitSpawner.UNIT_SCENE.instantiate() as Unit
	var visual := unit.get_node("Visual")
	unit.remove_child(visual)
	visual.free()
	unit.stats = _tough()
	unit.unit_id = unit_id
	unit.army_id = army
	unit.auto_tick = false
	unit.position = position
	unit.rotation.y = yaw
	fx.root.add_child(unit)
	unit.set_controller(controller)
	return unit


func test_a_volley_is_the_same_in_any_order_and_without_a_visual_on_the_shooters() -> bool:
	var reference := _volley(false, false)
	var impacts := reference.filter(func(entry: Variant) -> bool: return entry is Array and entry.size() == 9)
	var hits := reference.filter(func(entry: Variant) -> bool: return entry is Array and not entry.is_empty() and entry[0] is String and entry[0] == "hit")
	var blocks := reference.filter(func(entry: Variant) -> bool: return entry is Array and not entry.is_empty() and entry[0] is String and entry[0] == "blocked")
	check(impacts.size() >= 4, "the volley lands (%d impacts)" % impacts.size())
	check(not hits.is_empty() and not blocks.is_empty(), "wounds (%d) and a guard (%d)" % [hits.size(), blocks.size()])
	check_eq(_volley(false, false), reference, "the same twice")
	check_eq(_volley(true, false), reference, "created and ticked in the opposite order")
	check_eq(_volley(false, true), reference, "archers without any visual")
	check_eq(_volley(true, true), reference, "opposite order and no visual")
	return true


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()
