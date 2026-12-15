extends TestSuite
## Phase 2b: the archer stands side on while the bow is up. The angle is the SIMULATION's (UnitRanged, in ticks, from the .tres):
## the slung shield, its solid and the hit volumes follow it, and so does the body on screen (the head keeps looking at the
## target, the legs stay). The draw, the eye and the flight of the arrow do not depend on it.

var fx: Phase2Fixture
var _lane: int = 0
var _hold_was: bool = true


func _hold(value: bool) -> void:
	(load("res://game/data/ranged/longbow.tres") as RangedWeaponData).stance_hold_when_nocked = value


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = false
	await fx.setup(tree)
	# Most of the checks below start from an archer straight at rest (an arrow nocked, nothing drawn): the hold is switched off for
	# them, and on again, in both directions, in the tests of the hold.
	_hold_was = (load("res://game/data/ranged/longbow.tres") as RangedWeaponData).stance_hold_when_nocked
	_hold(false)


func after_all() -> void:
	_hold(_hold_was)
	await fx.teardown()
	ProjectileSystem.reset()


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


## An archer (the bow in the hands, a shield slung on the back when `shield`), drawing from tick 5 to 270, on its own lane.
func _archer(shield: bool = false, script: ScriptedController = null) -> Unit:
	_lane += 1
	ProjectileSystem.reset()
	if script == null:
		script = ScriptedController.new().look(0, 0.0, 0.0).attack(5, 270)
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
	check(data.stance_turn_degrees >= 60.0 and data.stance_turn_degrees <= 120.0, "the angle of the stance is in the .tres, between 60 and 120 degrees (%.0f)" % data.stance_turn_degrees)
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


## The turn does not change the draw, the eye, the aim or the flight of the arrow: it changes what is hit (the shield, the volumes),
## nothing the archer does.
func test_the_turn_does_not_change_the_draw_the_eye_the_aim_or_the_flight_of_the_arrow() -> bool:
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


# --- The turn is the simulation's ---------------------------------------------------------------------------

## The angle is worked out by the simulation, tick by tick, from the state of the bow and the ticks of the .tres: it rises by
## 1/ticks per tick while the bow is up, falls by 1/ticks when it is down, and is the angle of the .tres at the end.
func test_the_simulation_turns_the_trunk_in_the_ticks_of_the_tres() -> bool:
	var data: RangedWeaponData = load("res://game/data/ranged/longbow.tres")
	check(data.stance_turn_ticks > 0 and data.stance_return_ticks > 0, "the ticks of the turn are in the .tres (%d in, %d back)" % [data.stance_turn_ticks, data.stance_return_ticks])
	var ticks_in := data.stance_turn_ticks
	var ticks_back := data.stance_return_ticks
	data.stance_turn_ticks = 10
	data.stance_return_ticks = 25
	var archer := _archer()
	var first_up := -1
	var full_at := -1
	var worst_rise := 0.0
	var back_from := -1
	var back_at := -1
	var previous := 0.0
	var worst_fall := 0.0
	for tick_index: int in 400:
		_step(archer, 1)
		var turn := archer.ranged.stance_turn
		if turn > 0.0 and first_up < 0:
			first_up = tick_index
		if turn >= 1.0 and full_at < 0:
			full_at = tick_index
		if turn > previous:
			worst_rise = maxf(worst_rise, turn - previous)
		if turn < previous:
			worst_fall = maxf(worst_fall, previous - turn)
			if back_from < 0:
				back_from = tick_index
		if turn <= 0.0 and back_from >= 0 and back_at < 0:
			back_at = tick_index
		previous = turn
	check(first_up >= 0 and full_at - first_up == 9, "it rises for the 10 ticks of the .tres (from tick %d to %d)" % [first_up, full_at])
	check(absf(worst_rise - 0.1) < 1.0e-9, "by a tenth a tick (%.4f)" % worst_rise)
	check(back_from >= 0 and back_at - back_from == 24, "and comes back in the 25 ticks of the .tres (%d to %d)" % [back_from, back_at])
	check(absf(worst_fall - 0.04) < 1.0e-9, "by 1/25 a tick (%.4f)" % worst_fall)
	data.stance_turn_ticks = ticks_in
	data.stance_return_ticks = ticks_back
	_free(archer)
	# Full: the angle of the .tres and the shift of the upper body.
	var held := _archer()
	for tick_index: int in 120:
		_step(held, 1)
	check(held.ranged.stance_turn == 1.0, "turned all the way while the string is held")
	check(absf(rad_to_deg(held.ranged.stance_angle()) - data.stance_turn_degrees) < 1.0e-6, "at the angle of the .tres (%.2f degrees)" % rad_to_deg(held.ranged.stance_angle()))
	check(held.ranged.stance_offset().is_equal_approx(data.stance_shift), "with the shift of the upper body of the .tres")
	_free(held)
	return true


