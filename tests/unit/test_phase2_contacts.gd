extends TestSuite
## Phase 2: solid bodies and shields (UnitContacts): distance at contact, the shield that stops a head, the
## shield clash and what it does to both fighters, the shove (bounded, stopped by death), and the rule that
## none of it depends on the order of the units, on the camera, or on having a visual at all.

const EPS: float = 0.0001
const BLOCKING := Unit.CombatState.BLOCKING

var fx: Phase2Fixture
var _spot: int = 0
var _clash_runs: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	Unit.report_setup_errors = false


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_spot += 1
	# Spots are spread along x: the units walk along z, so every run rounds the same way (the same z).
	return Vector3(2000.0 + float(_spot) * 25.0, 0.0, 0.0)


func _stats() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


func _axis_distance(a: Unit, b: Unit) -> float:
	var offset := b.global_position - a.global_position
	offset.y = 0.0
	return offset.length()


## Two units `gap` metres apart, facing each other. `script_a` / `script_b` drive them. Returns [a, b].
func _face_off(gap: float, script_a: UnitController, script_b: UnitController, ids: Vector2i = Vector2i(5000, 5001)) -> Array[Unit]:
	var origin := _origin()
	var a := fx.spawn(origin, 0.0, ids.x, script_a, 0, _stats())
	var b := fx.spawn(origin + Vector3(0.0, 0.0, -gap), PI, ids.y, script_b, 1, _stats())
	return [a, b]


## A unit, with no Visual node at all when `bare` (a server). The node is removed before the unit enters the tree.
func _spawn(position: Vector3, yaw: float, unit_id: int, controller: UnitController, army_id: int, bare: bool) -> Unit:
	if not bare:
		return fx.spawn(position, yaw, unit_id, controller, army_id, _stats())
	var unit := UnitSpawner.UNIT_SCENE.instantiate() as Unit
	var visual := unit.get_node("Visual")
	unit.remove_child(visual)
	visual.free()
	unit.stats = _stats()
	unit.unit_id = unit_id
	unit.army_id = army_id
	unit.auto_tick = false
	unit.position = position
	unit.rotation.y = yaw
	fx.root.add_child(unit)
	unit.set_controller(controller)
	return unit


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		unit.free()


# --- Distance at contact -----------------------------------------------------------------------------

func test_units_do_not_collide_with_each_other_in_the_engine_any_more() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 5100)
	check_eq(unit.collision_mask & Unit.COLLISION_LAYER, 0, "the unit mask leaves the units layer out: UnitContacts is the only thing that separates them")
	check_eq(unit.collision_mask & 3, 3, "the world and the vegetation are still solid")
	unit.free()
	return true


func test_two_overlapping_standing_units_are_pushed_apart_by_halves() -> bool:
	var units := _face_off(0.4, null, null)
	var start_a := units[0].global_position
	var start_b := units[1].global_position
	fx.step(units, 30)
	check(_axis_distance(units[0], units[1]) >= 0.7 - 0.01, "the capsules end up touching, not overlapping (%.3f m)" % _axis_distance(units[0], units[1]))
	var moved_a := units[0].global_position.distance_to(start_a)
	var moved_b := units[1].global_position.distance_to(start_b)
	check(absf(moved_a - moved_b) < 0.01, "both give way by the same amount (%.3f, %.3f)" % [moved_a, moved_b])
	_free(units)
	return true


func test_a_walker_is_stopped_by_a_unit_that_stands_still() -> bool:
	var walker_script := ScriptedController.new().move(0, Vector2(0.0, 1.0))
	var units := _face_off(3.0, walker_script, null)
	var stander_start := units[1].global_position
	fx.step(units, 150)
	var distance := _axis_distance(units[0], units[1])
	check(distance >= 0.7 - 0.01 and distance < 0.8, "the walker stops at the body of the other (%.3f m)" % distance)
	check(units[1].global_position.distance_to(stander_start) < 0.25, "the unit that stands is hardly moved (%.3f m)" % units[1].global_position.distance_to(stander_start))
	_free(units)
	return true


