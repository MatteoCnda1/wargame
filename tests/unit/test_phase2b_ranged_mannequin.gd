extends TestSuite
## Phase 2b: arrows against the real mannequin (hit zones that sleep until a threat is near), at every animation level
## of detail, and what an arrow does to it: a reaction, or a death by the death profile.

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = false
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()
	ProjectileSystem.reset()


func _stats(health: float) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


## One archer and one mannequin 28 m away, at the given animation level for the target. `aim_pitch` picks the zone.
func _shoot(lod: int, health: float, aim_pitch: float) -> Dictionary:
	_lane += 1
	ProjectileSystem.reset()
	var origin := Vector3(1800.0, 0.0, 1500.0) # one fixed place: positions this far from 0 round differently from one lane to another
	var script := ScriptedController.new().look(0, 0.0, aim_pitch).attack(2, 110)
	var archer := fx.spawn(origin, 0.0, 10, script, 0, _stats(1.0e9))
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	archer.ranged.set_nocked(true)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -28.0), PI, 900, DummyController.new(), 1, _stats(health))
	var visual := target.visual as UnitVisual
	visual.set_animation_lod(lod)
	var units: Array[Unit] = [archer, target]
	var log: Array = []
	var started := CombatResolver.tick
	target.hit_received.connect(func(info: HitInfo) -> void: log.append(["hit", info.tick - started, snappedf(info.damage, 0.0001), info.zone, snappedf(info.impact_speed, 0.001)]))
	target.died.connect(func(info: HitInfo) -> void: log.append(["died", info.tick - started]))
	var flinches: Array[int] = [0]
	visual.flinched.connect(func(_reaction: HitReaction, _push: Vector3, _scale: float) -> void: flinches[0] += 1)
	fx.step(units, 200)
	var result := {"log": log, "flinches": flinches[0], "dead": visual.is_dead(), "stuck": ProjectileSystem.stuck.size(),
			"health": target.health_value, "ragdoll": false}
	# A corpse falls over a while after its death.
	for i: int in 160:
		await tree.physics_frame
		fx.step(units, 1)
	result["ragdoll"] = visual.is_ragdoll_active() or visual.is_dead()
	for unit: Unit in units:
		unit.free()
	return result


## The hit volumes come from the simulation: the logs of the three animation levels are the same to the last digit.
func _same_log(a: Array, b: Array) -> bool:
	return a == b


func test_arrows_hit_the_same_at_every_animation_level() -> bool:
	var reference := {}
	for lod: int in [0, 1, 2]:
		var result := await _shoot(lod, 1.0e9, -0.0136)
		var log: Array = result["log"]
		var hits := log.filter(func(entry: Array) -> bool: return entry[0] == "hit")
		check_eq(hits.size(), 1, "animation level %d: the arrow hits the mannequin" % lod)
		check_eq(result["stuck"], 1, "animation level %d: and sticks in it" % lod)
		if lod == 0:
			reference = result
			check(not hits.is_empty() and hits[0][2] > 0.0, "it hurts (%s)" % [hits])
		else:
			check(_same_log(result["log"], reference["log"]), "animation level %d: the same wound at the same tick, zone and speed as at level 0 (%s against %s)" % [lod, result["log"], reference["log"]])
	return true


func test_the_zone_hit_follows_the_aim_on_the_mannequin() -> bool:
	var zones: Dictionary = {}
	for pitch: float in [0.0, -0.0136, -0.04]:
		var result := await _shoot(0, 1.0e9, pitch)
		var hits: Array = (result["log"] as Array).filter(func(entry: Array) -> bool: return entry[0] == "hit")
		if hits.is_empty():
			check(false, "an arrow aimed at pitch %.3f hits" % pitch)
		else:
			zones[pitch] = hits[0][3]
	check_eq(zones.get(0.0, -1), Unit.Zone.HEAD, "aimed at the head: the head")
	check_eq(zones.get(-0.0136, -1), Unit.Zone.TORSO, "aimed at the chest: the torso")
	check_eq(zones.get(-0.04, -1), Unit.Zone.LEGS, "aimed at the knees: the legs")
	return true