## The sword, the crossbow and the bow at rest do not turn: no angle, no shift.
func test_no_angle_without_the_bow_up() -> bool:
	var archer := _archer()
	_step(archer, 3)
	check(archer.ranged.stance_angle() == 0.0 and archer.ranged.stance_offset() == Vector3.ZERO, "a bow carried at rest: no angle")
	_free(archer)
	_lane += 1
	ProjectileSystem.reset()
	var script := ScriptedController.new().look(0, 0.0, 0.0).block(5, true).attack(10, 120)
	var crossbow := fx.spawn(Vector3(1800.0 + 20.0 * float(_lane % 60), 0.0, 2700.0), 0.0, 120 + _lane, script, 0, _tough())
	crossbow.equipment.slot = Unit.WeaponSlot.CROSSBOW
	crossbow.ranged.reset()
	crossbow.ranged.set_nocked(true)
	var worst := 0.0
	for tick_index: int in 150:
		_step(crossbow, 1)
		worst = maxf(worst, absf(crossbow.ranged.stance_angle()))
	check(worst == 0.0, "the crossbow never turns (%.3f)" % worst)
	_free(crossbow)
	var swordsman := fx.spawn(Vector3(1800.0 + 20.0 * float(_lane % 60), 0.0, 2700.0), 0.0, 220 + _lane, ScriptedController.new().look(0, 0.0, 0.0).block(5, true), 0, _tough())
	_step(swordsman, 30)
	check(swordsman.ranged.stance_angle() == 0.0, "a swordsman never turns")
	_free(swordsman)
	return true