func test_a_raised_shield_stops_the_capsule_and_the_head_of_the_opponent() -> bool:
	var guard := ScriptedController.new().block(0, true)
	var walker := ScriptedController.new().look(0, PI).move(10, Vector2(0.0, 1.0))
	var units := _face_off(3.0, guard, walker)
	fx.step(units, 150)
	var holder := units[0]
	var other := units[1]
	var distance := _axis_distance(holder, other)
	var stance: ShieldStance = holder.equipment.shield.stance
	var surface := stance.raised_position.z + stance.thickness * 0.5
	check(distance >= surface + other.stats.radius - 0.02, "the capsule stops on the shield (%.3f m, shield surface %.3f m ahead)" % [distance, surface])
	check(distance <= 0.9, "and the two axes stay within 0.9 m (%.3f)" % distance)
	var head := other.get_socket(&"head")
	var ahead := (head.global_position - holder.global_position).dot(Vector3.FORWARD.rotated(Vector3.UP, holder.look_yaw))
	check(ahead >= surface - 0.01, "the head of the opponent is on the far side of the shield (%.3f m from the axis, shield at %.3f)" % [ahead, surface])
	_free(units)
	return true


func test_an_allied_shield_is_solid_only_when_the_rules_say_so() -> bool:
	# The same walker, once an enemy and once an ally of the unit that holds the shield up.
	var rules := UnitContacts.rules
	var kept := rules.allied_shields_solid
	var result: Array[float] = []
	for setting: Array in [[true, 1], [false, 1], [false, 0]]: # [allied shields solid, army of the walker]
		rules.allied_shields_solid = setting[0]
		var origin := _origin()
		var holder := fx.spawn(origin, 0.0, 7470, ScriptedController.new().block(0, true), 0, _stats())
		var walker := fx.spawn(origin + Vector3(0.0, 0.0, -3.0), PI, 7471, ScriptedController.new().look(0, PI).move(10, Vector2(0.0, 1.0)), setting[1], _stats())
		var units: Array[Unit] = [holder, walker]
		fx.step(units, 150)
		result.append(_axis_distance(holder, walker))
		_free(units)
	rules.allied_shields_solid = kept
	check(result[0] > 0.75, "an enemy is stopped by the shield (%.3f m)" % result[0])
	check(result[1] > 0.75, "an enemy is stopped by it whatever the rule for allies (%.3f m)" % result[1])
	check(result[2] < 0.72, "an ally only meets the body when allied shields are not solid (%.3f m)" % result[2])
	return true


func test_shield_against_shield_the_axes_stay_between_0_7_and_0_9_m() -> bool:
	var units := _face_off(3.0, ScriptedController.new().block(0, true).move(10, Vector2(0.0, 1.0)), ScriptedController.new().look(0, PI).block(0, true).move(10, Vector2(0.0, 1.0)))
	var closest := 100.0
	for i: int in 150:
		fx.step(units)
		closest = minf(closest, _axis_distance(units[0], units[1]))
	check(closest >= 0.7 and closest <= 0.92, "two raised shields meet at %.3f m between the axes (the closest they got)" % closest)
	var solo_a := _face_off(3.0, ScriptedController.new().block(0, true), ScriptedController.new().look(0, PI).move(10, Vector2(0.0, 1.0)))
	fx.step(solo_a, 150)
	check(_axis_distance(solo_a[0], solo_a[1]) >= 0.78, "one raised shield against a body: %.3f m" % _axis_distance(solo_a[0], solo_a[1]))
	_free(units)
	_free(solo_a)
	return true


func test_nothing_changes_away_from_a_contact() -> bool:
	var origin := _origin()
	var alone := fx.spawn(origin, 0.0, 5200, ScriptedController.new().move(0, Vector2(0.0, 1.0)).block(40, true).move(70, Vector2(1.0, 0.0)), 0, _stats())
	var alone_list: Array[Unit] = [alone]
	var path_alone: Array[Vector3] = []
	for i: int in 160:
		fx.step(alone_list)
		path_alone.append(alone.global_position - origin)
	var origin_2 := _origin()
	var runner := fx.spawn(origin_2, 0.0, 5300, ScriptedController.new().move(0, Vector2(0.0, 1.0)).block(40, true).move(70, Vector2(1.0, 0.0)), 0, _stats())
	var near := fx.spawn(origin_2 + Vector3(9.0, 0.0, -9.0), 0.0, 5301, ScriptedController.new().move(0, Vector2(-1.0, 0.0)), 1, _stats())
	var list: Array[Unit] = [runner, near]
	var same := true
	for i: int in 160:
		fx.step(list)
		same = same and (runner.global_position - origin_2).is_equal_approx(path_alone[i])
	check(same, "a unit moves exactly the same with a unit around (more than a reach away) as alone")
	alone.free()
	runner.free()
	near.free()
	return true


