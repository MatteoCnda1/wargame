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
func _begin() -> Vector3:
	_lane += 1
	_unlisten()
	ProjectileSystem.reset()
	return Vector3(-2000.0 + 60.0 * _lane, 0.0, 0.0)


func _ranged_unit(origin: Vector3, yaw: float, unit_id: int, controller: UnitController, army: int, slot: int, stats: UnitStats = null) -> Unit:
	var unit := fx.spawn(origin, yaw, unit_id, controller, army, stats if stats != null else _tough())
	unit.equipment.slot = slot
	unit.ranged.reset()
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


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()