## The slung shield turns with the trunk: the solid of the simulation, and the one on screen, which follows it.
func test_the_slung_shield_turns_with_the_trunk_and_so_does_its_solid() -> bool:
	var archer := _archer(true)
	var visual := archer.visual as UnitVisual
	_step(archer, 3)
	check(visual.get("_shield_slung") as bool, "the shield is slung")
	var stance: ShieldStance = archer.solid.stance
	var home_position := archer.solid.position
	var home_yaw := archer.solid.yaw_degrees
	check(home_position.is_equal_approx(stance.back_position) and is_equal_approx(home_yaw, stance.back_yaw_degrees), "at rest it is on the back, where it is drawn (ShieldStance.back_*)")
	var socket := visual.get("_sockets")[&"shield_l"] as Node3D
	var home: Transform3D = archer.global_transform.affine_inverse() * socket.global_transform
	for tick_index: int in 120:
		_step(archer, 1)
	check(archer.ranged.state == UnitRanged.State.HELD, "the string is held (the trunk is turned)")
	var data: RangedWeaponData = archer.equipment.active_ranged()
	# The pose of the archer side on is the one measured in absolute position, not the pose of the back turned by the angle.
	check(archer.solid.position.distance_to(stance.back_turned_position) < 0.01, "the solid went to the pose of the archer side on (%s, expected %s)" % [archer.solid.position, stance.back_turned_position])
	check(absf(archer.solid.yaw_degrees - stance.back_turned_yaw_degrees) < 0.5, "and faces the way the back faces now (%.1f degrees)" % archer.solid.yaw_degrees)
	check(archer.solid.position.distance_to(home_position) > 0.15, "far from where it hung (%.2f m)" % archer.solid.position.distance_to(home_position))
	# The shield on screen goes where the solid goes (the frame of the scene: x right, z back, the solid's z is forward).
	var now: Transform3D = archer.global_transform.affine_inverse() * socket.global_transform
	var moved_on_screen := Vector3(now.origin.x - home.origin.x, now.origin.y - home.origin.y, -(now.origin.z - home.origin.z))
	var moved_solid: Vector3 = archer.solid.position - home_position
	check(moved_on_screen.distance_to(moved_solid) < 0.10, "the shield on screen moved like the solid (%s, solid %s)" % [moved_on_screen, moved_solid])
	var yaw_on_screen := rad_to_deg((home.basis.inverse() * now.basis).get_euler().y)
	check(absf(yaw_on_screen + data.stance_turn_degrees) < 25.0, "and turned with the trunk (%.1f degrees on screen, %.1f in the simulation)" % [yaw_on_screen, archer.solid.yaw_degrees - home_yaw])
	_free(archer)
	return true


## An archer drawing his bow on his own lane, a shooter `distance` metres from him towards `side` (0 = behind, -1 = on the left of the
## drawing archer, who looks at -z): the number of arrows that were blocked, wounded him and stuck in what.
func _shot_at_the_archer(side: float, turned: bool) -> Dictionary:
	var data: RangedWeaponData = load("res://game/data/ranged/longbow.tres")
	var angle := data.stance_turn_degrees
	data.stance_turn_degrees = angle if turned else 0.0
	_lane += 1
	ProjectileSystem.reset()
	var origin := Vector3(-1000.0 + 50.0 * float(_lane % 60), 0.0, 0.0)
	var bearer := fx.spawn(origin, 0.0, 300 + _lane, ScriptedController.new().look(0, 0.0, 0.0).attack(5, 400), 0, _tough())
	bearer.equipment.slot = Unit.WeaponSlot.BOW
	bearer.ranged.reset()
	bearer.ranged.set_nocked(true)
	bearer.solid.reset()
	var from_where := Vector3(side * 14.0, 0.0, 14.0 if side == 0.0 else 0.0)
	var yaw := atan2(from_where.x, from_where.z) # looks at the bearer (forward is -z rotated by the yaw)
	var shooter := fx.spawn(origin + from_where, 0.0, 400 + _lane, ScriptedController.new().look(0, yaw, -0.07).attack(2, 112), 1, _tough())
	shooter.equipment.slot = Unit.WeaponSlot.BOW
	shooter.ranged.reset()
	shooter.ranged.set_nocked(true)
	var blocked: Array = [0]
	bearer.blocked.connect(func(_info: HitInfo) -> void: blocked[0] += 1)
	var wounded: Array = [0]
	bearer.hit_received.connect(func(info: HitInfo) -> void: wounded[0] += 0 if info.blocked else 1)
	var units: Array[Unit] = [bearer, shooter]
	fx.step(units, 250)
	var host := -1
	if not ProjectileSystem.stuck.is_empty():
		host = (ProjectileSystem.stuck[0] as ProjectileSystem.Stuck).host_kind
	var result := {"blocked": blocked[0], "wounded": wounded[0], "stuck": ProjectileSystem.stuck.size(), "host": host, "state": bearer.ranged.state}
	data.stance_turn_degrees = angle
	bearer.free()
	shooter.free()
	ProjectileSystem.reset()
	return result


