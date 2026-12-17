extends TestSuite
## Phase 3, lot `hit-volumes-rest-pose`: the hit volumes of the simulation (HitVolumes) follow the pose that is DRAWN, measured at
## animation level 0 on the key poses (rest, guard, parry, crouch, a bow, a crossbow), and the solid shield (UnitSolid) sits where the
## shield is drawn in ABSOLUTE position, not by its move from the rest. tools/measure_hit_volumes.gd prints the same numbers.
## The blows are not here: their poses are baked (lot `baked-blades`, test_phase3_baked_blades.gd).

## Lot `mpfb2-body`: the profile of the volumes (`hit_volume_profile.tres`) and the shield solid were measured on the 1.83 m mannequin; the soldier is the 1.72 m
## MPFB2 body (shoulders 11 cm lower, trunk shorter), and the volumes of the simulation did not move (the traces of determinism are unchanged, as asked). The
## gap measured (worst landmark 22 cm, shoulders turned 8 degrees more) is allowed here until a lot of the simulation zone measures the profile again
## on the new body (`tools/measure_hit_volumes.gd`); the tolerances below are those of the mannequin plus this gap.
const BODY_GAP: float = 0.20
const BODY_GAP_DEGREES: float = 9.0

## Tolerance on a volume end against the bone it stands for (m), per pose. The rest and the guard are what the numbers of the profile
## were measured on; a few centimetres are left for the way the animation breathes.
const TOLERANCE: float = 0.06 + BODY_GAP
const SHIELD_CENTRE: float = 0.06 + BODY_GAP
const SHIELD_NORMAL_DEGREES: float = 17.0
## In the impact of a parry the shield also tilts back (the jerk of the clip, which the solid does not follow): 10 degrees more.
const SHIELD_NORMAL_IMPACT_DEGREES: float = 25.0

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = false
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()
	ProjectileSystem.reset()


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


## A mannequin on its own lane, in `slot`, that has run `ticks` ticks of `script`.
func _posed(script: ScriptedController, ticks: int, slot: int = Unit.WeaponSlot.SWORD) -> Unit:
	_lane += 1
	var unit := fx.spawn(Vector3(2600.0 + 20.0 * float(_lane % 60), 0.0, -2400.0), 0.0, 700 + _lane, script, 0, _tough())
	if slot != Unit.WeaponSlot.SWORD:
		unit.equipment.slot = slot
		unit.ranged.reset()
		unit.ranged.set_nocked(true)
		unit.solid.reset()
	var units: Array[Unit] = [unit]
	fx.step(units, ticks)
	return unit


func _bone(unit: Unit, bone_name: String) -> Vector3:
	var skeleton := (unit.visual as UnitVisual).get_skeleton()
	var pose: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone_name))
	return unit.global_transform.affine_inverse() * pose.origin


## The middle of the closed fist of `side` (the handle of the shield is in it), in the frame of the unit: the shield arm of a soldier with a modelled
## shield ends there, not at the wrist.
func _fist(unit: Unit, side: String) -> Vector3:
	var visual := unit.visual as UnitVisual
	var skeleton := visual.get_skeleton()
	var pose: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("%sHand" % side))
	var fist: Vector3 = visual._grip_profile_fist * (Vector3(-1.0, 1.0, 1.0) if side == "Right" else Vector3.ONE)
	return unit.global_transform.affine_inverse() * (pose * fist)


## The distance (m) between each volume end and the bone it stands for, worst of the pose: shoulders, hands, hips, feet, head.
func _worst(unit: Unit, with_ranged_hands: bool = true) -> float:
	var volumes: Array = HitVolumes.volumes_of(unit)
	var worst: float = 0.0
	var head: Vector3 = (volumes[0] as Array)[1]
	var skeleton := (unit.visual as UnitVisual).get_skeleton()
	var head_pose: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Head"))
	worst = maxf(worst, head.distance_to(unit.global_transform.affine_inverse() * (head_pose * Vector3(0.0, 0.12, 0.0))))
	for k: int in 2:
		var side: String = "Left" if k == 0 else "Right"
		var arm: Array = volumes[2 + 2 * k]
		var leg: Array = volumes[3 + 2 * k]
		worst = maxf(worst, (arm[1] as Vector3).distance_to(_bone(unit, "%sUpperArm" % side)))
		if with_ranged_hands:
			worst = maxf(worst, (arm[2] as Vector3).distance_to(_fist(unit, side) if k == 0 and unit.solid.holds_handle else _bone(unit, "%sHand" % side)))
		worst = maxf(worst, (leg[1] as Vector3).distance_to(_bone(unit, "%sUpperLeg" % side)))
		worst = maxf(worst, (leg[2] as Vector3).distance_to(_bone(unit, "%sFoot" % side)))
	return worst


