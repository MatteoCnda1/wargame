extends TestSuite
## Phase 2b: the archer stands side on while the bow is up (the trunk turns, the head keeps looking at the target, the legs
## stay), and the simulation does not see it.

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


## An archer (the bow in the hands, a shield slung on the back when `shield`), drawing from tick 5 to 270, on its own lane.
func _archer(shield: bool = false) -> Unit:
	_lane += 1
	ProjectileSystem.reset()
	var script := ScriptedController.new().look(0, 0.0, 0.0).attack(5, 270)
	var unit := fx.spawn(Vector3(1800.0 + 20.0 * float(_lane % 60), 0.0, 2700.0), 0.0, 120 + _lane, script, 0, _tough())
	unit.equipment.slot = Unit.WeaponSlot.BOW
	unit.ranged.reset()
	unit.ranged.set_nocked(true)
	if shield:
		unit.solid.reset()
	return unit


func _bone(unit: Unit, bone_name: String) -> Vector3:
	var skeleton := (unit.visual as UnitVisual).get_skeleton()
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone_name)).origin


## The yaw (degrees, about the vertical, in the frame of the unit: positive turns the left shoulder forward) of the line
## from the right to the left collar bone.
func _shoulder_yaw(unit: Unit) -> float:
	var line: Vector3 = unit.global_transform.basis.inverse() * (_bone(unit, "LeftShoulder") - _bone(unit, "RightShoulder"))
	# Standing straight the line goes to the unit's left: -x. Turned the left shoulder goes forward: -z.
	return rad_to_deg(atan2(-line.z, -line.x))


## The yaw of the way the head faces, in the frame of the unit.
func _head_yaw(unit: Unit) -> float:
	var skeleton := (unit.visual as UnitVisual).get_skeleton()
	var basis: Basis = skeleton.global_transform.basis * skeleton.get_bone_global_pose(skeleton.find_bone("Head")).basis
	var facing: Vector3 = unit.global_transform.basis.inverse() * (basis * Vector3(0.0, 0.0, 1.0))
	return rad_to_deg(atan2(facing.x, facing.z))


func _step(unit: Unit, count: int) -> void:
	var units: Array[Unit] = [unit]
	fx.step(units, count)


func _free(unit: Unit) -> void:
	unit.free()
	ProjectileSystem.reset()


## Turned by the angle of the weapon while the bow is up, turned back when it is down, in a few ticks, never in a jump.
func test_the_trunk_turns_to_the_angle_of_the_bow_while_it_is_up_and_comes_back_after() -> bool:
	var archer := _archer()
	var data: RangedWeaponData = load("res://game/data/ranged/longbow.tres")
	var profile: BodyTurnProfile = load("res://game/data/visual/body_turn_profile.tres")
	check(data.stance_turn_degrees >= 60.0 and data.stance_turn_degrees <= 90.0, "the angle of the stance is in the .tres, between 60 and 90 degrees (%.0f)" % data.stance_turn_degrees)
	check(absf(profile.pelvis_share + profile.spine_share + profile.chest_share + profile.upper_chest_share + profile.neck_share - 1.0) < 0.001, "the shares of the turn along the body add up to one in the .tres")
	_step(archer, 3)
	var rest := _shoulder_yaw(archer)
	var rest_head := _head_yaw(archer)
	var worst_step := 0.0
	var previous := rest
	var at_full := 0.0
	var head_at_full := 0.0
	var states_seen: Dictionary = {}
	for tick_index: int in 330:
		_step(archer, 1)
		var yaw := _shoulder_yaw(archer)
		worst_step = maxf(worst_step, absf(yaw - previous))
		previous = yaw
		states_seen[archer.ranged.state] = true
		if archer.ranged.state == UnitRanged.State.HELD and at_full == 0.0 and archer.ranged.tension >= 0.999:
			at_full = yaw - rest
			head_at_full = _head_yaw(archer) - rest_head
	check(states_seen.has(UnitRanged.State.DRAWING) and states_seen.has(UnitRanged.State.LOOSING), "the whole draw and the shot were played")
	check(absf(at_full - data.stance_turn_degrees) <= 8.0, "at full draw the shoulders have turned by the angle of the .tres (%.1f of %.0f degrees)" % [at_full, data.stance_turn_degrees])
	check(absf(head_at_full) <= 12.0, "the head still looks where it looked (%.1f degrees)" % head_at_full)
	check(worst_step <= 8.0, "the turn is smooth: at most 8 degrees in a tick (%.2f)" % worst_step)
	# The bow is down again (shot loosed, nothing nocked, no aim): back to the stance of the animation.
	_step(archer, 120)
	check(archer.ranged.state != UnitRanged.State.DRAWING and archer.ranged.state != UnitRanged.State.HELD, "the bow is down")
	check(absf(_shoulder_yaw(archer) - rest) <= 4.0, "and the trunk is back (%.1f degrees from the rest)" % (_shoulder_yaw(archer) - rest))
	_free(archer)
	return true