## An arrow that arrives on the side of the archer where the shield now hangs (he stands side on, the back to his left) is stopped by
## the shield; with the trunk straight that side is a bare arm and body.
func test_an_arrow_in_the_back_of_the_profile_archer_on_the_shield_side_is_stopped_by_the_turned_shield() -> bool:
	var turned := _shot_at_the_archer(-1.0, true)
	check(turned["state"] == UnitRanged.State.HELD or turned["state"] == UnitRanged.State.DRAWING, "the archer still draws when the arrow arrives (%s)" % turned)
	check_eq(turned["blocked"], 1, "the turned shield stopped the arrow")
	check_eq(turned["wounded"], 0, "and nobody was wounded")
	check_eq(turned["host"], ProjectileSystem.HostKind.SHIELD, "it is stuck in the shield")
	var straight := _shot_at_the_archer(-1.0, false)
	check_eq(straight["blocked"], 0, "with the trunk straight, the shield is on the back, edge on: it stops nothing from that side")
	check_eq(straight["wounded"], 1, "the arrow hits the body")
	return true


## An arrow that used to find the shield on the back finds the body now: the shield has left that place.
func test_an_arrow_through_the_old_place_of_the_shield_hits_the_body_of_the_profile_archer() -> bool:
	var straight := _shot_at_the_archer(0.0, false)
	check_eq(straight["blocked"], 1, "from behind, the shield on the back of the archer who faces the target stops the arrow")
	var turned := _shot_at_the_archer(0.0, true)
	check_eq(turned["blocked"], 0, "from behind, the profile archer has no shield on his back any more")
	check_eq(turned["wounded"], 1, "the arrow hits the body")
	check_eq(turned["host"], ProjectileSystem.HostKind.BODY, "and stays in it")
	return true


## Seen from the front the archer standing side on is a narrower target at the shoulders: the volumes follow the turn of the trunk.
func test_the_profile_archer_is_a_narrower_target_from_the_front_at_the_shoulders() -> bool:
	var archer := _archer()
	var data: RangedWeaponData = archer.equipment.active_ranged()
	var widths: Array[float] = []
	for pass_index: int in 2:
		if pass_index == 1:
			for tick_index: int in 120:
				_step(archer, 1)
			check(archer.ranged.stance_turn == 1.0, "the trunk is turned")
		else:
			_step(archer, 3)
			check(archer.ranged.stance_turn == 0.0, "the trunk is straight")
		var width := 0.0
		var home: Transform3D = archer.global_transform
		for step_index: int in 241:
			var x := -0.6 + 0.005 * float(step_index)
			var from: Vector3 = home * Vector3(x, 1.4, -3.0)
			var to: Vector3 = home * Vector3(x, 1.4, 3.0)
			if not HitVolumes.first_hit(archer, from, to).is_empty():
				width += 0.005
		widths.append(width)
	check(widths[1] < widths[0] - 0.15, "from the front, at the height of the shoulders, the target is narrower side on (%.2f m, %.2f m straight)" % [widths[1], widths[0]])
	var head: Array = HitVolumes.volumes_of(archer)[0]
	var profile := HitVolumes.profile_or_load()
	check(absf((head[1] as Vector3).x - (data.stance_shift.x + profile.head_offset.x)) < 1.0e-6, "the head volume sits back with the upper body (x %.3f, shift %.3f)" % [(head[1] as Vector3).x, data.stance_shift.x])
	print("  WIDTH at the shoulders from the front: %.3f m straight, %.3f m side on" % [widths[0], widths[1]])
	check(data.stance_turn_degrees > 0.0, "(longbow stance)")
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


## The turned archer, the trunk at the full angle (120 ticks of draw).
func _turned_archer() -> Unit:
	var archer := _archer()
	for tick_index: int in 120:
		_step(archer, 1)
	check(archer.ranged.stance_turn == 1.0, "(the trunk is turned)")
	return archer