# --- Clash ---------------------------------------------------------------------------------------------

func _clash_run(list_swapped: bool, created_swapped: bool, drop_visuals: bool) -> Dictionary:
	var origin := _origin()
	# Each run has its own ids (a pair is remembered by its ids), the log tells them back as 5400 and 5401.
	var shift := _clash_runs * 10
	_clash_runs += 1
	var script_a := ScriptedController.new().block(0, true).move(20, Vector2(0.0, 1.0)).move(110, Vector2(0.0, 0.0))
	var script_b := ScriptedController.new().look(0, PI).block(0, true).move(20, Vector2(0.0, 1.0)).move(110, Vector2(0.0, 0.0)).sprint(20, true)
	var a: Unit
	var b: Unit
	if created_swapped:
		b = _spawn(origin + Vector3(0.0, 0.0, -4.0), PI, 5401 + shift, script_b, 1, drop_visuals)
		a = _spawn(origin, 0.0, 5400 + shift, script_a, 0, drop_visuals)
	else:
		a = _spawn(origin, 0.0, 5400 + shift, script_a, 0, drop_visuals)
		b = _spawn(origin + Vector3(0.0, 0.0, -4.0), PI, 5401 + shift, script_b, 1, drop_visuals)
	var log: Array = []
	var started := CombatResolver.tick
	for pair: Array in [["A", a], ["B", b]]:
		var tag: String = pair[0]
		var unit: Unit = pair[1]
		unit.shield_clashed.connect(func(other: Unit, _point: Vector3, strength: float) -> void: log.append([tag, "clash", other.unit_id - shift, snappedf(strength, 0.0001), CombatResolver.tick - started]))
		unit.blocked.connect(func(_info: HitInfo) -> void: log.append([tag, "blocked"]))
	var list: Array[Unit] = []
	if list_swapped:
		list.append_array([b, a])
	else:
		list.append_array([a, b])
	var trace: Array = []
	for i: int in 160:
		fx.step(list)
		trace.append([(a.global_position - origin), (b.global_position - origin), a.combat_state, b.combat_state, snappedf(a.stamina_value, 0.0001), snappedf(b.stamina_value, 0.0001)])
	var result := {"log": log, "trace": trace, "a": a, "b": b, "origin": origin}
	return result


func test_two_shields_that_meet_make_a_clash_that_pushes_both_back() -> bool:
	var run := _clash_run(false, false, false)
	var log: Array = run["log"]
	var clashes := log.filter(func(entry: Array) -> bool: return entry[1] == "clash")
	check(clashes.size() >= 2 and clashes.size() % 2 == 0, "every clash is told to both units (%d entries)" % clashes.size())
	check(clashes.any(func(entry: Array) -> bool: return entry[0] == "A" and entry[2] == 5401), "A is told that it met B")
	check(clashes.any(func(entry: Array) -> bool: return entry[0] == "B" and entry[2] == 5400), "B is told that it met A")
	for entry: Array in clashes:
		check(entry[3] > 0.0 and entry[3] <= 2.0, "the strength is a positive number, capped (%s)" % entry[3])
	var trace: Array = run["trace"]
	var a: Unit = run["a"]
	var b: Unit = run["b"]
	var closest := 100.0
	var tick_of_closest := 0
	for i: int in trace.size():
		var d := ((trace[i][0] as Vector3) - (trace[i][1] as Vector3)).length()
		if d < closest:
			closest = d
			tick_of_closest = i
	var clash_tick: int = clashes[0][4]
	var farthest_after := 0.0
	for i: int in range(clash_tick, mini(clash_tick + 25, trace.size())):
		farthest_after = maxf(farthest_after, ((trace[i][0] as Vector3) - (trace[i][1] as Vector3)).length())
	check(farthest_after > closest + 0.05, "after the clash the two are pushed further apart (%.3f m) than at the closest (%.3f m)" % [farthest_after, closest])
	check(a.stamina_value < a.stamina.max_value - 2.0 and b.stamina_value < b.stamina.max_value - 2.0, "both paid stamina")
	# The faster of the two (B sprints) is the one that spends more: it hits harder, the shield pays the same here.
	check(tick_of_closest > 20, "(the clash came after the charge started)")
	a.free()
	b.free()
	return true


