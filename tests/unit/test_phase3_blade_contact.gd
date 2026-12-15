extends TestSuite
## Phase 3, blade against blade (docs/TECH.md 5.11, step 1): the sweep of a blow also tests the blade of the one it strikes (a guard that is
## raised, or a blow that crosses its own) and reports where on each blade the two met, at what angle and how fast. Nothing here changes what
## happens to the fighters: the rules of the parry and of the bind come with the next steps.

const SWORD_PATH := "res://game/data/combat/arming_sword.tres"
const RULES_PATH := "res://game/data/combat/parry_rules.tres"

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	Unit.report_setup_errors = false


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_lane += 1
	return Vector3(-1500.0 + float(_lane) * 20.0, 0.0, 0.0)


func _sword() -> WeaponData:
	return (load(SWORD_PATH) as WeaponData).duplicate() as WeaponData


## A swing at tick 2 (held `hold` ticks: 40 makes it a heavy blow) at a defender `distance` away, who guards (sword alone) or, with
## `defender_attacks`, swings himself at tick 2 as well. `side` and `yaw` put the defender off the line (the blades then cross).
## Returns the contacts seen as [tick, BladeContact] pairs, over `ticks` ticks.
func _clash(distance: float, guard: bool, defender_attacks: bool = false, side: float = 0.0, yaw: float = 0.0, hold: int = 40,
		ticks: int = 70, attacker_weapon: WeaponData = null, defender_weapon: WeaponData = null) -> Array:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 10 + _lane * 2, ScriptedController.new().attack(2, hold), 0)
	var script := ScriptedController.new().block(0, guard)
	if defender_attacks:
		script.attack(2, hold)
	var defender := fx.spawn(origin + Vector3(side, 0.0, -distance), PI + yaw, 11 + _lane * 2, script, 1)
	defender.equipment.shield = null
	if attacker_weapon != null:
		attacker.equipment.weapon = attacker_weapon
	if defender_weapon != null:
		defender.equipment.weapon = defender_weapon
	var units: Array[Unit] = [attacker, defender]
	var seen: Array = []
	for i: int in ticks:
		fx.step(units, 1)
		for contact: BladeContact in MeleeSweep.blade_contacts:
			seen.append([i, contact])
	return seen


func _signature(seen: Array) -> Array:
	var out: Array = []
	for entry: Array in seen:
		var c: BladeContact = entry[1]
		out.append([entry[0], c.sub_step, snappedf(c.u_attacker, 0.0001), snappedf(c.u_target, 0.0001), snappedf(c.sin_angle, 0.0001),
				snappedf(c.relative_speed, 0.001), c.crossing, snapped(c.point - Vector3(c.point.x - c.point.x, 0.0, 0.0), Vector3.ONE * 0.0001).y])
	return out


func test_a_parry_segment_gives_the_lever_of_each_part() -> bool:
	var segment := ParrySegment.new()
	check_eq(segment.lever_at(0.0), 1.0, "the end at the hand is the strong, full lever")
	check_eq(segment.lever_at(0.33), 1.0, "the strong lasts up to strong_until")
	check_eq(segment.lever_at(0.66), 0.35, "the weak starts at weak_from, the weak lever")
	check_eq(segment.lever_at(1.0), 0.35, "the tip is the weak")
	var middle := segment.lever_at(0.5)
	check(middle < 1.0 and middle > 0.35, "the middle is between the two (%.3f)" % middle)
	check(segment.lever_at(0.45) > segment.lever_at(0.55), "the lever falls as the contact goes towards the tip")
	check_eq(segment.part_at(0.2), 0, "strong")
	check_eq(segment.part_at(0.5), 1, "middle")
	check_eq(segment.part_at(0.9), 2, "weak")
	segment.lever_strong = 2.0
	segment.lever_weak = 0.5
	segment.strong_until = 0.2
	segment.weak_from = 0.8
	check_eq(segment.lever_at(0.1), 2.0, "the numbers come from the segment")
	check_eq(segment.lever_at(0.9), 0.5, "the numbers come from the segment (weak)")
	return true