func test_a_wound_reacts_and_a_lethal_arrow_kills_by_the_death_profile() -> bool:
	var wounded := await _shoot(0, 1.0e9, -0.0136)
	check(wounded["flinches"] >= 1, "a wounded mannequin reacts to the arrow (%d reactions)" % wounded["flinches"])
	check(not wounded["dead"], "and lives")
	var lethal := await _shoot(0, 5.0, -0.0136)
	var log: Array = lethal["log"]
	check(log.any(func(entry: Array) -> bool: return entry[0] == "died"), "a lethal arrow kills (%s)" % [log])
	check(lethal["dead"], "the mannequin is dead and plays its death")
	check(lethal["ragdoll"], "and falls")
	for lod: int in [1, 2]:
		var other := await _shoot(lod, 5.0, -0.0136)
		check(_same_log(other["log"], log), "animation level %d: dies at the same tick" % lod)
		check(other["dead"], "animation level %d: and plays its death" % lod)
	return true


# --- The hit volumes do not read the pose on screen ------------------------------------------------------------

func _bare_unit(position: Vector3, yaw: float, unit_id: int, controller: UnitController) -> Unit:
	var unit := UnitSpawner.UNIT_SCENE.instantiate() as Unit
	var visual := unit.get_node("Visual")
	unit.remove_child(visual)
	visual.free()
	unit.stats = _stats(1.0e9)
	unit.unit_id = unit_id
	unit.army_id = 1
	unit.auto_tick = false
	unit.position = position
	unit.rotation.y = yaw
	fx.root.add_child(unit)
	unit.set_controller(controller)
	return unit


## What a grid of segments (a spread of aims at the unit from 20 m) meets on a unit doing something: the zone and
## the fraction of every one, after the unit has been ticked for a while.
func _probe(variant: String, behaviour: String) -> Array:
	var origin := Vector3(1800.0, 0.0, 1700.0)
	var script := ScriptedController.new()
	match behaviour:
		"walk":
			script.move(0, Vector2(0.0, 1.0)).run(0, false)
		"run":
			script.move(0, Vector2(0.3, 1.0)).run(0, true)
		"attack":
			script.attack(5).attack(70)
		"guard":
			script.block(3, true)
		"crouch":
			script.crouch(3, true)
	var unit: Unit
	if variant == "bare":
		unit = _bare_unit(origin, PI, 901, script)
	else:
		unit = fx.spawn(origin, PI, 901, script, 1, _stats(1.0e9))
		(unit.visual as UnitVisual).set_animation_lod(int(variant))
	var units: Array[Unit] = [unit]
	var result: Array = []
	for round_index: int in 4:
		fx.step(units, 17)
		for yaw_step: int in range(-5, 6):
			for pitch_step: int in range(-3, 4):
				var from := unit.global_position + Vector3(0.0, 1.6, 20.0)
				var aim := unit.global_position + Vector3(0.12 * float(yaw_step), 1.1 + 0.18 * float(pitch_step), 0.0)
				var found := HitVolumes.first_hit(unit, from, from + (aim - from).normalized() * 30.0)
				result.append([] if found.is_empty() else [snappedf(found[0], 0.000001), found[1]])
	unit.free()
	return result


func test_the_hit_volumes_are_the_same_at_every_animation_level_and_without_a_visual() -> bool:
	for behaviour: String in ["still", "walk", "run", "attack", "guard", "crouch"]:
		var reference := await _probe("0", behaviour)
		var hits := reference.filter(func(entry: Array) -> bool: return not entry.is_empty())
		check(hits.size() >= 15, "%s: the grid of aims meets the unit (%d of %d)" % [behaviour, hits.size(), reference.size()])
		for variant: String in ["1", "2", "bare"]:
			var other := await _probe(variant, behaviour)
			check_eq(other, reference, "%s: %s gives the same volumes as animation level 0" % [behaviour, "level " + variant if variant != "bare" else "a unit with no visual"])
	return true