## What stands on the ground does not turn: the feet and the hips are where the animation puts them.
func test_the_legs_and_the_body_of_the_simulation_stay_where_they_were() -> bool:
	var archer := _archer()
	_step(archer, 3)
	var feet: Array[Vector3] = [_bone(archer, "LeftFoot"), _bone(archer, "RightFoot")]
	var knees: Array[Vector3] = [_bone(archer, "LeftLowerLeg"), _bone(archer, "RightLowerLeg")]
	var home: Transform3D = archer.global_transform
	var yaw: float = archer.look_yaw
	var turned := false
	for tick_index: int in 150:
		_step(archer, 1)
		if archer.ranged.state == UnitRanged.State.HELD:
			turned = true
			break
	check(turned, "the bow was held")
	var local: Transform3D = home.affine_inverse()
	var worst_foot := 0.0
	var worst_knee := 0.0
	for i: int in 2:
		worst_foot = maxf(worst_foot, (local * _bone(archer, ["LeftFoot", "RightFoot"][i])).distance_to(local * feet[i]))
		worst_knee = maxf(worst_knee, (local * _bone(archer, ["LeftLowerLeg", "RightLowerLeg"][i])).distance_to(local * knees[i]))
	check(worst_foot <= 0.06, "the feet stay (%.3f m)" % worst_foot)
	check(worst_knee <= 0.06, "and the knees (%.3f m)" % worst_knee)
	check(archer.look_yaw == yaw, "the look of the unit is the one of the simulation")
	check(archer.global_transform.is_equal_approx(home), "and so is its place")
	_free(archer)
	return true


## The same archer with the stance turned off (the angle 0 in the .tres) is, in the simulation, the same archer: same draw,
## same arrow, same eye, to the last digit.
func test_the_simulation_does_not_see_the_turn_of_the_body() -> bool:
	var data: RangedWeaponData = load("res://game/data/ranged/longbow.tres")
	var angle := data.stance_turn_degrees
	var runs: Array = []
	for degrees: float in [angle, 0.0]:
		data.stance_turn_degrees = degrees
		var archer := _archer()
		_lane -= 1 # the same lane: the same place, the same floor
		var log: Array = []
		var units: Array[Unit] = [archer]
		for tick_index: int in 400:
			fx.step(units, 1)
			log.append([archer.ranged.state, archer.ranged.tension, archer.ranged.eye_point(), archer.ranged.weapon_pitch(data), archer.look_yaw, archer.global_position, archer.velocity])
		var arrows: Array = []
		for item: ProjectileSystem.Stuck in ProjectileSystem.stuck:
			arrows.append(ProjectileSystem.stuck_pose(item))
		runs.append([log, arrows, ProjectileSystem.stuck.size()])
		_free(archer)
	data.stance_turn_degrees = angle
	check(runs[0][2] >= 1, "an arrow was shot and stuck (%d)" % runs[0][2])
	check(runs[0][0] == runs[1][0], "the states, the eye, the aim and the place are the same with and without the turn")
	check(runs[0][1] == runs[1][1], "and the arrow ends where it ended")
	return true


## The shield slung on the back stays on the back (that is where the solid the arrows meet is), whatever the trunk does.
func test_the_slung_shield_stays_on_the_back_of_the_unit_when_the_trunk_turns() -> bool:
	var archer := _archer(true)
	var visual := archer.visual as UnitVisual
	_step(archer, 3)
	check(visual.get("_shield_slung") as bool, "the shield is slung")
	var socket := visual.get("_sockets")[&"shield_l"] as Node3D
	var home: Transform3D = archer.global_transform.affine_inverse() * socket.global_transform
	var held := false
	for tick_index: int in 150:
		_step(archer, 1)
		held = held or archer.ranged.state == UnitRanged.State.HELD
		if held:
			break
	check(held, "the bow was held (the trunk is turned)")
	var now: Transform3D = archer.global_transform.affine_inverse() * socket.global_transform
	var yaw_difference := rad_to_deg(absf((home.basis.inverse() * now.basis).get_euler().y))
	check(yaw_difference <= 6.0, "the shield faces the way it did (%.1f degrees off)" % yaw_difference)
	check(now.origin.distance_to(home.origin) <= 0.10, "and sits where it did (%.3f m)" % now.origin.distance_to(home.origin))
	_free(archer)
	return true


## The crossbow keeps the stance of the animation (tried at 35 degrees: the arms bunch up round the stock and the picture is no
## better; the shoulder camera is level with the stock): its angle in the .tres is 0 and the trunk does not turn.
func test_the_crossbow_does_not_turn_the_trunk() -> bool:
	var data: RangedWeaponData = load("res://game/data/ranged/crossbow.tres")
	check(data.stance_turn_degrees == 0.0, "the crossbow has no stance angle in the .tres (%.0f)" % data.stance_turn_degrees)
	_lane += 1
	ProjectileSystem.reset()
	var script := ScriptedController.new().look(0, 0.0, 0.0).block(5, true).attack(10, 120)
	var archer := fx.spawn(Vector3(1800.0 + 20.0 * float(_lane % 60), 0.0, 2700.0), 0.0, 120 + _lane, script, 0, _tough())
	archer.equipment.slot = Unit.WeaponSlot.CROSSBOW
	archer.ranged.reset()
	archer.ranged.set_nocked(true)
	_step(archer, 3)
	var rest := _shoulder_yaw(archer)
	var worst := 0.0
	for tick_index: int in 150:
		_step(archer, 1)
		worst = maxf(worst, absf(_shoulder_yaw(archer) - rest))
	check(worst <= 6.0, "the shoulders keep their direction while aiming and shooting (%.1f degrees)" % worst)
	_free(archer)
	return true