func test_the_sword_parries_with_the_whole_blade_and_the_format_holds_other_weapons() -> bool:
	var sword := _sword()
	check_eq(sword.parry_segments.size(), 1, "the arming sword has one part that stops a blade")
	var segment := sword.parry_segments[0]
	check(absf(segment.from_distance - sword.grip_length) < 0.0001, "the blade starts at the guard (%.3f)" % segment.from_distance)
	check(absf(segment.to_distance - (sword.grip_length + sword.blade_length)) < 0.0001, "and ends at the tip (%.3f)" % segment.to_distance)
	check(segment.edged, "a sword blade cuts")
	# A polearm is a list of segments: a shaft that parries without cutting, an iron that does both.
	var polearm := WeaponData.new()
	var shaft := ParrySegment.new()
	shaft.segment_name = &"shaft"
	shaft.from_distance = 0.3
	shaft.to_distance = 1.6
	shaft.edged = false
	var iron := ParrySegment.new()
	iron.segment_name = &"iron"
	iron.from_distance = 1.6
	iron.to_distance = 2.0
	polearm.parry_segments = [shaft, iron]
	check_eq(polearm.parry_segments.size(), 2, "a weapon can list several parts")
	check(not polearm.parry_segments[0].edged and polearm.parry_segments[1].edged, "a shaft does not cut, the iron does")
	return true


func test_the_guard_bake_is_the_sword_the_animation_draws_in_block() -> bool:
	var sword := _sword()
	var bake := sword.baked_blows
	check(bake.has_guard(), "the bake holds a guard")
	check(bake.guard_grip.size() >= 8, "it goes up to the end of the raise of the guard (%d ticks)" % bake.guard_grip.size())
	for i: int in bake.guard_axis.size():
		check(absf(bake.guard_axis[i].length() - 1.0) < 0.001 and absf(bake.guard_edge[i].length() - 1.0) < 0.001, "unit axis and edge at tick %d" % i)
	check_eq(bake.guard_index(1000), bake.guard_grip.size() - 1, "the last entry is held")
	check_eq(bake.guard_index(-3), 0, "and never before the first")
	# Against the live animation: a mannequin holds the block, and the sword is where the bake says (a centimetre).
	var origin := _origin()
	var unit := fx.spawn(origin, 0.0, 700 + _lane, ScriptedController.new().block(0, true), 0)
	var visual := unit.visual as UnitVisual
	var units: Array[Unit] = [unit]
	var worst := 0.0
	for i: int in 20:
		fx.step(units, 1)
		if unit.combat_state != Unit.CombatState.BLOCKING:
			continue
		var frame := unit.global_transform.affine_inverse() * (visual.get("_sword") as Node3D).global_transform
		var trace: Array[Node3D] = visual.weapon_trace_points()
		var tip := frame * trace[1].position
		var index := bake.guard_index(unit.combat.state_ticks)
		var baked_tip := bake.guard_grip[index] + bake.guard_axis[index] * (sword.grip_length + sword.blade_length)
		worst = maxf(worst, tip.distance_to(baked_tip))
	check(worst < 0.01, "the baked guard follows the animation to %.4f m" % worst)
	return true


func test_a_blow_meets_the_blade_held_in_guard_and_says_where_how_and_how_fast() -> bool:
	var seen := _clash(1.8, true)
	check(not seen.is_empty(), "the heavy blow meets the sword held across the body")
	if seen.is_empty():
		return true
	var c: BladeContact = seen[0][1]
	var rules := load(RULES_PATH) as ParryRules
	var sword := _sword()
	check(c.attacker != null and c.target != null and c.attacker != c.target, "who met whom")
	check(not c.crossing, "a guard is not a blow that crosses")
	check(c.u_attacker >= 0.0 and c.u_attacker <= 1.0 and c.u_target >= 0.0 and c.u_target <= 1.0, "the places are fractions of the blades")
	check_eq(c.lever_attacker, sword.parry_segments[0].lever_at(c.u_attacker), "the lever of the attacker is the one of the place it touches with")
	check_eq(c.lever_target, sword.parry_segments[0].lever_at(c.u_target), "and the one of the defender")
	check_eq(c.part_attacker, sword.parry_segments[0].part_at(c.u_attacker), "the part of the blade of the attacker")
	check_eq(c.part_target, sword.parry_segments[0].part_at(c.u_target), "the part of the blade of the defender")
	check(c.sin_angle >= rules.glance_sin and c.sin_angle <= 1.0, "the blades cross at an angle (%.2f)" % c.sin_angle)
	check(c.relative_speed >= rules.min_relative_speed, "a blow, not a brush (%.1f m/s)" % c.relative_speed)
	check(c.relative_speed > 5.0 and c.relative_speed < 60.0, "of the order of a blade swung by an arm (%.1f m/s)" % c.relative_speed)
	check(c.sub_step >= 0 and c.sub_step <= 6, "a sub-step of the tick")
	return true