func test_a_point_blank_shot_hits_even_a_unit_that_is_swinging() -> bool:
	for distance: float in [0.5, 0.8, 1.0, 1.2, 1.5, 2.0]:
		for target_swings: bool in [false, true]:
			ProjectileSystem.reset()
			var origin := Vector3(1800.0, 0.0, 1900.0)
			var script := ScriptedController.new().look(0, 0.0, -0.06).attack(2, 110)
			var archer := fx.spawn(origin, 0.0, 10, script, 0, _stats(1.0e9))
			archer.equipment.slot = Unit.WeaponSlot.BOW
			archer.ranged.reset()
			archer.ranged.set_nocked(true)
			var target_script := ScriptedController.new()
			if target_swings:
				target_script.attack(100).attack(170)
			var target := fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 900, target_script, 1, _stats(1.0e9))
			var wounds: Array[int] = [0]
			target.hit_received.connect(func(_info: HitInfo) -> void: wounds[0] += 1)
			var units: Array[Unit] = [archer, target]
			fx.step(units, 200)
			check_eq(wounds[0], 1, "at %.1f m%s the arrow wounds" % [distance, " (the target swings)" if target_swings else ""])
			for unit: Unit in units:
				unit.free()
	return true


# --- An arrow stuck in a shield follows the shield on screen ------------------------------------------------

func test_an_arrow_stuck_in_a_shield_follows_the_shield_when_it_moves_turns_or_the_guard_changes() -> bool:
	ProjectileSystem.reset()
	var view := ProjectileView.of(tree)
	var origin := Vector3(1800.0, 0.0, 2100.0)
	var script := ScriptedController.new().look(0, 0.0, -0.03).attack(2, 110)
	var archer := fx.spawn(origin, 0.0, 10, script, 0, _stats(1.0e9))
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	archer.ranged.set_nocked(true)
	var guard := ScriptedController.new().look(0, PI).block(0, true).block(300, false)
	var bearer := fx.spawn(origin + Vector3(0.0, 0.0, -16.0), PI, 900, guard, 1, _stats(1.0e9))
	var units: Array[Unit] = [archer, bearer]
	fx.step(units, 200)
	var shield_hits := ProjectileSystem.stuck.filter(func(item: ProjectileSystem.Stuck) -> bool: return item.host_kind == ProjectileSystem.HostKind.SHIELD)
	check_eq(shield_hits.size(), 1, "the arrow is stuck in the raised shield")
	if shield_hits.is_empty():
		for unit: Unit in units:
			unit.free()
		return true
	var item: ProjectileSystem.Stuck = shield_hits[0]
	var socket := bearer.get_socket(&"shield_l")
	var relative := socket.global_transform.affine_inverse() * view.pose_of(item)[0]
	# The shield goes down (the guard drops), the unit walks and turns: the shaft stays where it was on the shield.
	fx.step(units, 150)
	var local_again := socket.global_transform.affine_inverse() * view.pose_of(item)[0]
	check(local_again.distance_to(relative) < 0.001, "after the guard dropped, the shaft is at the same place on the shield (%.4f m)" % local_again.distance_to(relative))
	bearer.global_position += Vector3(0.7, 0.0, 0.3)
	bearer.rotation.y += 0.9
	await tree.physics_frame
	var local_moved := socket.global_transform.affine_inverse() * view.pose_of(item)[0]
	check(local_moved.distance_to(relative) < 0.001, "after a walk and a turn too (%.4f m)" % local_moved.distance_to(relative))
	var before := view.pose_of(item)[0]
	socket.global_position += Vector3(0.0, 0.5, 0.0)
	check(absf((view.pose_of(item)[0] - before).y - 0.5) < 0.001, "and when the shield itself is pushed up by half a metre, the arrow goes up with it")
	var direction := view.pose_of(item)[1]
	check(direction.length() > 0.5, "it keeps a direction")
	# Where the simulation puts it follows its own solid shield (pick up range, hits).
	check(ProjectileSystem.stuck_pose(item)[0].is_finite(), "the simulation pose stays defined")
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()
	return true