func test_a_clash_is_not_repeated_within_its_cooldown() -> bool:
	var run := _clash_run(false, false, false)
	var log: Array = run["log"]
	var ticks: Array[int] = []
	for entry: Array in log:
		if entry[1] == "clash" and entry[0] == "A":
			ticks.append(entry[4])
	check(ticks.size() >= 1, "there is a clash (%d)" % ticks.size())
	var spaced := true
	for i: int in range(1, ticks.size()):
		spaced = spaced and ticks[i] - ticks[i - 1] >= UnitContacts.rules.clash_cooldown_ticks
	check(spaced, "two clashes of the same pair are at least %d ticks apart (%s)" % [UnitContacts.rules.clash_cooldown_ticks, ticks])
	(run["a"] as Unit).free()
	(run["b"] as Unit).free()
	return true


func test_guards_that_keep_pushing_into_each_other_clash_once() -> bool:
	# Both walk (one sprints) into the other for five seconds and never stop: the solver and the shove hold them
	# at the contact, they touch at every tick, and the clash is the moment they meet, not a state.
	var script_a := ScriptedController.new().block(0, true).move(20, Vector2(0.0, 1.0)).move(300, Vector2.ZERO).move(400, Vector2(0.0, 1.0))
	var script_b := ScriptedController.new().look(0, PI).block(0, true).move(20, Vector2(0.0, 1.0)).sprint(20, true).move(300, Vector2.ZERO).sprint(300, false)
	var units := _face_off(4.0, script_a, script_b, Vector2i(5450, 5451))
	var clashes: Array[int] = [0, 0]
	units[0].shield_clashed.connect(func(_o: Unit, _p: Vector3, _s: float) -> void: clashes[0] += 1)
	units[1].shield_clashed.connect(func(_o: Unit, _p: Vector3, _s: float) -> void: clashes[1] += 1)
	var stamina_before := units[0].stamina_value
	fx.step(units, 299)
	check_eq(clashes[0], 1, "A: one clash in five seconds of pushing")
	check_eq(clashes[1], 1, "B: one clash in five seconds of pushing")
	check(units[0].stamina_value > stamina_before - 20.0, "the guards are not broken by a push that goes on (stamina %.1f)" % units[0].stamina_value)
	check(units[0].combat_state != Unit.CombatState.STAGGERED and units[1].combat_state != Unit.CombatState.STAGGERED, "and nobody staggers")
	# Apart for longer than the rearm time (A is put back three metres and charges again), the same two clash again.
	fx.step(units, 20)
	units[0].global_position += Vector3(0.0, 0.0, 3.0)
	fx.step(units, 380)
	check_eq(clashes[0], 2, "after a retreat and a new charge there is a second clash")
	_free(units)
	return true


## Positions within 2 mm (each run starts at its own place, a few km from the origin of the world: the float rounding
## of the position differs a little), everything else exactly.
func _same_entry(a: Array, b: Array) -> bool:
	for k: int in a.size():
		if a[k] is Vector3:
			if not (a[k] as Vector3).is_equal_approx(b[k]) and (a[k] as Vector3).distance_to(b[k] as Vector3) > 0.002:
				return false
		elif a[k] != b[k]:
			return false
	return true


func test_a_clash_is_the_same_in_every_order_and_without_a_visual() -> bool:
	var reference := _clash_run(false, false, false)
	var variants: Array = [
		["tick order swapped", _clash_run(true, false, false)],
		["tree order swapped", _clash_run(false, true, false)],
		["both swapped", _clash_run(true, true, false)],
		["without a visual", _clash_run(false, false, true)],
		["without a visual, swapped", _clash_run(true, true, true)],
	]
	for variant: Array in variants:
		var run: Dictionary = variant[1]
		check_eq(run["log"], reference["log"], "%s: same signals" % variant[0])
		var same := true
		var trace: Array = run["trace"]
		var expected: Array = reference["trace"]
		for i: int in expected.size():
			same = same and _same_entry(trace[i], expected[i])
		check(same, "%s: same positions, states and stamina, tick by tick" % variant[0])
	for run: Dictionary in [reference] + variants.map(func(v: Array) -> Dictionary: return v[1]):
		(run["a"] as Unit).free()
		(run["b"] as Unit).free()
	return true