## In the frame of the unit (x right, y up, z back; the archer looks at -z): the left shoulder goes FORWARD (z smaller) and the right one
## BACK (z larger) when the trunk turns, and the top of the trunk moves with the upper body. Volume order: head, trunk, left arm, left leg,
## right arm, right leg.
func test_the_shoulders_of_the_volumes_turn_the_right_way_and_the_trunk_follows_the_upper_body() -> bool:
	var archer := _archer()
	_step(archer, 3)
	var straight: Array = HitVolumes.volumes_of(archer).duplicate(true)
	var rest_line: float = 2.0 * HitVolumes.profile_or_load().rest_shoulder_half_width * sin(deg_to_rad(HitVolumes.profile_or_load().rest_shoulder_turn_degrees))
	check(absf((straight[4][1] as Vector3).z - (straight[2][1] as Vector3).z - rest_line) < 1.0e-5, "straight, the shoulders are as turned as the rest pose has them (the left one forward by %.3f m)" % rest_line)
	_free(archer)
	archer = _turned_archer()
	var data: RangedWeaponData = archer.equipment.active_ranged()
	var turned: Array = HitVolumes.volumes_of(archer)
	var left: Vector3 = turned[2][1]
	var right: Vector3 = turned[4][1]
	check(left.z < -0.1, "the left shoulder went forward (z %.3f)" % left.z)
	check(right.z > 0.1, "the right shoulder went back (z %.3f)" % right.z)
	var profile_now := HitVolumes.profile_or_load()
	var total_turn := deg_to_rad(profile_now.rest_shoulder_turn_degrees + data.stance_turn_degrees + profile_now.stance_shoulder_extra_degrees)
	check(absf((right.z - left.z) - 2.0 * profile_now.stance_shoulder_half_width * sin(total_turn)) < 1.0e-4, "by the width of the shoulders times sin(rest angle + the weapon's turn + the extra of the collar bones) (%.3f m)" % (right.z - left.z))
	# The top of the trunk sits back with the head; the bottom stays on the hips.
	var top: Vector3 = turned[1][2]
	var bottom: Vector3 = turned[1][1]
	check(top.distance_to(Vector3(0.0, 1.3, profile_now.torso_top_back) + data.stance_shift) < 1.0e-5, "the top of the trunk follows the upper body (%s)" % top)
	check(bottom.distance_to(Vector3(0.0, 0.95, profile_now.torso_bottom_back)) < 1.0e-5, "the bottom of the trunk stays on the hips (%s)" % bottom)
	# Side on, the line of the shoulders runs along the line of the arrow: seen from the front at the height of the shoulders, along the
	# line between them, the first thing met is the left arm (forward) and it is hit on its front half; seen from behind it is the right arm
	# (at the back), hit on its back half.
	var home: Transform3D = archer.global_transform
	var line_x: float = (left.x + right.x) * 0.5
	var from_front := HitVolumes.first_hit(archer, home * Vector3(line_x, 1.41, -3.0), home * Vector3(line_x, 1.41, 3.0))
	var from_behind := HitVolumes.first_hit(archer, home * Vector3(line_x, 1.41, 3.0), home * Vector3(line_x, 1.41, -3.0))
	check(not from_front.is_empty() and from_front[1] == Unit.Zone.ARMS and (home.affine_inverse() * (from_front[2] as Vector3)).z < left.z + 0.01, "from the front along the shoulders the arrow hits the left arm, which went forward (%s)" % [from_front])
	check(not from_behind.is_empty() and from_behind[1] == Unit.Zone.ARMS and (home.affine_inverse() * (from_behind[2] as Vector3)).z > right.z - 0.01, "from behind it hits the right arm, which went back (%s)" % [from_behind])
	# The top of the trunk is where the shift puts it: a front shot at its side meets the trunk only because of the shift.
	var front := HitVolumes.first_hit(archer, home * Vector3(-0.27, 1.28, -3.0), home * Vector3(-0.27, 1.28, 3.0))
	check(not front.is_empty() and front[1] == Unit.Zone.TORSO, "a front shot on the shifted side of the trunk hits it (%s)" % [front])
	_free(archer)
	return true