func test_an_arrow_in_the_shield_goes_with_it_to_the_back_when_the_bearer_takes_the_bow() -> bool:
	ProjectileSystem.reset()
	var view := ProjectileView.of(tree)
	var origin := Vector3(1800.0, 0.0, 2200.0)
	var script := ScriptedController.new().look(0, 0.0, -0.03).attack(2, 110)
	var archer := fx.spawn(origin, 0.0, 10, script, 0, _stats(1.0e9))
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	archer.ranged.set_nocked(true)
	var guard := ScriptedController.new().look(0, PI).block(0, true).block(230, false).at(240, {"select_weapon": Unit.WeaponSlot.BOW})
	var bearer := fx.spawn(origin + Vector3(0.0, 0.0, -16.0), PI, 900, guard, 1, _stats(1.0e9))
	var units: Array[Unit] = [archer, bearer]
	fx.step(units, 200)
	var shield_hits := ProjectileSystem.stuck.filter(func(item: ProjectileSystem.Stuck) -> bool: return item.host_kind == ProjectileSystem.HostKind.SHIELD)
	check_eq(shield_hits.size(), 1, "the arrow is stuck in the raised shield")
	if shield_hits.is_empty():
		for unit: Unit in units:
			unit.free()
		return true
	var item: ProjectileSystem.Stuck = shield_hits[0]
	var socket := bearer.get_socket(&"shield_l")
	var relative := socket.global_transform.affine_inverse() * view.pose_of(item)[0]
	var before := bearer.to_local(socket.global_position)
	fx.step(units, 120)
	check_eq(bearer.equipment.slot, Unit.WeaponSlot.BOW, "the bearer holds the bow")
	var after := bearer.to_local(socket.global_position)
	check(after.z > 0.1 and before.z < 0.0, "the shield went from the arm (in front, z %.2f) to the back (behind, z %.2f)" % [before.z, after.z])
	var local_again := socket.global_transform.affine_inverse() * view.pose_of(item)[0]
	check(local_again.distance_to(relative) < 0.001, "and the arrow is at the same place on it (%.4f m)" % local_again.distance_to(relative))
	check(ProjectileSystem.stuck_pose(item)[0].distance_to(view.pose_of(item)[0]) < 0.45, "the simulation's slung shield and the one drawn agree on where the arrow is, within the width of the shield (%.2f m)" % ProjectileSystem.stuck_pose(item)[0].distance_to(view.pose_of(item)[0]))
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()
	return true


# --- No hand goes through the bow or the arrow -------------------------------------------------------------------

const HAND_RADIUS := 0.05

func _hand_centre(skeleton: Skeleton3D, side: String) -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(side + "Hand")).origin