func test_a_slow_approach_is_not_a_clash() -> bool:
	var script_a := ScriptedController.new().block(0, true).move(20, Vector2(0.0, 1.0)).run(20, false)
	var units := _face_off(3.0, script_a, ScriptedController.new().look(0, PI).block(0, true))
	var clashes: Array[int] = [0]
	units[0].shield_clashed.connect(func(_o: Unit, _p: Vector3, _s: float) -> void: clashes[0] += 1)
	fx.step(units, 200)
	# Walking speed is 1.7 m/s: a shield that meets a standing one at that speed is above the threshold, a slow one is not.
	var walk_speed := units[0].stats.walk_speed
	var threshold := UnitContacts.rules.clash_min_speed
	check((walk_speed >= threshold) == (clashes[0] > 0), "a walker (%.1f m/s) clashes with a standing shield only if the speed reaches %.1f m/s (clashes %d)" % [walk_speed, threshold, clashes[0]])
	_free(units)
	return true


# --- Shove ---------------------------------------------------------------------------------------------

func test_a_shove_is_bounded_decays_and_stops_at_death() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 5500, null, 0, _stats())
	var list: Array[Unit] = [unit]
	for i: int in 50:
		unit.locomotion.add_shove(Vector2(100.0, 0.0))
	check(unit.locomotion.shove.length() <= UnitContacts.rules.shove_max_speed + EPS, "a pile of shoves never exceeds the cap (%.2f m/s)" % unit.locomotion.shove.length())
	var start := unit.global_position
	fx.step(list, 120)
	var travelled := unit.global_position.distance_to(start)
	var cap := UnitContacts.rules.shove_max_speed * Unit.TICK_DELTA / (1.0 - UnitContacts.rules.shove_decay)
	check(travelled > 0.2 and travelled <= cap + 0.01, "it moves the unit by a bounded distance (%.2f m, at most %.2f)" % [travelled, cap])
	check_eq(unit.locomotion.shove, Vector2.ZERO, "and it has died out")
	unit.locomotion.add_shove(Vector2(2.0, 0.0))
	unit.combat.kill()
	fx.step(list, 3)
	check_eq(unit.locomotion.shove, Vector2.ZERO, "a unit that dies is not shoved any more")
	unit.locomotion.add_shove(Vector2(2.0, 0.0))
	check_eq(unit.locomotion.shove, Vector2.ZERO, "and a corpse takes no shove")
	unit.free()
	return true


func test_a_shove_does_not_push_a_unit_through_a_wall() -> bool:
	var origin := _origin()
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 3.0, 6.0)
	shape.shape = box
	wall.add_child(shape)
	wall.position = origin + Vector3(1.0, 1.5, 0.0)
	fx.root.add_child(wall)
	await tree.physics_frame
	var unit := fx.spawn(origin, 0.0, 5600, null, 0, _stats())
	var list: Array[Unit] = [unit]
	unit.locomotion.add_shove(Vector2(4.0, 0.0))
	fx.step(list, 120)
	check(unit.global_position.x < origin.x + 0.75 - unit.stats.radius + 0.02, "the wall stops the shove (x %.3f)" % (unit.global_position.x - origin.x))
	unit.free()
	wall.free()
	return true


## A slab tilted by `degrees` about the X axis (its +Z side goes up when positive), its top face through `origin`.
func _slope(origin: Vector3, degrees: float) -> StaticBody3D:
	var slab := StaticBody3D.new()
	slab.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40.0, 2.0, 40.0)
	shape.shape = box
	slab.add_child(shape)
	slab.position = origin + Vector3(0.0, -1.0, 0.0)
	slab.rotation_degrees.x = degrees
	fx.root.add_child(slab)
	return slab