## The state of the stance of the archer, tick by tick, for `count` ticks: [stance_turn, state] pairs.
func _run(unit: Unit, count: int) -> Array:
	var trace: Array = []
	for tick_index: int in count:
		_step(unit, 1)
		trace.append([unit.ranged.stance_turn, unit.ranged.state])
	return trace


## Stunned half way through the draw: the string is let down, no arrow leaves, the arrow stays nocked and nothing is left half turned.
func test_a_stagger_at_half_draw_lets_the_string_down_without_a_shot() -> bool:
	var archer := _archer()
	var shots := archer.ranged.shot_count
	var cancelled: Array = [0]
	archer.draw_cancelled.connect(func() -> void: cancelled[0] += 1)
	while archer.ranged.tension < 0.5 and archer.sim_tick < 200:
		_step(archer, 1)
	check(archer.ranged.state == UnitRanged.State.DRAWING and archer.ranged.tension >= 0.5, "half way through the draw")
	archer.combat.call("_stagger", 30)
	_step(archer, 5)
	check(archer.ranged.tension == 0.0 and archer.ranged.state == UnitRanged.State.READY, "the string is let down (%s, %.2f)" % [archer.ranged.state, archer.ranged.tension])
	check_eq(archer.ranged.shot_count, shots, "no arrow left")
	check_eq(cancelled[0], 1, "the draw was cancelled once")
	check(ProjectileSystem.stuck.is_empty(), "nothing is stuck anywhere")
	# Nothing jumps: the angle only moves by a step of the .tres per tick, whatever the stagger does.
	var data: RangedWeaponData = archer.equipment.active_ranged()
	var worst := 0.0
	var last := archer.ranged.stance_turn
	for tick_index: int in 90:
		_step(archer, 1)
		worst = maxf(worst, absf(archer.ranged.stance_turn - last))
		last = archer.ranged.stance_turn
	check(worst <= 1.0 / float(minf(data.stance_turn_ticks, data.stance_return_ticks)) + 1.0e-6, "the trunk moves by steps (%.3f per tick at most)" % worst)
	_free(archer)
	return true


## The sword taken out at full turn: the bow goes back to the bag, the trunk comes back in the ticks of the .tres (never in a jump),
## and the shield goes back on the back.
func test_a_weapon_change_at_full_turn_brings_the_trunk_back_in_the_ticks_of_the_tres() -> bool:
	var script := ScriptedController.new().look(0, 0.0, 0.0).attack(5, 400)
	script.at(150, {"select_weapon": Unit.WeaponSlot.SWORD})
	var archer := _archer(true, script)
	var data: RangedWeaponData = archer.equipment.active_ranged()
	_step(archer, 148)
	check(archer.ranged.stance_turn == 1.0, "turned to the full angle")
	var trace := _run(archer, 120)
	var worst := 0.0
	var last := 1.0
	var back_at := -1
	for index: int in trace.size():
		var turn: float = trace[index][0]
		worst = maxf(worst, last - turn)
		last = turn
		if turn == 0.0 and back_at < 0:
			back_at = index
	check(archer.equipment.slot == Unit.WeaponSlot.SWORD, "the sword is in the hand")
	check(back_at >= 0, "the trunk came back")
	check(worst <= 1.0 / float(data.stance_return_ticks) + 1.0e-6, "in steps of the .tres (%.3f per tick at most)" % worst)
	check(absf(archer.ranged.stance_angle()) < 1.0e-9, "the angle of the simulation is 0")
	_free(archer)
	return true