func _distance_to_segment(point: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((point - a).dot(ab) / maxf(ab.length_squared(), 0.000001), 0.0, 1.0)
	return point.distance_to(a + ab * t)


## The smallest distance from `point` to the bow limbs and the string, leaving out the part of the limbs within `spare`
## of `origin` (the handle: where the bow hand is meant to be).
func _distance_to_bow(point: Vector3, shapes: Dictionary, origin: Vector3, spare: float) -> float:
	var best := INF
	for segment: Array in shapes["limbs"]:
		for k: int in 21:
			var sample: Vector3 = (segment[0] as Vector3).lerp(segment[1], float(k) / 20.0)
			if sample.distance_to(origin) > spare:
				best = minf(best, point.distance_to(sample))
	return best


func test_the_hands_hold_the_bow_and_the_string_and_go_through_neither_the_bow_nor_the_arrow() -> bool:
	ProjectileSystem.reset()
	var origin := Vector3(1800.0, 0.0, 2300.0)
	var script := ScriptedController.new().look(0, 0.0, 0.0).attack(5, 300)
	var archer := fx.spawn(origin, 0.0, 10, script, 0, _stats(1.0e9))
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	var visual := archer.visual as UnitVisual
	var view: RangedView = visual._ranged_view
	var skeleton := visual.get_skeleton()
	var units: Array[Unit] = [archer]
	var samples: int = 0
	var worst: Dictionary = {"left_limb": INF, "right_bow": INF, "left_arrow": INF, "right_arrow": INF, "right_off_nock": 0.0, "arrow_side": -INF}
	var always_clear: Array[String] = []
	for tick_index: int in 330:
		fx.step(units, 1)
		if view.shapes.is_empty() or (view.shapes["arrow"] as Array).is_empty():
			continue
		var shapes := view.shapes
		var bow_origin: Vector3 = (shapes["limbs"][0] as Array)[0]
		var arrow: Array = shapes["arrow"]
		var tail: Vector3 = arrow[0]
		var head: Vector3 = arrow[1]
		var left := _hand_centre(skeleton, "Left")
		var right := _hand_centre(skeleton, "Right")
		samples += 1
		worst["left_limb"] = minf(worst["left_limb"], _distance_to_bow(left, shapes, bow_origin, 0.14))
		worst["right_bow"] = minf(worst["right_bow"], _distance_to_bow(right, shapes, bow_origin, 0.0))
		worst["left_arrow"] = minf(worst["left_arrow"], _distance_to_segment(left, tail, head))
		# The right hand may hold the tail of the arrow: only the rest of the shaft counts.
		var shaft_start := tail + (head - tail).normalized() * 0.12
		worst["right_arrow"] = minf(worst["right_arrow"], _distance_to_segment(right, shaft_start, head))
		var nocked := archer.ranged.nocked
		if nocked:
			var string_point: Vector3 = (shapes["string"][0] as Array)[1]
			# The string hand holds the string by the point of its hook, not by the wrist.
			var hook: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightHand"))) * view._grip_local
			worst["right_off_nock"] = maxf(worst["right_off_nock"], hook.distance_to(string_point))
			# In the frame of the bow (x right, as the archer sees it) the arrow lies on its left.
			worst["arrow_side"] = maxf(worst["arrow_side"], (view._bow.global_transform.affine_inverse() * tail).x)
	check(samples > 150, "the pose was sampled all along the nocking, the draw and the hold (%d ticks)" % samples)
	check(worst["left_limb"] >= HAND_RADIUS, "the bow hand stays clear of the limbs beyond the handle (%.3f m)" % worst["left_limb"])
	check(worst["right_bow"] >= HAND_RADIUS, "the string hand never touches the bow (%.3f m)" % worst["right_bow"])
	check(worst["left_arrow"] >= 0.035, "the arrow does not go through the middle of the bow hand (%.3f m)" % worst["left_arrow"])
	check(worst["right_arrow"] >= HAND_RADIUS, "nor through the string hand, which only holds its tail (%.3f m)" % worst["right_arrow"])
	check(worst["right_off_nock"] <= 0.03 + BodyGaps.NOCK_HOOK, "and the string hand holds the string at the nock by its hook, whatever the tension (%.3f m)" % worst["right_off_nock"])
	check(worst["arrow_side"] < 0.0, "the arrow lies on the left of the bow for a right handed archer (x %.3f)" % worst["arrow_side"])
	units[0].free()
	return true


## The hollow of the closed fist: the wrist and the three bones of the middle finger (knuckle, middle, tip) enclose it.
## It is the point that must be on the handle (the bone of the hand is the wrist, some 9 cm behind).
func _fist_centre(skeleton: Skeleton3D, side: String) -> Vector3:
	var sum := Vector3.ZERO
	for bone_name: String in [side + "Hand", side + "MiddleProximal", side + "MiddleIntermediate", side + "MiddleDistal"]:
		sum += skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone_name)).origin
	return sum / 4.0


const FIST_TOLERANCE := 0.03 + BodyGaps.FIST_ON_HANDLE # about the radius of the fist