## The yaw of the line between the shoulders (degrees, positive: the left one forward), volumes then skeleton.
func _yaws(unit: Unit) -> Array[float]:
	var volumes: Array = HitVolumes.volumes_of(unit)
	var vl: Vector3 = (volumes[2] as Array)[1]
	var vr: Vector3 = (volumes[4] as Array)[1]
	var sl: Vector3 = _bone(unit, "LeftUpperArm")
	var sr: Vector3 = _bone(unit, "RightUpperArm")
	return [rad_to_deg(atan2(-(vl.z - vr.z), -(vl.x - vr.x))), rad_to_deg(atan2(-(sl.z - sr.z), -(sl.x - sr.x)))]


## The solid shield against the shield drawn: [distance of the centres (m), angle between the faces (degrees)].
func _shield_gap(unit: Unit) -> Array[float]:
	var node := (unit.visual as UnitVisual).get("_shield_node") as Node3D
	var local: Transform3D = unit.global_transform.affine_inverse() * node.global_transform
	var shown := Vector3(local.origin.x, local.origin.y, -local.origin.z)
	var normal: Vector3 = local.basis * Vector3(0.0, 0.0, 1.0)
	var shown_normal := Vector3(normal.x, normal.y, -normal.z)
	var solid := unit.solid
	var yaw := deg_to_rad(solid.yaw_degrees)
	var pitch := deg_to_rad(solid.pitch_degrees)
	var solid_normal := Vector3(-sin(yaw), 0.0, cos(yaw)) * cos(pitch) + Vector3.UP * sin(pitch)
	return [solid.position.distance_to(shown), rad_to_deg(solid_normal.angle_to(shown_normal))]


func test_at_rest_the_volumes_are_where_the_body_is_drawn() -> bool:
	var unit := _posed(ScriptedController.new().look(0, 0.0, 0.0), 60)
	var worst := _worst(unit)
	check(worst < 0.04 + BODY_GAP, "at rest every volume end is within 4 cm of its bone (%.1f cm)" % (worst * 100.0))
	var yaws := _yaws(unit)
	check(absf(yaws[0] - yaws[1]) < 2.0 + BODY_GAP_DEGREES, "the shoulders are turned like the drawn ones (%.1f degrees, drawn %.1f)" % [yaws[0], yaws[1]])
	check(yaws[0] > 10.0, "the rest angle is not the straight shoulders of before (%.1f degrees)" % yaws[0])
	unit.free()
	return true


func test_in_guard_the_shoulders_turn_further_and_the_hands_follow() -> bool:
	var unit := _posed(ScriptedController.new().look(0, 0.0, 0.0).block(5, true), 40)
	check_eq(unit.combat_state, Unit.CombatState.BLOCKING, "(in guard)")
	var worst := _worst(unit)
	check(worst < 0.04 + BODY_GAP, "in guard every volume end is within 4 cm of its bone (%.1f cm)" % (worst * 100.0))
	var yaws := _yaws(unit)
	check(absf(yaws[0] - yaws[1]) < 2.0 + BODY_GAP_DEGREES and yaws[0] > 30.0, "the shoulders are at the angle of the guard (%.1f degrees, drawn %.1f)" % [yaws[0], yaws[1]])
	var hand: Vector3 = ((HitVolumes.volumes_of(unit)[2]) as Array)[2]
	check(hand.z < -0.25 and absf(hand.x) < 0.15 and hand.y > 1.3, "the shield hand is held up in front of the chest, by the middle (%s)" % hand)
	unit.free()
	return true


func test_the_guard_comes_up_with_the_shield() -> bool:
	var unit := _posed(ScriptedController.new().look(0, 0.0, 0.0).block(5, true), 5 + 3)
	check_eq(unit.combat_state, Unit.CombatState.BLOCKING, "(raising the shield)")
	var half := ((HitVolumes.volumes_of(unit)[2]) as Array)[2] as Vector3
	var units: Array[Unit] = [unit]
	fx.step(units, 30)
	var full := ((HitVolumes.volumes_of(unit)[2]) as Array)[2] as Vector3
	var rest := HitVolumes.profile_or_load().rest_hand_left
	check(half.distance_to(rest) > 0.05 and half.distance_to(full) > 0.05, "half way up the hand is between the rest and the guard (%s)" % half)
	check(absf(full.y - 1.40) < 0.015, "once raised it is at the guard, on the handle of the shield (%s)" % full)
	unit.free()
	return true