## A unit that dies turned: its trunk is let back along the death clip (`death_return_seconds`), not in one tick, and nothing is
## left drawn.
func test_a_death_at_full_turn_lets_the_trunk_back_along_the_clip_not_in_one_tick() -> bool:
	var archer := _turned_archer()
	var tuning: UnitVisualTuning = (archer.visual as UnitVisual).tuning
	var ragdoll_was := tuning.death_ragdoll_enabled
	tuning.death_ragdoll_enabled = false # a ragdoll takes the body from the pose: here the clip plays
	var view: RangedView = (archer.visual as UnitVisual)._ranged_view
	var profile: BodyTurnProfile = view._turn_profile
	check(absf(view._turn_angle - deg_to_rad(profile_degrees(archer))) < 0.02, "on screen the trunk is at the full angle (%.3f)" % view._turn_angle)
	var full := view._turn_angle
	archer.combat.kill()
	_step(archer, 1)
	check(archer.is_dead, "dead")
	check(archer.ranged.tension == 0.0 and not archer.ranged.is_aiming, "nothing is drawn any more")
	check(view._turn_angle > full * 0.9, "one tick after the death the trunk is still turned (%.3f of %.3f)" % [view._turn_angle, full])
	var half_ticks := int(profile.death_return_seconds * 30.0)
	_step(archer, half_ticks)
	check(view._turn_angle > full * 0.2 and view._turn_angle < full * 0.8, "half way along the clip it is half back (%.3f of %.3f)" % [view._turn_angle, full])
	_step(archer, half_ticks + 20)
	check(view._turn_angle < 0.001, "and straight at the end (%.4f)" % view._turn_angle)
	tuning.death_ragdoll_enabled = ragdoll_was
	_free(archer)
	return true


func profile_degrees(archer: Unit) -> float:
	return (archer.equipment.active_ranged() as RangedWeaponData).stance_turn_degrees


## A shot, then the next arrow: the archer does not come down between the two (the state of the draw goes LOOSING, READY, NOCKING).
func test_after_the_loose_the_next_arrow_is_nocked_without_the_trunk_coming_down() -> bool:
	var script := ScriptedController.new().look(0, 0.0, 0.0).attack(5, 95)
	script.attack(125, 400) # pressed again while the string is still recovering: nocks as soon as the recovery ends
	var archer := _archer(false, script)
	var turned_at := -1
	var worst_after := 1.0
	var shots_seen := 0
	var states: Dictionary = {}
	for tick_index: int in 300:
		_step(archer, 1)
		if archer.ranged.stance_turn == 1.0 and turned_at < 0:
			turned_at = tick_index
		if turned_at >= 0:
			worst_after = minf(worst_after, archer.ranged.stance_turn)
		states[archer.ranged.state] = true
	check(archer.ranged.shot_count >= 1, "an arrow was loosed (%d)" % archer.ranged.shot_count)
	check(states.has(UnitRanged.State.LOOSING) and states.has(UnitRanged.State.NOCKING), "the loose and the nocking were both played")
	check(worst_after == 1.0, "the trunk stayed at the full angle from the first draw to the next one (%.3f)" % worst_after)
	_free(archer)
	return true


## The decision of the developer (15/12/2026): a war archer does not turn to face the enemy between two shots. An arrow nocked, the string
## at rest: the trunk stays side on. Let down with nothing on the string, it comes back.
func test_with_an_arrow_nocked_the_archer_stays_side_on_between_two_shots() -> bool:
	_hold(true)
	var script := ScriptedController.new().look(0, 0.0, 0.0).attack(60, 5)
	var archer := _archer(false, script)
	var data: RangedWeaponData = archer.equipment.active_ranged()
	check(data.stance_hold_when_nocked, "the hold is on in the .tres of the bow")
	_step(archer, 40)
	check(archer.ranged.state == UnitRanged.State.READY and archer.ranged.nocked, "the arrow is nocked, nothing is drawn")
	check(archer.ranged.stance_turn == 1.0, "and the archer stands side on (%.2f)" % archer.ranged.stance_turn)
	# A draw short of the minimum is let down with the arrow still on the string: the trunk stays.
	_step(archer, 40)
	check(archer.ranged.state == UnitRanged.State.READY and archer.ranged.nocked, "a short draw is let down, the arrow stays nocked")
	_step(archer, 100)
	check(archer.ranged.stance_turn == 1.0, "and he is still side on a long while later (%.2f)" % archer.ranged.stance_turn)
	# The arrow goes with the shot, the string is bare: the trunk comes back.
	archer.ranged.set_nocked(false)
	_step(archer, 60)
	check(archer.ranged.stance_turn == 0.0, "a bare string: he faces the target again (%.2f)" % archer.ranged.stance_turn)
	_free(archer)
	_hold(false)
	return true