## The distance between the middle of the fist and the grip of the handle, the worst over a whole nocking, draw, hold and
## loose, per state. `pitch` is the look pitch, `first_person` the view of the unit.
func _fist_to_handle(pitch: float, first_person: bool, lane: int) -> Dictionary:
	ProjectileSystem.reset()
	var script := ScriptedController.new().look(0, 0.0, pitch).attack(5, 270)
	var archer := fx.spawn(Vector3(1800.0 + 20.0 * lane, 0.0, 2700.0), 0.0, 60 + lane, script, 0, _stats(1.0e9))
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	var visual := archer.visual as UnitVisual
	visual.set_first_person(first_person)
	var view: RangedView = visual._ranged_view
	var skeleton := visual.get_skeleton()
	var units: Array[Unit] = [archer]
	var worst: Dictionary = {} # state name -> worst distance
	var tension_seen: Array[float] = []
	for tick_index: int in 330:
		fx.step(units, 1)
		if view.shapes.is_empty() or (view.shapes["limbs"] as Array).is_empty() or view._weight < 0.999:
			continue # the bow is not fully in the hands yet (the arms are still blending from the animation)
		var bow_basis := view._bow.global_transform.basis
		var grip: Vector3 = (view.shapes["limbs"][0] as Array)[0] + bow_basis * Vector3(0.0, -RangedView.GRIP_BELOW_REST, 0.0)
		var distance := _fist_centre(skeleton, "Left").distance_to(grip)
		var state_name: String = UnitRanged.State.keys()[archer.ranged.state]
		worst[state_name] = maxf(float(worst.get(state_name, 0.0)), distance)
		if archer.ranged.state == UnitRanged.State.DRAWING:
			tension_seen.append(archer.ranged.tension)
	units[0].free()
	worst["_tension_seen"] = tension_seen
	return worst


func test_the_fist_closes_on_the_handle_in_every_state_at_every_elevation_in_both_views() -> bool:
	var lane: int = 0
	var worst_all: float = 0.0
	var worst_where: String = ""
	var states_seen: Dictionary = {}
	var elevations: Array[float] = [-1.0, -0.5, 0.0, 0.5, 1.0, 1.3] # up to the limits of the longbow (-60 to +75 degrees)
	for first_person: bool in [false, true]:
		for pitch: float in elevations:
			lane += 1
			var result := _fist_to_handle(pitch, first_person, lane)
			var tensions: Array = result["_tension_seen"]
			check(tensions.size() > 40 and (tensions.min() as float) < 0.5 and (tensions.max() as float) > 0.95, "the draw was sampled from the beginning to full tension (pitch %.1f)" % pitch)
			for key: String in result:
				if key.begins_with("_"):
					continue
				states_seen[key] = true
				if float(result[key]) > worst_all:
					worst_all = float(result[key])
					worst_where = "%s, %s, pitch %.1f" % [key, "first person" if first_person else "third person", pitch]
	for needed: String in ["READY", "NOCKING", "DRAWING", "HELD", "LOOSING"]:
		check(states_seen.has(needed), "the state %s was sampled" % needed)
	check(worst_all <= FIST_TOLERANCE, "the middle of the fist is never more than %.0f cm from the grip of the handle: worst %.3f m (%s)" % [FIST_TOLERANCE * 100.0, worst_all, worst_where])
	print("  worst fist to handle distance: %.4f m (%s)" % [worst_all, worst_where])
	return true


## The head of a mannequin holding the bow ready at `pitch`, and its bow hand, in the frame of the unit (x right, y up, -z forward).
func _pose_at_pitch(pitch: float, first_person: bool, lane: int) -> Array[Vector3]:
	ProjectileSystem.reset()
	var script := ScriptedController.new().look(0, 0.0, pitch)
	var archer := fx.spawn(Vector3(1800.0 + 20.0 * lane, 0.0, 2500.0), 0.0, 30 + lane, script, 0, _stats(1.0e9))
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	archer.ranged.set_nocked(true)
	var visual := archer.visual as UnitVisual
	visual.set_first_person(first_person)
	fx.step([archer] as Array[Unit], 40)
	var skeleton := visual.get_skeleton()
	var head := archer.to_local(skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Head")).origin)
	var hand := archer.to_local(skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("LeftHand")).origin)
	archer.free()
	return [head, hand]