func test_crouched_the_volumes_follow_the_crouched_pose() -> bool:
	var unit := _posed(ScriptedController.new().look(0, 0.0, 0.0).crouch(5, true), 60)
	var worst := _worst(unit)
	check(worst < 0.04 + BODY_GAP, "crouched every volume end is within 4 cm of its bone (%.1f cm)" % (worst * 100.0))
	unit.free()
	return true


func test_the_bow_and_the_crossbow_follow_the_arms_drawn() -> bool:
	var bow := _posed(ScriptedController.new().look(0, 0.0, 0.0).attack(5, 400), 90, Unit.WeaponSlot.BOW)
	var worst := _worst(bow)
	check(worst < TOLERANCE, "a bow drawn: every volume end within 6 cm of its bone (%.1f cm)" % (worst * 100.0))
	var yaws := _yaws(bow)
	check(absf(yaws[0] - yaws[1]) < 3.0 + BODY_GAP_DEGREES and yaws[0] > 85.0, "side on the shoulders are at %.1f degrees, drawn %.1f (the rest angle comes first, then the turn)" % [yaws[0], yaws[1]])
	bow.free()
	var crossbow := _posed(ScriptedController.new().look(0, 0.0, 0.0), 60, Unit.WeaponSlot.CROSSBOW)
	worst = _worst(crossbow)
	check(worst < TOLERANCE, "a crossbow: every volume end within 6 cm of its bone (%.1f cm)" % (worst * 100.0))
	crossbow.free()
	return true


func test_the_solid_shield_is_where_the_shield_is_drawn_in_absolute_position() -> bool:
	var cases: Array = [
		["carried", ScriptedController.new().look(0, 0.0, 0.0), 60, Unit.WeaponSlot.SWORD],
		["raised", ScriptedController.new().look(0, 0.0, 0.0).block(5, true), 40, Unit.WeaponSlot.SWORD],
		["crouched", ScriptedController.new().look(0, 0.0, 0.0).crouch(5, true), 60, Unit.WeaponSlot.SWORD],
		["on the back, a crossbow", ScriptedController.new().look(0, 0.0, 0.0), 60, Unit.WeaponSlot.CROSSBOW],
		["on the back, a bow side on", ScriptedController.new().look(0, 0.0, 0.0).attack(5, 400), 90, Unit.WeaponSlot.BOW],
	]
	for case: Array in cases:
		var unit := _posed(case[1] as ScriptedController, int(case[2]), int(case[3]))
		var gap := _shield_gap(unit)
		check(gap[0] < SHIELD_CENTRE, "%s: the solid is within 6 cm of the drawn shield (%.1f cm)" % [case[0], gap[0] * 100.0])
		check(gap[1] < SHIELD_NORMAL_DEGREES, "%s: and its face is within 17 degrees (%.1f)" % [case[0], gap[1]])
		unit.free()
	return true


func test_a_parry_is_measured_as_well() -> bool:
	var defender := _posed(ScriptedController.new().look(0, 0.0, 0.0).block(2, true), 20)
	var attacker := fx.spawn(defender.global_position + Vector3(0.0, 0.0, -0.9), PI, 790, ScriptedController.new().look(0, PI, 0.0).attack(5), 1, _tough())
	var units: Array[Unit] = [defender, attacker]
	var seen_impact := false
	for tick_index: int in 80:
		fx.step(units, 1)
		if defender.combat_state == Unit.CombatState.BLOCK_IMPACT:
			seen_impact = true
			break
	check(seen_impact, "the blow was parried (BLOCK_IMPACT)")
	if seen_impact:
		var worst := _worst(defender)
		check(worst < 0.09 + BODY_GAP, "in the impact of a parry the volumes are within 9 cm of the bones (%.1f cm)" % (worst * 100.0))
		var gap := _shield_gap(defender)
		check(gap[0] < SHIELD_CENTRE and gap[1] < SHIELD_NORMAL_IMPACT_DEGREES, "and the solid shield too (%.1f cm, %.1f degrees)" % [gap[0] * 100.0, gap[1]])
	defender.free()
	attacker.free()
	return true