func test_without_the_hold_a_nocked_bow_at_rest_is_carried_straight() -> bool:
	_hold(false)
	var archer := _archer(false, ScriptedController.new().look(0, 0.0, 0.0))
	_step(archer, 100)
	check(archer.ranged.state == UnitRanged.State.READY and archer.ranged.nocked, "an arrow is nocked")
	check(archer.ranged.stance_turn == 0.0, "the hold is off: the trunk is straight (%.2f)" % archer.ranged.stance_turn)
	_free(archer)
	return true


## What the others see of the archer carries the stance (a state to replicate): the snapshot of the end of the round.
func test_the_snapshot_of_the_archer_carries_the_stance() -> bool:
	var archer := _turned_archer()
	var seen := archer.seen()
	check(seen.stance_turn == archer.ranged.stance_turn and seen.stance_turn == 1.0, "the snapshot has the stance turn (%.2f)" % seen.stance_turn)
	_free(archer)
	return true


## The string hand of the volumes: out in front of the chest while the string is not drawn, by the face once it is (from the tension of the
## profile on): the arm that was a bar across the trunk is folded behind the arrow.
func test_the_string_hand_of_the_volumes_comes_to_the_face_with_the_draw() -> bool:
	var profile := HitVolumes.profile_or_load()
	var archer := _archer()
	var seen_far := false
	var seen_near := false
	var worst_before := 0.0
	var worst_after := 0.0
	for tick_index: int in 200:
		_step(archer, 1)
		var hand: Vector3 = HitVolumes.volumes_of(archer)[4][2]
		if archer.ranged.state == UnitRanged.State.DRAWING or archer.ranged.state == UnitRanged.State.HELD:
			if archer.ranged.tension < profile.string_hand_from_tension - 0.01:
				seen_far = seen_far or is_equal_approx(hand.z, profile.bow_nock_hand.z)
			elif archer.ranged.tension >= profile.string_hand_from_tension:
				seen_near = true
				worst_after = maxf(worst_after, hand.z)
				check(hand.z > 0.0, "drawn, the hand is behind the middle of the body (z %.3f at %.2f)" % [hand.z, archer.ranged.tension])
	check(seen_far, "before the threshold the hand is in front (z %.2f)" % profile.bow_nock_hand.z)
	check(seen_near, "the draw went past the threshold")
	# Where the hand is, a shot at the old place of the arm (30 cm in front of the chest, at the height of the hand) now passes.
	check(archer.ranged.state == UnitRanged.State.HELD, "(held)")
	var home: Transform3D = archer.global_transform
	var old_place := HitVolumes.first_hit(archer, home * Vector3(3.0, 1.3, -0.35), home * Vector3(0.05, 1.3, -0.35))
	check(old_place.is_empty(), "an arrow 35 cm in front of the chest from the right misses: the arm is not there any more (%s)" % [old_place])
	# The left arm (the bow arm) is still out in front.
	var bow_hand: Vector3 = HitVolumes.volumes_of(archer)[2][2]
	check(is_equal_approx(bow_hand.z, profile.bow_hand.z), "the bow arm is still stretched forward (z %.2f)" % bow_hand.z)
	_free(archer)
	return true