func test_a_shove_covers_the_same_ground_uphill_and_downhill_as_on_the_flat() -> bool:
	# A shove of 1.2 m/s is worth 16 cm on the flat; on a slope the engine used to swallow it (3.5 cm at 20 degrees
	# uphill), and the same blow pushed a fighter on the flat further than one standing on a hill.
	var flat := 0.0
	for slope: float in [0.0, 10.0, 20.0, -20.0]:
		var origin := _origin()
		var slab := _slope(origin, slope)
		await tree.physics_frame
		await tree.physics_frame
		var unit := fx.spawn(origin + Vector3(0.0, 0.05, 0.0), 0.0, 5650, null, 0, _stats())
		var list: Array[Unit] = [unit]
		fx.step(list, 30)
		check(unit.is_on_floor(), "slope %.0f: the unit stands on the slab" % slope)
		var before := unit.global_position
		unit.locomotion.add_shove(Vector2(0.0, -1.2)) # towards -Z: uphill when the slab rises towards -Z
		fx.step(list, 90)
		var moved := Vector2(unit.global_position.x - before.x, unit.global_position.z - before.z).length()
		if slope == 0.0:
			flat = moved
			check(flat > 0.13, "on the flat a 1.2 m/s shove covers %.3f m" % flat)
		else:
			check(absf(moved - flat) < 0.02, "slope %.0f: the same horizontal ground as on the flat (%.3f against %.3f m)" % [slope, moved, flat])
		unit.free()
		slab.free()
	return true


func test_a_unit_that_stands_still_and_was_moved_by_the_solver_is_grounded_at_its_next_tick() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 5660, null, 0, _stats())
	var list: Array[Unit] = [unit]
	fx.step(list, 40)
	check_eq(unit.locomotion.displaced, false, "not displaced at rest")
	unit.locomotion.displaced = true
	var interval := maxi(1, unit.stats.idle_ground_check_interval)
	var checked_at := -1
	for i: int in interval:
		fx.step(list)
		if not unit.locomotion.displaced:
			checked_at = i
			break
	check_eq(checked_at, 0, "the ground is checked at the very next tick, not within %d ticks" % interval)
	unit.free()
	return true


# --- The solid shield follows the simulation, not the pose ---------------------------------------------

func test_the_solid_shield_goes_from_carried_to_raised_and_back() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 5700, ScriptedController.new().block(10, true).block(60, false), 0, _stats())
	var list: Array[Unit] = [unit]
	var stance: ShieldStance = unit.equipment.shield.stance
	fx.step(list, 5)
	check(unit.solid.position.is_equal_approx(stance.carry_position), "carried at first")
	fx.step(list, 25)
	check(unit.combat_state == BLOCKING and unit.solid.position.is_equal_approx(stance.raised_position), "raised once the guard is up")
	check(absf(unit.solid.yaw_degrees - stance.raised_yaw_degrees) < 0.01, "and turned to face ahead")
	fx.step(list, 60)
	check(unit.solid.position.is_equal_approx(stance.carry_position), "carried again after the guard is lowered")
	unit.free()
	return true


func test_the_solid_shield_never_jumps_further_than_its_step() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 5800, ScriptedController.new().block(10, true).attack(40).block(80, true).block(120, false), 0, _stats())
	var list: Array[Unit] = [unit]
	var stance: ShieldStance = unit.equipment.shield.stance
	var worst := 0.0
	for i: int in 200:
		var before := unit.solid.position
		fx.step(list)
		worst = maxf(worst, before.distance_to(unit.solid.position))
	check(worst <= stance.move_per_tick + EPS, "the shield moves by at most %.2f m per tick (%.3f)" % [stance.move_per_tick, worst])
	unit.free()
	return true


func test_the_solid_shield_does_not_read_the_visual() -> bool:
	# Same script on a mannequin at animation level of detail 0 and at level 2 (pose frozen), and on a unit with no visual:
	# the solid shield is in the same place at every tick.
	var traces: Array = []
	for variant: int in 3:
		var unit := _spawn(_origin(), 0.0, 5900, ScriptedController.new().block(10, true).attack(50).block(90, true).block(130, false), 0, variant == 2)
		if variant == 1:
			(unit.visual as UnitVisual).set_animation_lod(2)
		var list: Array[Unit] = [unit]
		var trace: Array = []
		for i: int in 160:
			fx.step(list)
			trace.append([unit.solid.position, unit.solid.yaw_degrees, unit.solid.pitch_degrees])
		traces.append(trace)
		unit.free()
	check_eq(traces[1], traces[0], "animation level of detail 2: the same solid shield at every tick")
	check_eq(traces[2], traces[0], "no visual at all: the same")
	return true