func test_an_archer_aiming_up_leans_back_and_aiming_down_leans_forward_and_the_arm_follows() -> bool:
	var level := _pose_at_pitch(0.0, false, 1)
	var up := _pose_at_pitch(1.0, false, 2)
	var down := _pose_at_pitch(-0.8, false, 3)
	check(up[0].z > level[0].z + 0.05, "aiming up the head goes back (%.3f m against %.3f m)" % [up[0].z, level[0].z])
	check(down[0].z < level[0].z - 0.03, "aiming down it goes forward (%.3f m against %.3f m)" % [down[0].z, level[0].z])
	check(up[1].y > level[1].y + 0.3, "the bow arm goes up with the aim (%.2f m against %.2f m)" % [up[1].y, level[1].y])
	check(down[1].y < level[1].y - 0.2, "and down with it (%.2f m against %.2f m)" % [down[1].y, level[1].y])
	var first_up := _pose_at_pitch(1.0, true, 4)
	var first_level := _pose_at_pitch(0.0, true, 5)
	check(absf(first_up[0].z - first_level[0].z) < 0.01, "in first person the body does not lean (the camera is at the head)")
	return true


# --- The string arm: elbow behind the nock, level with the arrow ---------------------------------------------

## The right elbow in the frame of the bow, from the nock: x to the right, y up, z BEHIND (so `back` is z), at each tension
## sampled while the string is drawn, then held. `first_person` and `pitch` as for the fist.
func _string_elbow(pitch: float, first_person: bool, lane: int) -> Array:
	ProjectileSystem.reset()
	var script := ScriptedController.new().look(0, 0.0, pitch).attack(5, 270)
	var archer := fx.spawn(Vector3(1800.0 + 20.0 * lane, 0.0, 2900.0), 0.0, 90 + lane, script, 0, _stats(1.0e9))
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	archer.ranged.set_nocked(true)
	var visual := archer.visual as UnitVisual
	visual.set_first_person(first_person)
	var view: RangedView = visual._ranged_view
	var skeleton := visual.get_skeleton()
	var units: Array[Unit] = [archer]
	var samples: Array = [] # [tension, Vector3 elbow from the nock in the frame of the bow, height of the elbow above the shoulder (m)]
	for tick_index: int in 330:
		fx.step(units, 1)
		var state := archer.ranged.state
		if view._weight < 0.999 or view._bow == null or (state != UnitRanged.State.DRAWING and state != UnitRanged.State.HELD):
			continue
		var bow := view._bow.global_transform
		var nock: Vector3 = bow * Vector3(-RangedView.ARROW_SIDE, 0.0, RangedView.BRACE + view.draw_length * archer.ranged.tension)
		var elbow: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightLowerArm")).origin
		var shoulder: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightUpperArm")).origin
		samples.append([archer.ranged.tension, bow.basis.inverse() * (elbow - nock), elbow.y - shoulder.y])
	units[0].free()
	return samples


## At full draw an archer has the elbow of the string arm level with the arrow (0 to 10 cm above its line when aiming level) and
## behind the nock, near the line of the arrow seen from above: not above the shoulder with the forearm falling back to the
## face. Aiming up or down the arm (27 cm + 27 cm) and the shoulder (below the arrow) only let the elbow be somewhat below the
## arrow and a hand beside its line: wider limits there (the best the arm allows, not those of a real archer). Measured before
## the twist of the body and the low collar: +14 cm above the arrow at 0 degrees, and at -30 degrees 22 cm off the line and only
## 20 cm behind the nock.
func test_the_string_elbow_is_behind_the_nock_and_level_with_the_arrow_at_full_draw() -> bool:
	var lane: int = 0
	var report: Array[String] = []
	for first_person: bool in [false, true]:
		for pitch: float in [-0.5236, 0.0, 0.6981, 1.0]:
			lane += 1
			var samples := _string_elbow(pitch, first_person, lane)
			check(samples.size() > 40, "the draw was sampled (pitch %.2f)" % pitch)
			var full: Vector3 = Vector3.ZERO
			for sample: Array in samples:
				if float(sample[0]) >= 0.999:
					full = sample[1]
					break
			var label := "%s, %+.0f degrees" % ["first person" if first_person else "third person", rad_to_deg(pitch)]
			var level := absf(pitch) < 0.01
			check(full.y >= (-BodyGaps.ELBOW_LEVEL if level else -0.15 - BodyGaps.ANCHOR) and full.y <= 0.10 + BodyGaps.ANCHOR, "%s: the elbow is level with the arrow, at most 10 cm above it (%+.3f m)" % [label, full.y])
			check(full.z >= 0.25 - BodyGaps.ELBOW_BEHIND, "%s: and 25 cm or more behind the nock (%.3f m)" % [label, full.z])
			check(absf(full.x) <= (0.10 if level else 0.17) + BodyGaps.ANCHOR, "%s: near the line of the arrow seen from above (%+.3f m)" % [label, full.x])
			report.append("%s up %+.3f back %.3f side %+.3f" % [label, full.y, full.z, full.x])
	print("  string elbow at full draw: ", " | ".join(report))
	return true