func test_a_unit_that_does_not_guard_has_no_blade_to_meet() -> bool:
	var seen := _clash(1.8, false)
	check_eq(seen.size(), 0, "a defender who is not in guard and not striking is open: the blade finds nothing to meet")
	return true


func test_a_guard_only_covers_once_it_is_raised() -> bool:
	var slow := _sword()
	slow.parry_raise_ticks = 999
	check_eq(_clash(1.8, true, false, 0.0, 0.0, 40, 70, null, slow).size(), 0, "a guard that never gets up meets no blade")
	var quick := _sword()
	quick.parry_raise_ticks = 2
	check(_clash(1.8, true, false, 0.0, 0.0, 40, 70, null, quick).size() > 0, "a guard that is up meets it")
	return true


func test_a_weapon_with_no_part_that_stops_a_blade_meets_none() -> bool:
	var bare := _sword()
	bare.parry_segments = []
	check_eq(_clash(1.8, true, false, 0.0, 0.0, 40, 70, null, bare).size(), 0, "a defender whose weapon parries nothing")
	check_eq(_clash(1.8, true, false, 0.0, 0.0, 40, 70, bare, null).size(), 0, "an attacker whose weapon has no part that strikes")
	return true


func test_two_blows_that_cross_meet_once_per_tick_and_the_contact_says_so() -> bool:
	var seen := _clash(1.4, false, true, -0.3, 0.6)
	check(not seen.is_empty(), "two blows that cross meet")
	var ticks: Dictionary = {}
	for entry: Array in seen:
		var c: BladeContact = entry[1]
		check(c.crossing, "it is two blows")
		check(not ticks.has(entry[0]), "the pair is found once in tick %d, not by both sweeps" % entry[0])
		ticks[entry[0]] = true
		check(c.attacker.unit_id < c.target.unit_id, "by the sweep of the unit with the smaller id")
	return true


func test_the_contact_gives_the_part_of_each_blade() -> bool:
	var seen := _clash(1.8, false, true, -0.6, 0.6)
	check(not seen.is_empty(), "the blows cross")
	if seen.is_empty():
		return true
	var c: BladeContact = seen[0][1]
	# The attacker meets with its own strong (near the guard), the defender is touched on its weak (towards the tip).
	check_eq(c.part_attacker, 0, "the strong of the one who strikes (u %.2f)" % c.u_attacker)
	check_eq(c.part_target, 2, "on the weak of the other (u %.2f)" % c.u_target)
	check(c.lever_attacker > c.lever_target, "the lever is on the side of the strong (%.2f against %.2f)" % [c.lever_attacker, c.lever_target])
	return true


func test_blades_that_slide_along_each_other_and_brushes_are_not_contacts() -> bool:
	var rules := load(RULES_PATH) as ParryRules
	var glance := rules.glance_sin
	var speed := rules.min_relative_speed
	check(_clash(1.8, true).size() > 0, "to start with, they meet")
	rules.glance_sin = 1.01
	check_eq(_clash(1.8, true).size(), 0, "blades that all slide along each other never meet")
	rules.glance_sin = glance
	rules.min_relative_speed = 1000.0
	check_eq(_clash(1.8, true).size(), 0, "a contact slower than the limit is a brush")
	rules.min_relative_speed = speed
	check(_clash(1.8, true).size() > 0, "and they meet again once the rules are back")
	return true


func test_the_contacts_do_not_change_from_one_run_to_the_next() -> bool:
	var first := _signature(_clash(1.8, true))
	var second := _signature(_clash(1.8, true))
	check(not first.is_empty() and first == second, "the same contacts, to the sub-step and the millimetre")
	var crossing_first := _signature(_clash(1.4, false, true, -0.3, 0.6))
	var crossing_second := _signature(_clash(1.4, false, true, -0.3, 0.6))
	check(not crossing_first.is_empty() and crossing_first == crossing_second, "also for two blows that cross")
	return true