## Half way through the draw the elbow is not far above the shoulder when aiming level (before: 14 to 25 cm above it, the
## forearm falling to the face), and in every aim it goes from where it starts to where it ends without a hump above both
## (a hand coming to the face with the shoulder down; at full draw the elbow is above the shoulder: the arrow is higher).
func test_the_string_elbow_does_not_rise_above_the_shoulder_in_the_middle_of_the_draw() -> bool:
	var lane: int = 20
	var report: Array[String] = []
	for first_person: bool in [false, true]:
		for pitch: float in [-0.5236, 0.0, 0.6981]:
			lane += 1
			var samples := _string_elbow(pitch, first_person, lane)
			var label := "%s, %+.0f degrees" % ["first person" if first_person else "third person", rad_to_deg(pitch)]
			check(samples.size() > 40, "%s: the draw was sampled" % label)
			var highest := -1.0
			var middle := -1.0
			var at_full := -1.0
			for sample: Array in samples:
				var tension := float(sample[0])
				if tension >= 0.3 and tension <= 0.7:
					highest = maxf(highest, float(sample[2]))
				if tension >= 0.4 and tension <= 0.6:
					middle = maxf(middle, float(sample[2]))
				if tension >= 0.999 and at_full < -0.99:
					at_full = float(sample[2])
			var at_start: float = samples[0][2]
			# First person: the elbow is behind the camera: wider.
			var hump := 0.15 if first_person else 0.09 # the elbow clears the head and the neck on the way up (BodyClearance)
			check(highest <= maxf(at_start, at_full) + hump, "%s: no hump above the start (%+.3f m) and the end (%+.3f m) of the draw (%+.3f m)" % [label, at_start, at_full, highest])
			if absf(pitch) < 0.01:
				check(middle <= 0.08 + BodyGaps.ANCHOR + 0.02, "%s: aiming level, at most 8 cm above the shoulder at half tension (%+.3f m)" % [label, middle])
			report.append("%s %+.3f" % [label, highest])
	print("  highest elbow over the shoulder at 30-70 percent: ", " | ".join(report))
	return true


## While the string is drawn the elbow goes back with the hand, steadily: no jump of the elbow from one side of the body to
## the other (before the fix: 33 cm up and 23 cm sideways between half and full tension at 0 degrees).
func test_the_string_elbow_goes_back_steadily_while_the_bow_is_drawn() -> bool:
	var lane: int = 40
	for first_person: bool in [false, true]:
		for pitch: float in [-0.5236, 0.0, 0.6981]:
			lane += 1
			var samples := _string_elbow(pitch, first_person, lane)
			var label := "%s, %+.0f degrees" % ["first person" if first_person else "third person", rad_to_deg(pitch)]
			var worst_step := 0.0
			var worst_back := 0.0
			var previous: Vector3 = samples[0][1]
			for sample: Array in samples:
				var elbow: Vector3 = sample[1]
				worst_step = maxf(worst_step, elbow.distance_to(previous))
				worst_back = maxf(worst_back, previous.z - elbow.z) # how far it came forward again
				previous = elbow
			check(worst_step <= 0.10, "%s: the elbow never moves more than 10 cm in a tick (%.3f m)" % [label, worst_step])
			check(worst_back <= 0.02, "%s: it does not come forward again while the tension rises (%.3f m)" % [label, worst_back])
			var first: Vector3 = samples[0][1]
			var last: Vector3 = samples[samples.size() - 1][1]
			check(last.z > first.z - 0.03 - BodyGaps.CONTACT, "%s: and it goes back with the nock (from %.3f m to %.3f m behind it)" % [label, first.z, last.z])
	return true
