extends TestSuite
## Phase 2b, aim-camera-head: in the aim of a bow or a crossbow the third person camera sits over the right shoulder, beside the
## head (docs/TECH.md 5.6). The head is never shrunk, see-through or faded: it stays at the side of the picture and never covers the
## reticle, nor does the elbow of the string arm. The arrow goes from the muzzle to the point under the reticle, the command carries it,
## and the reticle says when the arrow cannot go there.

const PITCHES: Array[float] = [-30.0, -15.0, 0.0, 15.0, 30.0, 40.0, 60.0, 75.0]
## The reticle with the ring of the draw (RangedHud: 42 px radius, 45 with its line; it was 30 and 33 before the kit of 17/12/2026) is about 2.7 degrees wide at the aim fov (1080p). Each part
## of the picture has its own limit, a little under what was measured (the smallest gap over a whole shot, every pitch): the head, the neck
## and the trunk 8 degrees (measured 11.0), the arms 5 (7.5), the bow 8 (10.0), the stock of the crossbow 8 (10.9) and its prod 4 (5.8).
const MIN_GAP_HEAD := 8.0
const MIN_GAP_ARM := 5.0
const MIN_GAP_WEAPON := 8.0
const MIN_GAP_PROD := 4.0
## From what point of the blend into the aim the gaps are measured too (the camera starts behind the head, which covers the reticle
## until the camera has gone to the side).
const BLEND_FROM := 0.5

var fx: Phase2Fixture
var _lane: int = 0
var _profile: BodyClearanceProfile = preload("res://game/data/visual/body_clearance_profile.tres")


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


# --- Geometry of the picture -----------------------------------------------------------------------------------

## The angle (degrees) between the optical axis of `cam` and the edge of the sphere: positive when the axis passes outside it
## (the reticle is not on the sphere), negative when it goes through it. A sphere behind the camera is 180 degrees away.
static func gap_of_sphere(cam: Transform3D, centre: Vector3, radius: float) -> float:
	var to := centre - cam.origin
	var distance := to.length()
	if distance <= radius:
		return -90.0
	var forward := -cam.basis.z
	if to.dot(forward) <= 0.0:
		return 180.0
	return rad_to_deg(forward.angle_to(to) - asin(radius / distance))


## The same for the capsule from `a` to `b`: the smallest gap over its axis.
static func gap_of_capsule(cam: Transform3D, a: Vector3, b: Vector3, radius: float) -> float:
	var least := 180.0
	for i: int in 41:
		least = minf(least, gap_of_sphere(cam, a.lerp(b, float(i) / 40.0), radius))
	return least


## The least gap (degrees) a part of the picture may have, see MIN_GAP_*.
static func min_gap(part: String) -> float:
	if part == "head" or part == "neck" or part == "trunk":
		return MIN_GAP_HEAD
	if part == "crossbow prod":
		return MIN_GAP_PROD
	if part.begins_with("bow limb") or part == "crossbow stock":
		return MIN_GAP_WEAPON
	return MIN_GAP_ARM


## The gaps of every part of the body of the archer: head, neck, trunk, upper arm, forearm and fist of both arms.
func gaps(archer: Unit, cam: Transform3D) -> Dictionary:
	var skeleton := (archer.visual as UnitVisual).get_skeleton()
	var body := BodyClearance.body_points(skeleton, _profile)
	var out := {
		"head": gap_of_sphere(cam, body[0], _profile.head_radius),
		"neck": gap_of_capsule(cam, body[1], body[2], _profile.neck_radius),
		"trunk": gap_of_capsule(cam, body[3], body[4], _profile.torso_radius),
	}
	for side: String in ["Left", "Right"]:
		var arm := BodyClearance.arm_points(skeleton, side, _profile)
		out[side + " upper arm"] = gap_of_capsule(cam, arm[0], arm[1], _profile.upper_arm_radius)
		out[side + " forearm"] = gap_of_capsule(cam, arm[1], arm[2], _profile.forearm_radius)
		out[side + " fist"] = gap_of_sphere(cam, arm[3], _profile.fist_radius)
	out.merge(weapon_gaps(archer, cam))
	return out


## The gaps of the weapon in the hands: the four limbs of the bow (as posed), the stock and the prod of the crossbow (boxes: the gap of a
## grid of points over each).
func weapon_gaps(archer: Unit, cam: Transform3D) -> Dictionary:
	var out := {}
	var view: RangedView = null
	for child: Node in archer.visual.get_children():
		if child is RangedView:
			view = child as RangedView
	if view == null:
		return out
	if archer.equipment.slot == Unit.WeaponSlot.BOW:
		var limbs: Array = view.shapes.get("limbs", [])
		for index: int in limbs.size():
			out["bow limb %d" % index] = gap_of_capsule(cam, limbs[index][0], limbs[index][1], 0.04)
	else:
		for part: MeshInstance3D in [view._stock, view._prod]:
			if part == null or not part.is_visible_in_tree():
				continue
			var box := part.get_aabb()
			var least := 180.0
			for ix: int in 3:
				for iy: int in 3:
					for iz: int in 3:
						var local := box.position + box.size * Vector3(float(ix), float(iy), float(iz)) * 0.5
						least = minf(least, gap_of_sphere(cam, part.global_transform * local, 0.01))
			out["crossbow " + ("stock" if part == view._stock else "prod")] = least
	return out


## The distance (m) from the camera to the nearest point of the head sphere.
func head_distance(archer: Unit, cam: Transform3D) -> float:
	var skeleton := (archer.visual as UnitVisual).get_skeleton()
	var body := BodyClearance.body_points(skeleton, _profile)
	return cam.origin.distance_to(body[0]) - _profile.head_radius


# --- A whole shot seen through the camera ----------------------------------------------------------------------

## One archer per entry of `pitches` (degrees), each playing a whole shot with the aim button held (the arrow taken from the bag, nocked,
## drawn, held, loosed, the bow down again; the crossbow: aimed, shot, reloaded), each seen through a camera rig of the same settings as
## the game. The units tick themselves in real physics frames, because the camera arm (SpringArm3D) is placed by the physics server:
## `watch` is called after every physics frame with (index into `pitches`, archer, rig, tick); `rig.aim_amount()` is 1 once the blend
## into the aim is over. `controllers` (one per archer, same order) replace the scripted controllers when given.
func _play(slot: int, pitches: Array[float], watch: Callable, ticks: int = 460, shoulder_side: int = 1, controllers: Array = [], on_spawn: Callable = Callable()) -> void:
	_lane += 1
	ProjectileSystem.reset()
	var archers: Array[Unit] = []
	var rigs: Array[UnitCameraRig] = []
	for i: int in pitches.size():
		var controller: UnitController = controllers[i] if i < controllers.size() else null
		if controller == null:
			var script := ScriptedController.new().look(0, 0.0, deg_to_rad(pitches[i])).block(0, true)
			if slot == Unit.WeaponSlot.CROSSBOW:
				script.attack(120, 2)
			else:
				script.attack(5, 270)
			controller = script
		var archer := fx.spawn(Vector3(1000.0 + 12.0 * float(i), 0.0, 1500.0 + 30.0 * float(_lane % 20)), 0.0, 140 + _lane * 20 + i, controller, 0, _tough(), false)
		archer.equipment.slot = slot
		archer.ranged.reset()
		if slot == Unit.WeaponSlot.CROSSBOW:
			archer.ranged.set_nocked(true)
		var rig := UnitCameraRig.new()
		rig.target = archer
		fx.root.add_child(rig)
		rig.set_process(false) # called by hand below with a frame of 1/60 s
		rig.settings.shake_enabled = false
		rig.settings.shoulder_side = shoulder_side
		archers.append(archer)
		rigs.append(rig)
		if on_spawn.is_valid():
			on_spawn.call(i, archer)
	for tick_index: int in ticks:
		await tree.physics_frame
		for i: int in archers.size():
			rigs[i]._process(1.0 / 60.0)
			watch.call(i, archers[i], rigs[i], tick_index)
	for i: int in archers.size():
		rigs[i].free()
		archers[i].free()
	ProjectileSystem.reset()


## The yaw (degrees; 0 = square to the front, 90 = side on with the left shoulder forward) of the line between the two shoulder joints, as in the
## stance suite: the aim of the bow is seen with the body at about 88 degrees from the front (animation 37 + stance 60, less the lean).
func _shoulder_yaw(archer: Unit) -> float:
	var skeleton := (archer.visual as UnitVisual).get_skeleton()
	var left: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("LeftUpperArm")).origin
	var right: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightUpperArm")).origin
	var line: Vector3 = archer.global_transform.basis.inverse() * (left - right)
	return rad_to_deg(atan2(-line.z, -line.x))


func _head_scale(archer: Unit) -> Vector3:
	var skeleton := (archer.visual as UnitVisual).get_skeleton()
	return skeleton.get_bone_pose_scale(skeleton.find_bone("Head"))


# --- The head -------------------------------------------------------------------------------------------------

func test_the_head_keeps_its_size_in_the_aim_of_the_third_person_and_is_shrunk_in_the_first() -> bool:
	var shrunk := (load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning).first_person_head_scale
	check(shrunk < 0.01, "the head of the first person is shrunk to %.3f" % shrunk)
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var name := "bow" if slot == Unit.WeaponSlot.BOW else "crossbow"
		# Third person: every frame of the shot, from the first of the blend into the aim to the last of the bow down.
		var smallest := [1.0]
		var aimed_frames := [0]
		var in_view := [0]
		var watch := func(_index: int, archer: Unit, rig: UnitCameraRig, _tick: int) -> void:
			smallest[0] = minf(smallest[0], _head_scale(archer).x)
			if rig.aim_amount() > 0.5:
				aimed_frames[0] += 1
				if archer.visual.get("_aim_view") as bool:
					in_view[0] += 1
		await _play(slot, [0.0, 40.0], watch)
		check(aimed_frames[0] > 400, "%s: the aim lasts (%d frames seen)" % [name, aimed_frames[0]])
		check_eq(in_view[0], aimed_frames[0], "%s: the view is in the aim for all of them (the shield dithering is on, so the head test is a real one)" % name)
		check_eq(smallest[0], 1.0, "%s, third person, aiming: the Head bone is at scale 1 on every frame of the shot" % name)
		# First person: the same shot, the head stays shrunk (the camera is the eyes).
		var biggest := [0.0]
		var first_person := func(_index: int, archer: Unit, _rig: UnitCameraRig, _tick: int) -> void:
			biggest[0] = maxf(biggest[0], _head_scale(archer).x)
		await _play_first_person(slot, first_person)
		check(biggest[0] <= shrunk + 1.0e-6, "%s, first person, aiming: the Head bone stays at %.3f (the biggest seen: %.4f)" % [name, shrunk, biggest[0]])
	return true


## A wall behind the archer shortens the arm of the camera: the head must stay out of the proximity fade (it is never see-through in the
## aim). The camera then goes farther to the side, or, in a dead end with walls on both sides, the pivot goes forward.
func test_the_head_stays_beyond_the_proximity_fade_with_a_wall_behind_the_archer() -> bool:
	var fade_max := (load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning).fade_max_distance
	# [wall behind (m from the axis of the archer), walls to both sides (m from the axis, 0 = none)]
	var cases: Array[Vector2] = [Vector2(0.5, 0.0), Vector2(0.7, 0.0), Vector2(1.0, 0.0), Vector2(1.4, 0.0), Vector2(2.2, 0.0), Vector2(0.5, 0.75), Vector2(0.8, 0.75)]
	var pitches: Array[float] = []
	for entry: Vector2 in cases:
		pitches.append(0.0)
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var walls: Array[StaticBody3D] = []
		var on_spawn := func(index: int, archer: Unit) -> void:
			var behind := cases[index].x
			var side := cases[index].y
			var origin := archer.global_position
			walls.append(_box(origin + Vector3(0.0, 2.0, behind + 0.2), Vector3(8.0, 4.0, 0.4)))
			if side > 0.0:
				walls.append(_box(origin + Vector3(side + 0.2, 2.0, 0.0), Vector3(0.4, 4.0, 6.0)))
				walls.append(_box(origin + Vector3(-side - 0.2, 2.0, 0.0), Vector3(0.4, 4.0, 6.0)))
		var nearest: Array[float] = []
		var seen: Array[int] = []
		var camera_to_wall: Array[float] = []
		for entry: Vector2 in cases:
			nearest.append(INF)
			seen.append(0)
			camera_to_wall.append(INF)
		var watch := func(index: int, archer: Unit, rig: UnitCameraRig, _tick: int) -> void:
			if rig.aim_amount() < 0.999:
				return
			seen[index] += 1
			nearest[index] = minf(nearest[index], head_distance(archer, rig.camera.global_transform))
			camera_to_wall[index] = minf(camera_to_wall[index], archer.global_position.z + cases[index].x - rig.camera.global_position.z)
		await _play(slot, pitches, watch, 460, 1, [], on_spawn)
		for index: int in cases.size():
			var label := "%s, wall %.1f m behind%s" % [_label(slot), cases[index].x, (", walls %.2f m to each side" % cases[index].y) if cases[index].y > 0.0 else ""]
			print("WALL %s: the nearest head surface is %.2f m from the camera" % [label, nearest[index]])
			check(seen[index] > 200, "%s: the aim lasts (%d frames)" % [label, seen[index]])
			check(nearest[index] > fade_max, "%s: the head stays beyond the fade of %.2f m on every frame (nearest %.2f m)" % [label, fade_max, nearest[index]])
			check(camera_to_wall[index] > 0.0, "%s: the camera stays in front of the wall behind (%.2f m)" % [label, camera_to_wall[index]])
		for wall: StaticBody3D in walls:
			wall.free()
	return true


## `_apply_head_scale` is also called when the camera goes to the first person and back, when a corpse is frozen and when the skeleton is reset
## (a respawn): none of them may shrink the head while the view is the aim of the third person.
func test_the_head_stays_whole_in_the_aim_after_a_first_person_round_trip_a_frozen_corpse_and_a_reset() -> bool:
	var shrunk := (load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning).first_person_head_scale
	_lane += 1
	var archer := fx.spawn(Vector3(1300.0, 0.0, 1500.0 + 30.0 * float(_lane % 20)), 0.0, 700 + _lane, DummyController.new(), 0, _tough())
	var visual := archer.visual as UnitVisual
	await tree.physics_frame
	check_eq(_head_scale(archer).x, 1.0, "a unit in the third person: the head is whole")
	# 1. the first person and back, in the aim of the third person
	visual.set_aim_view(true)
	check_eq(_head_scale(archer).x, 1.0, "the aim view: the head is whole")
	visual.set_first_person(true)
	check(absf(_head_scale(archer).x - shrunk) < 1.0e-6, "the camera in the eyes (first person): the head is shrunk")
	visual.set_first_person(false)
	check_eq(_head_scale(archer).x, 1.0, "back to the third person while the aim view is on: the head is whole again")
	# 2. a reset of the skeleton (a respawn), the aim view on
	visual.reset_visual()
	check_eq(_head_scale(archer).x, 1.0, "the skeleton reset in the aim view: the head is whole")
	visual.set_first_person(true)
	visual.reset_visual()
	check(absf(_head_scale(archer).x - shrunk) < 1.0e-6, "(a reset in the first person keeps the head hidden)")
	visual.set_first_person(false)
	check_eq(_head_scale(archer).x, 1.0, "and back to the third person: whole")
	# 3. a corpse frozen in the aim view
	visual.start_ragdoll(Vector3(0.0, 40.0, -120.0))
	for frame: int in 8:
		await tree.physics_frame
	visual.freeze_ragdoll()
	check(not visual.is_ragdoll_active(), "the ragdoll is frozen")
	check_eq(_head_scale(archer).x, 1.0, "the corpse frozen in the aim view: the head is whole")
	archer.free()
	return true


## The same shot as `_play` seen from the eyes of the archer (one archer, level aim).
func _play_first_person(slot: int, watch: Callable) -> void:
	_lane += 1
	var script := ScriptedController.new().look(0, 0.0, 0.0).block(0, true)
	if slot == Unit.WeaponSlot.CROSSBOW:
		script.attack(120, 2)
	else:
		script.attack(5, 270)
	var archer := fx.spawn(Vector3(1000.0, 0.0, 1500.0 + 30.0 * float(_lane % 20)), 0.0, 400 + _lane, script, 0, _tough(), false)
	archer.equipment.slot = slot
	archer.ranged.reset()
	if slot == Unit.WeaponSlot.CROSSBOW:
		archer.ranged.set_nocked(true)
	var rig := UnitCameraRig.new()
	rig.target = archer
	rig.mode = UnitCameraRig.Mode.FIRST_PERSON
	fx.root.add_child(rig)
	rig.set_process(false)
	for tick_index: int in 460:
		await tree.physics_frame
		rig._process(1.0 / 60.0)
		watch.call(0, archer, rig, tick_index)
	rig.free()
	archer.free()
	ProjectileSystem.reset()


# --- The picture: the head and the arms stay away from the reticle ---------------------------------------------

func _label(slot: int) -> String:
	return "bow" if slot == Unit.WeaponSlot.BOW else "crossbow"


## Printed: the smallest gap (degrees between the axis of the camera and the edge of the part) of every part of the body, over the whole
## shot, at every pitch, for the bow and the crossbow; the checks are the head, the neck, the trunk and the arms against `min_gap`.
func test_the_head_and_the_elbow_never_cover_the_reticle_in_the_whole_shot_from_minus_30_to_plus_75() -> bool:
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var worst: Array[Dictionary] = []
		var states: Array[Dictionary] = []
		var nearest_head: Array[float] = []
		var turn: Array[float] = []
		for pitch: float in PITCHES:
			worst.append({})
			states.append({})
			nearest_head.append(INF)
			turn.append(0.0)
		var blend: Array[Dictionary] = []
		for pitch: float in PITCHES:
			blend.append({})
		var watch := func(index: int, archer: Unit, rig: UnitCameraRig, _tick: int) -> void:
			if rig.aim_amount() < 0.999:
				# the blend into the aim: the worst gap seen from the half of it on (before, the camera is still behind the head)
				if rig.aim_amount() >= BLEND_FROM:
					var early := gaps(archer, rig.camera.global_transform)
					for key: String in early:
						if not blend[index].has(key) or float(early[key]) < float(blend[index][key]):
							blend[index][key] = early[key]
				return
			var state_name: String = UnitRanged.State.keys()[archer.ranged.state]
			states[index][state_name] = true
			var where := "%s %d%%" % [state_name, roundi(archer.ranged.tension * 100.0)]
			var cam := rig.camera.global_transform
			var now := gaps(archer, cam)
			for key: String in now:
				if not worst[index].has(key) or float(now[key]) < float(worst[index][key][0]):
					worst[index][key] = [now[key], where]
			nearest_head[index] = minf(nearest_head[index], head_distance(archer, cam))
			if archer.ranged.state == UnitRanged.State.HELD:
				turn[index] = _shoulder_yaw(archer)
		await _play(slot, PITCHES, watch)
		for index: int in PITCHES.size():
			var parts: Array[String] = []
			for key: String in blend[index]:
				parts.append("%s %.1f" % [key, blend[index][key]])
			print("BLEND %s %+.0f deg (aim from 50%%): %s" % [_label(slot), PITCHES[index], "; ".join(parts)])
			for key: String in blend[index]:
				check(float(blend[index][key]) >= min_gap(key), "%s %+.0f deg: during the blend into the aim (from %.0f%%) the %s is %.1f degrees from the axis (at least %.1f)" % [_label(slot), PITCHES[index], BLEND_FROM * 100.0, key, blend[index][key], min_gap(key)])
		var fade_max := (load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning).fade_max_distance
		var overall := {}
		for index: int in PITCHES.size():
			var label := "%s %+.0f deg" % [_label(slot), PITCHES[index]]
			var parts: Array[String] = []
			for key: String in worst[index]:
				var gap: float = worst[index][key][0]
				parts.append("%s %.1f" % [key, gap])
				if not overall.has(key) or gap < float(overall[key][0]):
					overall[key] = [gap, label, worst[index][key][1]]
				check(gap >= min_gap(key), "%s: the %s stays %.1f degrees from the axis of the camera at least (worst %.1f, %s)" % [label, key, min_gap(key), gap, worst[index][key][1]])
			print("GAP %s: %s; nearest head surface %.2f m; shoulders at %.0f deg from the front" % [label, "; ".join(parts), nearest_head[index], turn[index]])
			check(nearest_head[index] > fade_max, "%s: the head is farther than the proximity fade (%.2f m) on every frame (nearest %.2f m)" % [label, fade_max, nearest_head[index]])
			for needed: String in ["NOCKING", "DRAWING", "HELD", "LOOSING"] if slot == Unit.WeaponSlot.BOW else ["READY", "LOOSING"]:
				check(states[index].has(needed), "%s: the shot went through %s" % [label, needed])
			if slot == Unit.WeaponSlot.BOW:
				check(absf(turn[index] - 88.0) < 8.0, "%s: the aim was seen in the merged profile (shoulders %.0f deg from the front)" % [label, turn[index]])
		var worst_parts: Array[String] = []
		for key: String in overall:
			worst_parts.append("%s %.1f deg (%s, %s)" % [key, overall[key][0], overall[key][1], overall[key][2]])
		print("WORST GAP %s: %s" % [_label(slot), "; ".join(worst_parts)])
	return true


# --- The arrow goes from the muzzle to the point under the reticle -------------------------------------------------

## A player's archer: a PlayerController (it records every command it produces) with its camera rig, in front of a wall `distance` metres away
## (a plain box wide enough for the whole picture; none when `distance` is 0). The bow is ready with an arrow nocked.
class RecordingPlayer:
	extends PlayerController
	var log: Array[UnitCommand] = []

	func produce(unit: Unit, tick: int) -> UnitCommand:
		var cmd := super.produce(unit, tick)
		log.append(cmd)
		return cmd


## The commands of a recording, played back (the controller of a replay or of a client: no camera, no input).
class Replay:
	extends UnitController
	var log: Array[UnitCommand] = []
	var _cursor: int = 0

	func produce(_unit: Unit, _tick: int) -> UnitCommand:
		var cmd: UnitCommand = log[mini(_cursor, log.size() - 1)]
		_cursor += 1
		return cmd


class Shooter:
	extends RefCounted
	var unit: Unit
	var player: RecordingPlayer
	var rig: UnitCameraRig
	var wall: StaticBody3D
	## One entry per arrow: [muzzle, velocity, the sway the shot was made with, camera transform, the command of that tick]
	var loosed: Array = []
	## The sway (aim_offset) the simulation had after each frame: the one a shot uses is the one of the frame before it.
	var sway: Array[Vector2] = []


func _shooter(index: int, slot: int, wall_distance: float, yaw: float = 0.0, pitch: float = 0.0, with_rig: bool = true, controller: UnitController = null) -> Shooter:
	_lane += 1
	var shooter := Shooter.new()
	var player := RecordingPlayer.new()
	player.capture_mouse = false
	if controller != null:
		player.free()
		player = null
	var origin := Vector3(-2400.0 + 50.0 * float(index), 0.0, 1500.0 + 100.0 * float(_lane % 8))
	shooter.player = player
	shooter.unit = fx.spawn(origin, 0.0, 500 + index, controller if controller != null else player, 0, _tough(), false)
	shooter.unit.equipment.slot = slot
	shooter.unit.ranged.reset()
	shooter.unit.ranged.set_nocked(true)
	if player != null:
		player._yaw = yaw
		player._pitch = pitch
	if wall_distance > 0.0:
		shooter.wall = StaticBody3D.new()
		shooter.wall.collision_layer = 1
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(40.0, 30.0, 0.4)
		shape.shape = box
		shooter.wall.add_child(shape)
		fx.root.add_child(shooter.wall)
		shooter.wall.global_position = origin + Vector3(0.0, 10.0, -wall_distance - 0.2)
	if with_rig:
		shooter.rig = UnitCameraRig.new()
		shooter.rig.target = shooter.unit
		fx.root.add_child(shooter.rig)
		shooter.rig.set_process(false)
		shooter.rig.settings.shake_enabled = false
	var out := shooter
	shooter.unit.projectile_loosed.connect(func(_i: int, _t: float, muzzle: Vector3, velocity: Vector3) -> void:
		out.loosed.append([muzzle, velocity, out.sway.back() if not out.sway.is_empty() else Vector2.ZERO,
				out.rig.camera.global_transform if out.rig != null else Transform3D.IDENTITY,
				out.player.log.back() if out.player != null and not out.player.log.is_empty() else null]))
	return shooter


func _release(shooters: Array[Shooter]) -> void:
	for shooter: Shooter in shooters:
		if shooter.rig != null:
			shooter.rig.free()
		if shooter.wall != null:
			shooter.wall.free()
		shooter.unit.free()
	Input.action_release("block")
	Input.action_release("attack")
	ProjectileSystem.reset()


## Plays the shot of every shooter at once: the aim button from tick 0, the draw from tick 2 (the crossbow: a short press), the
## release at `release_tick`, `frames` physics frames in all. `each_frame` is called after the camera of each, with (shooter, frame).
func _fire(shooters: Array[Shooter], slot: int, frames: int = 150, each_frame: Callable = Callable()) -> void:
	for frame: int in frames:
		if frame == 0:
			Input.action_press("block")
		if slot == Unit.WeaponSlot.BOW:
			if frame == 2:
				Input.action_press("attack")
			if frame == 112:
				Input.action_release("attack")
		else:
			if frame == 20:
				Input.action_press("attack")
			if frame == 24:
				Input.action_release("attack")
		await tree.physics_frame
		for shooter: Shooter in shooters:
			if shooter.rig != null:
				shooter.rig._process(1.0 / 60.0)
			shooter.sway.append(shooter.unit.ranged.aim_offset)
			if each_frame.is_valid():
				each_frame.call(shooter, frame)


## The balance of the aim (tremble) and the dispersion off, then restored.
func _with_no_sway(slot: int, body: Callable) -> void:
	var data := load("res://game/data/ranged/longbow.tres" if slot == Unit.WeaponSlot.BOW else "res://game/data/ranged/crossbow.tres") as RangedWeaponData
	var saved := [data.tremble_base_degrees, data.tremble_growth_degrees_per_second, data.tremble_tired_degrees, data.tremble_per_move_speed, data.spread_degrees]
	data.tremble_base_degrees = 0.0
	data.tremble_growth_degrees_per_second = 0.0
	data.tremble_tired_degrees = 0.0
	data.tremble_per_move_speed = 0.0
	data.spread_degrees = 0.0
	await body.call()
	data.tremble_base_degrees = saved[0]
	data.tremble_growth_degrees_per_second = saved[1]
	data.tremble_tired_degrees = saved[2]
	data.tremble_per_move_speed = saved[3]
	data.spread_degrees = saved[4]


## The point the optical axis of the camera meets (the first thing of the world, vegetation or units; the shooter excluded).
func _axis_point(shooter: Shooter, cam: Transform3D) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(cam.origin, cam.origin - cam.basis.z * 400.0, 7)
	query.exclude = [shooter.unit.get_rid()]
	var hit := shooter.unit.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("position", Vector3.INF) as Vector3


## How the arrow of a loosed shot leaves: the direction it was loosed along without the lift of the sights (what the command asked for).
func _nominal_direction(shooter: Shooter, velocity: Vector3) -> Vector3:
	var data := shooter.unit.equipment.active_ranged()
	var pitch := asin(velocity.normalized().y) - shooter.unit.ranged.zeroing_pitch(data, velocity.length())
	var yaw := atan2(-velocity.x, -velocity.z)
	return Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD


## Where the arrow, flying with gravity and drag, crosses the plane `z` of the point; the miss against the point.
func _arrival(muzzle: Vector3, velocity: Vector3, data: RangedWeaponData, point: Vector3) -> Vector3:
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var position := muzzle
	var vel := velocity
	var k := data.projectile.drag_k(ProjectileSystem.rules.air_density)
	for tick_index: int in 600:
		Ballistics.step(position, vel, k, ProjectileSystem.rules.gravity, 1.0 / 60.0, out)
		if out[0].z <= point.z:
			var fraction := (position.z - point.z) / (position.z - out[0].z)
			return position.lerp(out[0], fraction) - point
		position = out[0]
		vel = out[1]
	return Vector3.INF


func test_the_arrow_leaves_the_muzzle_for_the_point_under_the_reticle_at_10_30_and_60_m() -> bool:
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var distances: Array[float] = [10.0, 30.0, 60.0]
		var shooters: Array[Shooter] = []
		for i: int in distances.size():
			# 3 degrees to the left and 2 up: nothing about the shot is square to the wall
			shooters.append(_shooter(i, slot, distances[i], 0.05, 0.035))
		await _with_no_sway(slot, func() -> void:
			await _fire(shooters, slot))
		var data := shooters[0].unit.equipment.active_ranged()
		for i: int in shooters.size():
			var shooter := shooters[i]
			var label := "%s at %.0f m" % [_label(slot), distances[i]]
			check_eq(shooter.loosed.size(), 1, "%s: one arrow loosed" % label)
			if shooter.loosed.is_empty():
				continue
			var shot: Array = shooter.loosed[0]
			var muzzle: Vector3 = shot[0]
			var cam: Transform3D = shot[3]
			var point := _axis_point(shooter, cam)
			check(point.is_finite(), "%s: the axis of the camera meets the wall" % label)
			var to_point := point - muzzle
			var direction := _nominal_direction(shooter, shot[1])
			var miss := (to_point).cross(direction).length()
			var angle := rad_to_deg(direction.angle_to(to_point))
			var camera_angle := rad_to_deg((-cam.basis.z).angle_to(to_point))
			var arrival := _arrival(muzzle, shot[1], data, point)
			print("AIM %s: the axis of the camera meets the wall %.1f m from the camera; the line of the arrow passes %.4f m from that point (%.4f deg off the direction muzzle - point); the camera's own direction would be %.2f deg off it; with the sights and the fall the arrow then arrives %+.2f m sideways, %+.2f m high" % [label, point.distance_to(cam.origin), miss, angle, camera_angle, arrival.x, arrival.y])
			check(miss < 0.01, "%s: the line of the arrow passes %.4f m from the point under the reticle (less than 1 cm)" % [label, miss])
			check(angle < 0.01, "%s: and %.4f degrees from the direction muzzle - point" % [label, angle])
			check(camera_angle > 0.3, "%s: which is not the direction of the camera (%.2f degrees apart)" % [label, camera_angle])
		_release(shooters)
	return true


func test_the_balance_of_the_aim_moves_the_picture_and_the_shot_the_same_way() -> bool:
	var shooters: Array[Shooter] = [_shooter(0, Unit.WeaponSlot.BOW, 40.0, 0.2, 0.05)]
	var shooter := shooters[0]
	var data := shooter.unit.equipment.active_ranged()
	var saved := [data.spread_degrees, data.tremble_base_degrees]
	data.spread_degrees = 0.0 # the dispersion is a random draw of its own: only the balance is looked at
	data.tremble_base_degrees = 2.0 # a tired archer: 0.7 degrees of sway in the aim, enough to measure
	var worst_picture := [0.0]
	var largest_sway := [0.0]
	var each_frame := func(who: Shooter, _frame: int) -> void:
		if who.rig.aim_amount() < 0.999 or who.unit.ranged.state != UnitRanged.State.HELD:
			return
		# the picture: the optical axis against the look of the mouse (the pitch offset of the walking view is gone in the aim)
		var forward := -who.rig.camera.global_transform.basis.z
		var seen := Vector2(atan2(-forward.x, -forward.z), asin(forward.y))
		var swayed := who.unit.ranged.aim_offset
		var off := seen - Vector2(who.player._yaw, who.player._pitch) - swayed
		worst_picture[0] = maxf(worst_picture[0], rad_to_deg(off.length()))
		largest_sway[0] = maxf(largest_sway[0], rad_to_deg(swayed.length()))
	await _fire(shooters, Unit.WeaponSlot.BOW, 170, each_frame)
	data.spread_degrees = saved[0]
	data.tremble_base_degrees = saved[1]
	check(largest_sway[0] > 0.3, "the aim sways while the string is held (%.2f degrees at most)" % largest_sway[0])
	check(worst_picture[0] < 0.01, "the picture turns by the sway of the simulation, to %.4f degrees" % worst_picture[0])
	check_eq(shooter.loosed.size(), 1, "the arrow was loosed")
	if not shooter.loosed.is_empty():
		var shot: Array = shooter.loosed[0]
		var cmd: UnitCommand = shot[4]
		var offset: Vector2 = shot[2]
		var velocity: Vector3 = shot[1]
		var direction := _nominal_direction(shooter, velocity)
		var left := Vector2(atan2(-direction.x, -direction.z), asin(direction.y)) - Vector2(cmd.look_yaw, UnitRanged.clamp_pitch(data, cmd.look_pitch))
		print("SWAY at the shot: %.3f deg yaw, %.3f deg pitch; the arrow differs from the command by %.4f, %.4f deg" % [rad_to_deg(offset.x), rad_to_deg(offset.y), rad_to_deg(left.x), rad_to_deg(left.y)])
		check(rad_to_deg(offset.length()) > 0.1, "and it swayed at the moment of the shot (%.2f degrees)" % rad_to_deg(offset.length()))
		check(rad_to_deg((left - offset).length()) < 0.01, "the arrow leaves by the same sway on top of the command (%.4f deg apart)" % rad_to_deg((left - offset).length()))
	_release(shooters)
	return true


func test_a_command_does_not_depend_on_the_camera_once_it_is_built() -> bool:
	var slot := Unit.WeaponSlot.BOW
	# 1. A player with a camera: the commands it produces, and the shot they make.
	var first: Array[Shooter] = [_shooter(0, slot, 30.0, 0.1, 0.02)]
	await _with_no_sway(slot, func() -> void:
		await _fire(first, slot))
	var recorded: Array[UnitCommand] = first[0].player.log.duplicate()
	var ticks_of_first: int = recorded.size()
	var shot_a: Array = first[0].loosed[0] if not first[0].loosed.is_empty() else []
	var look_a := Vector2(recorded[50].look_yaw, recorded[50].look_pitch)
	check(ticks_of_first >= 140, "the recording holds the whole shot (%d commands)" % ticks_of_first)
	var raw := Vector2(0.1, 0.02)
	_release(first)
	check(not shot_a.is_empty(), "the recorded player loosed an arrow")
	check((look_a - raw).length() > 0.005, "the command of an aiming tick already carries the direction of the arrow, not the mouse (%.4f rad apart)" % (look_a - raw).length())
	# 2. The same commands played to the same unit (same id, same place) with no camera, no controller of a player, no input at all.
	_lane -= 1
	var replay := Replay.new()
	replay.log = recorded
	var second: Array[Shooter] = [_shooter(0, slot, 30.0, 0.1, 0.02, false, replay)]
	Input.action_release("block")
	Input.action_release("attack")
	await _with_no_sway(slot, func() -> void:
		for frame: int in 150:
			await tree.physics_frame)
	var shot_b: Array = []
	if not second[0].loosed.is_empty():
		shot_b = second[0].loosed[0]
	check(not shot_b.is_empty(), "the replay loosed an arrow")
	if not shot_a.is_empty() and not shot_b.is_empty():
		check_eq(shot_b[0], shot_a[0], "the muzzle of the replay is the same to the last bit (no camera, no player)")
		check_eq(shot_b[1], shot_a[1], "and so is the velocity of the arrow")
	_release(second)
	# 3. And the camera does enter by the command: another camera gives another command for the same mouse.
	var near: Array[Shooter] = [_shooter(0, slot, 30.0, 0.1, 0.02)]
	var far: Array[Shooter] = [_shooter(1, slot, 30.0, 0.1, 0.02)]
	far[0].rig.settings.aim_shoulder_offset = 1.4
	var both: Array[Shooter] = [near[0], far[0]]
	await _fire(both, slot, 40)
	var near_cmd: UnitCommand = near[0].player.log[30]
	var far_cmd: UnitCommand = far[0].player.log[30]
	check(absf(near_cmd.look_yaw - far_cmd.look_yaw) > 0.003, "a camera farther to the side gives another command for the same mouse (%.4f against %.4f)" % [near_cmd.look_yaw, far_cmd.look_yaw])
	_release(both)
	return true


# --- The reticle says when the arrow cannot go where the camera sees ---------------------------------------------------

func _box(centre: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = centre # before it enters the tree: a box that starts at the origin would push anything standing there
	fx.root.add_child(body)
	return body


## The aim held for `frames` frames, the camera and the controller going; returns whether the reticle of `hud` says "blocked" at the end.
func _aim_for(shooter: Shooter, hud: RangedHud, frames: int = 30) -> bool:
	Input.action_press("block")
	for frame: int in frames:
		await tree.physics_frame
		shooter.rig._process(1.0 / 60.0)
	var blocked := hud.reticle_blocked()
	Input.action_release("block")
	for frame: int in 4:
		await tree.physics_frame
	return blocked


func test_the_reticle_turns_red_when_something_the_camera_sees_past_stops_the_arrow() -> bool:
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var label := _label(slot)
		var shooter := _shooter(0, slot, 40.0)
		var hud := RangedHud.new()
		fx.root.add_child(hud)
		hud.bind(shooter.unit)
		hud.force_reticle = true
		var origin := shooter.unit.global_position
		# nothing in the way: the wall 40 m away is what the reticle covers and the arrow reaches it
		check(not await _aim_for(shooter, hud), "%s: open ground, the reticle is plain" % label)
		check(hud.reticle_texture() == UiKit.fixed("hud", "reticle"), "%s: and it is the plain reticle of the kit" % label)
		# a pillar beside the bow: the camera, 0.55 m to the right, sees past its edge; the arrow, from the muzzle at its left, does not
		var pillar := _box(origin + Vector3(-0.125, 1.5, -2.0), Vector3(0.75, 3.0, 1.0))
		var blocked := await _aim_for(shooter, hud)
		check(blocked, "%s: a pillar at the bow that the camera sees past: the reticle says blocked" % label)
		check(shooter.player.aim_blocked == false, "%s: (the flag of the controller is cleared once the aim button is up)" % label)
		Input.action_press("block")
		for frame: int in 30:
			await tree.physics_frame
			shooter.rig._process(1.0 / 60.0)
		check(shooter.player.aim_blocked and hud.reticle_texture() == UiKit.fixed("hud", "reticle_blocked"), "%s: and it is the barred circle of the kit while the aim is held" % label)
		check(absf(hud.reticle_opacity() - hud.style.reticle_opacity) < 1.0e-4 and hud.style.reticle_opacity > 0.3 and hud.style.reticle_opacity < 0.8, "%s: the whole reticle, ring and cross with their outline, is blended see-through (%.2f)" % [label, hud.reticle_opacity()])
		check(hud.reticle_texture() != UiKit.fixed("hud", "reticle"), "%s: the blocked reticle is another shape, read on any enemy or ground" % label)
		Input.action_release("block")
		for frame: int in 4:
			await tree.physics_frame
		check(not hud.reticle_blocked(), "%s: the aim button up, the reticle is plain again" % label)
		check(hud.reticle_texture() == UiKit.fixed("hud", "reticle"), "%s: and it is the plain reticle of the kit" % label)
		pillar.free()
		# the pillar gone: plain again
		check(not await _aim_for(shooter, hud), "%s: the pillar gone, the reticle is plain again" % label)
		# a wall 0.2 m in front of the muzzle: the point is too close to turn the arrow towards, the reticle says blocked
		var close := _box(origin + Vector3(0.0, 2.0, -0.7), Vector3(6.0, 4.0, 0.2))
		check(await _aim_for(shooter, hud), "%s: a wall against the muzzle: blocked" % label)
		close.free()
		# a man in the way of the camera: the arrow reaches him as well, it is the thing the reticle covers: plain
		var man := fx.spawn(origin + Vector3(0.9, 0.0, -14.0), PI, 800 + _lane, DummyController.new(), 1, _tough())
		await tree.physics_frame
		await tree.physics_frame
		check(not await _aim_for(shooter, hud), "%s: an enemy 14 m away is reached by the arrow as by the camera: plain" % label)
		man.free()
		hud.free()
		_release([shooter] as Array[Shooter])
	return true


func test_a_unit_or_a_wall_the_reticle_covers_does_not_block_it_at_10_30_and_60_m() -> bool:
	var slot := Unit.WeaponSlot.BOW
	for distance: float in [10.0, 30.0, 60.0]:
		var shooter := _shooter(0, slot, distance, 0.3, -0.04)
		var hud := RangedHud.new()
		fx.root.add_child(hud)
		hud.bind(shooter.unit)
		hud.force_reticle = true
		check(not await _aim_for(shooter, hud), "a wall at %.0f m, aimed at slantwise: plain reticle (the margin of the settings is %.1f m)" % [distance, shooter.rig.settings.aim_blocked_margin])
		hud.free()
		_release([shooter] as Array[Shooter])
	return true


## The aim held for `frames` frames (the camera and the controller going), the button left down.
func _hold(shooter: Shooter, frames: int = 30) -> void:
	Input.action_press("block")
	for frame: int in frames:
		await tree.physics_frame
		shooter.rig._process(1.0 / 60.0)


func _let_go() -> void:
	Input.action_release("block")
	for frame: int in 4:
		await tree.physics_frame


## The camera ray of the rig: [origin, direction].
func _camera_ray(shooter: Shooter) -> Array:
	return [shooter.rig.camera.global_position, -shooter.rig.camera.global_basis.z]


## `AimConvergence.is_blocked` for an arrow from the shooter's bow to `point`, `collider` being what the reticle covers there.
func _blocked_to(shooter: Shooter, point: Vector3, collider: Object, margin: float = 0.4) -> bool:
	var unit := shooter.unit
	var data := unit.equipment.active_ranged()
	var ranged := unit.ranged
	var muzzle_for := func(yaw: float, pitch: float) -> Vector3:
		return ranged.muzzle_point(data, yaw, UnitRanged.clamp_pitch(data, pitch))
	var solution := AimConvergence.solve(muzzle_for, point, 0.0, 0.0, Vector2.ZERO)
	var muzzle: Vector3 = muzzle_for.call(solution.angles.x, solution.angles.y)
	var target := AimConvergence.Target.new()
	target.point = point
	target.collider = collider
	return AimConvergence.is_blocked(unit.get_world_3d().direct_space_state, unit, ranged.eye_point(), muzzle, target, data, margin)


## The margin is for the thing aimed at: an arrow that meets the wall the reticle covers a hand before the point (the camera sees the
## edge of the wall, the arrow grazes its corner) is not blocked; one that meets it a body length before is.
func test_the_margin_of_the_reticle_is_for_the_wall_aimed_at_and_no_other() -> bool:
	var slot := Unit.WeaponSlot.BOW
	for thickness: float in [0.15, 0.8]:
		var shooter := _shooter(0, slot, 40.0, 0.012, 0.0)
		var hud := RangedHud.new()
		fx.root.add_child(hud)
		hud.bind(shooter.unit)
		hud.force_reticle = true
		await _hold(shooter)
		var ray := _camera_ray(shooter)
		var origin: Vector3 = ray[0]
		var direction: Vector3 = ray[1]
		# a wall `thickness` deep whose right end face is where the camera ray goes through it, midway of its depth: at 4 m
		var depth := (shooter.unit.global_position.z - 4.0 - origin.z) / direction.z
		var end_point := origin + direction * (depth + thickness * 0.5 / absf(direction.z))
		var wall := _box(Vector3(end_point.x - 3.0, end_point.y, shooter.unit.global_position.z - 4.0 - thickness * 0.5), Vector3(6.0, 4.0, thickness))
		for frame: int in 6:
			await tree.physics_frame
			shooter.rig._process(1.0 / 60.0)
		var blocked := hud.reticle_blocked()
		var covered := _axis_point(shooter, shooter.rig.camera.global_transform)
		check(covered.distance_to(end_point) < thickness * 0.5 + 0.3 and covered.z > shooter.unit.global_position.z - 5.0, "wall %.2f m deep: the camera covers the end of the wall at 4 m (%s)" % [thickness, covered])
		if thickness < 0.4:
			check(not blocked, "a wall %.2f m deep: the arrow meets the wall that is aimed at %.2f m before the point, inside the margin of %.1f m: plain" % [thickness, thickness, shooter.rig.settings.aim_blocked_margin])
		else:
			check(blocked, "a wall %.2f m deep: the arrow meets it %.2f m before the point, beyond the margin of %.1f m: blocked" % [thickness, thickness, shooter.rig.settings.aim_blocked_margin])
		await _let_go()
		wall.free()
		hud.free()
		_release([shooter] as Array[Shooter])
	# and a palisade 0.3 m in front of the enemy blocks (it is not the thing aimed at, the margin does not cover it)
	var archer := _shooter(0, slot, 0.0)
	var origin := archer.unit.global_position
	var enemy := fx.spawn(origin + Vector3(0.0, 0.0, -14.0), PI, 900 + _lane, DummyController.new(), 1, _tough())
	var far_wall := _box(origin + Vector3(0.0, 2.0, -20.2), Vector3(10.0, 6.0, 0.4))
	var palisade := _box(origin + Vector3(0.0, 1.0, -13.35 + 0.0), Vector3(6.0, 2.0, 0.1))
	for frame: int in 4:
		await tree.physics_frame
	var enemy_front := origin + Vector3(0.0, 1.3, -13.65)
	check(_blocked_to(archer, enemy_front, enemy), "a palisade 0.3 m before the enemy that is aimed at: the arrow stops in it, blocked")
	check(_blocked_to(archer, origin + Vector3(0.0, 1.3, -20.0), far_wall), "a palisade 6.7 m before the wall that is aimed at: blocked")
	palisade.free()
	check(not _blocked_to(archer, enemy_front, enemy), "the palisade gone: the enemy is reached, plain")
	var near_wall := _box(origin + Vector3(0.0, 1.0, -13.8), Vector3(6.0, 2.0, 0.5))
	check(_blocked_to(archer, enemy_front, enemy), "a wall that starts before the enemy, another object than the enemy: blocked, whatever its distance from the point")
	near_wall.free()
	far_wall.free()
	enemy.free()
	_release([archer] as Array[Shooter])
	return true


## The line from the eye to the muzzle is part of the way: the camera, above the wall, sees past a low wall between the head and the bow.
func test_a_low_wall_between_the_eye_and_the_muzzle_blocks_what_the_camera_sees_past() -> bool:
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var label := _label(slot)
		var shooter := _shooter(0, slot, 40.0)
		# The test needs the camera above the line from the eye to the muzzle. The simulation's eye is at 1.62 m, the camera follows the head of the 1.72 m MPFB2 body
		# in its stance (about 12 cm lower than the eye of the simulation): the aim pivot is raised here (`BodyGaps.AIM_PIVOT`) so that the camera is above that line again: the shipped camera is NOT recalibrated on the new body, that is
		# the lot `body-resync` (WORK_PLAN), whose step 1 measures the camera against the drawn head and removes this raise.
		shooter.rig.settings.aim_pivot_above_head += BodyGaps.AIM_PIVOT
		var hud := RangedHud.new()
		fx.root.add_child(hud)
		hud.bind(shooter.unit)
		hud.force_reticle = true
		await _hold(shooter)
		var unit := shooter.unit
		var data := unit.equipment.active_ranged()
		var eye := unit.ranged.eye_point()
		var muzzle := unit.ranged.muzzle_point(data, unit.look_yaw, unit.look_pitch)
		var camera: Vector3 = _camera_ray(shooter)[0]
		await _let_go()
		var across := eye.distance_to(muzzle)
		print("EYE-MUZZLE %s: eye %s, muzzle %s (%.2f m), camera %s" % [label, eye, muzzle, across, camera])
		check(across > 0.3, "%s: the muzzle is a good way from the eye (%.2f m)" % [label, across])
		# a thin wall across the middle of the line, its top under the camera: the camera ray (above) and the arrow (from the muzzle on) pass it
		var middle := eye.lerp(muzzle, 0.5)
		var top := camera.y - 0.03
		var height := top - (minf(eye.y, muzzle.y) - 0.3)
		var wall := _box(Vector3(middle.x, top - height * 0.5, middle.z), Vector3(0.6, height, 0.04))
		check(middle.y < top and top < camera.y, "%s: the wall is lower than the camera (top %.2f m, camera %.2f m) and crosses the line" % [label, top, camera.y])
		check(await _aim_for(shooter, hud), "%s: a low wall between the eye and the muzzle that the camera sees over: blocked" % label)
		wall.free()
		check(not await _aim_for(shooter, hud), "%s: the wall gone: plain" % label)
		hud.free()
		_release([shooter] as Array[Shooter])
	return true


## The arrow meets what the arrows meet (ProjectileSystem): the hit volumes and the raised shields, not the capsules that push the
## units apart. A shot between two men that stand closer than their bodies' capsules goes through; a shield on the line stops it.
func test_the_reticle_tests_the_volumes_and_the_shields_the_arrow_meets() -> bool:
	var slot := Unit.WeaponSlot.BOW
	var archer := _shooter(0, slot, 0.0)
	var origin := archer.unit.global_position
	var far_wall := _box(origin + Vector3(0.0, 2.0, -30.2), Vector3(20.0, 6.0, 0.4))
	var unit := archer.unit
	var data := unit.equipment.active_ranged()
	var point := origin + Vector3(0.55, 1.5, -30.0)
	# the line of the arrow at 26 m
	var muzzle_for := func(yaw: float, pitch: float) -> Vector3:
		return unit.ranged.muzzle_point(data, yaw, UnitRanged.clamp_pitch(data, pitch))
	var solution := AimConvergence.solve(muzzle_for, point, 0.0, 0.0, Vector2.ZERO)
	var muzzle: Vector3 = muzzle_for.call(solution.angles.x, solution.angles.y)
	var along := (26.0 + muzzle.z - origin.z) / (muzzle.z - point.z)
	var line_x := lerpf(muzzle.x, point.x, clampf(along, 0.0, 1.0))
	var men: Array[Unit] = []
	for offset: float in [-0.3, 0.4]:
		# side on to the shooter: the volumes (torso 0.2 m) are narrower than the capsule (0.35 m) that pushes units apart; the line
		# is 0.3 m from the axis of one and 0.4 m from the other (their capsules, 0.7 m apart, touch without pushing)
		men.append(fx.spawn(Vector3(line_x + offset, origin.y, origin.z - 26.0), PI * 0.5, 950 + _lane + int(offset * 10.0), DummyController.new(), 1, _tough()))
	await tree.physics_frame
	await tree.physics_frame
	var query := PhysicsRayQueryParameters3D.create(muzzle, point, 7)
	query.exclude = [unit.get_rid()]
	var physical := unit.get_world_3d().direct_space_state.intersect_ray(query)
	check(not physical.is_empty() and physical.get("collider") is Unit, "two men 0.7 m apart, the line 0.3 m from one: a ray that follows the line of the arrow meets the capsule of one of them (it is what the old reticle tested)")
	for man: Unit in men:
		check(HitVolumes.first_hit(man, muzzle, point).is_empty(), "and the line of the arrow goes through none of the volumes of his body")
	check(not _blocked_to(archer, point, far_wall), "a shot between two men whose bodies it does not touch: plain")
	# the line of the arrow against the body of one of them: blocked
	men[0].global_position.x = line_x
	men[1].global_position.x = line_x + 3.0
	await tree.physics_frame
	check(_blocked_to(archer, point, far_wall), "a man on the line of the arrow: blocked")
	var chest := Vector3(line_x, 1.3, origin.z - 25.8)
	check(not _blocked_to(archer, chest, men[0]), "the same man is what is aimed at (the camera ray ends on him): he is not an obstacle to himself")
	men[0].combat.state = Unit.CombatState.DEAD
	check(not _blocked_to(archer, point, far_wall), "the man dead: his volumes are not tested (the projectile system skips the dead)")
	men[0].combat.state = Unit.CombatState.IDLE
	for man: Unit in men:
		man.free()
	# a shield on the line: where the shield is on the line and no volume (a shield held out to the side)
	# (near the end of the line: the arc flies high over a man in the middle of a long shot)
	var bearer := fx.spawn(Vector3(line_x, origin.y, origin.z - 27.0), PI, 960 + _lane, ScriptedController.new().block(0, true), 1, _tough(), false)
	for frame: int in 40:
		await tree.physics_frame
	check(bearer.solid.has_shield, "a man with a shield")
	# Somewhere across the line the shield stops the arrow where the body of the man does not: with the shield on his arm the reticle
	# says blocked there, without it plain.
	var low_point := point + Vector3(0.0, -0.5, 0.0) # (the shield is at the chest: the line, with the arc a hand over it, comes down to it)
	var only_shield := 0
	var only_body := 0
	for step: int in 161:
		bearer.global_position.x = line_x - 0.4 + float(step) * 0.005
		bearer.solid.has_shield = true
		var with_shield := _blocked_to(archer, low_point, far_wall)
		bearer.solid.has_shield = false
		var without := _blocked_to(archer, low_point, far_wall)
		if with_shield and not without:
			only_shield += 1
		if without:
			only_body += 1
	bearer.solid.has_shield = true
	print("SHIELD: of 161 places of the man across the line, %d where only the shield stops the arrow, %d where his body does" % [only_shield, only_body])
	check(only_shield > 0, "there are places where the raised shield stops the arrow and the body of the man does not: blocked")
	check(only_body > 0, "and places where his body stops it")
	bearer.free()
	far_wall.free()
	_release([archer] as Array[Shooter])
	return true


## A unit in contact with the muzzle is the thing aimed at, not an obstacle: the point is too close to turn the arrow towards, and the
## reticle is plain; a wall in the same place blocks.
func test_a_man_against_the_muzzle_is_the_target_and_does_not_block_the_reticle() -> bool:
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var label := _label(slot)
		var shooter := _shooter(0, slot, 40.0)
		var hud := RangedHud.new()
		fx.root.add_child(hud)
		hud.bind(shooter.unit)
		hud.force_reticle = true
		var origin := shooter.unit.global_position
		for distance: float in [0.75, 1.0, 1.5]:
			var man := fx.spawn(origin + Vector3(0.45, 0.0, -distance), PI, 970 + _lane, DummyController.new(), 1, _tough())
			await tree.physics_frame
			await tree.physics_frame
			check(not await _aim_for(shooter, hud), "%s: a man %.2f m in front, the muzzle in contact with him: he is the target, plain" % [label, distance])
			man.free()
		var wall := _box(origin + Vector3(0.0, 2.0, -0.7), Vector3(6.0, 4.0, 0.2))
		check(await _aim_for(shooter, hud), "%s: a wall at the same place: blocked" % label)
		wall.free()
		hud.free()
		_release([shooter] as Array[Shooter])
	return true


## The path is the arc of the arrow, not the straight line: a low wall on the line of sight at 30 m, which the arrow flies over on its way
## to a wall 60 m away (the shooter holds the drop), does not block; a high one does.
func test_the_reticle_follows_the_arc_of_the_arrow_over_a_low_wall() -> bool:
	var archer := _shooter(0, Unit.WeaponSlot.BOW, 0.0)
	var origin := archer.unit.global_position
	var far_wall := _box(origin + Vector3(0.0, 2.0, -60.2), Vector3(20.0, 8.0, 0.4))
	var point := origin + Vector3(0.0, 1.5, -60.0)
	var data := archer.unit.equipment.active_ranged()
	var out := Ballistics.fly_to_range(data.speed_at(1.0), Ballistics.pitch_for(data.speed_at(1.0), 60.0, 0.0, data.projectile.drag_k(ProjectileSystem.rules.air_density), ProjectileSystem.rules.gravity),
			data.projectile.drag_k(ProjectileSystem.rules.air_density), ProjectileSystem.rules.gravity, 30.0)
	print("ARC at 30 m of a shot to 60 m: the arrow is %.2f m over its launch height" % out[0])
	var low := _box(origin + Vector3(0.0, 1.0, -30.0), Vector3(6.0, 3.0, 0.3)) # up to 2.5 m: across the straight line of sight (1.5 m)
	await tree.physics_frame
	check(not _blocked_to(archer, point, far_wall), "a wall 2.5 m high across the line of sight at 30 m: the arrow flies over it (the arc is %.1f m up there), plain" % out[0])
	low.free()
	var high := _box(origin + Vector3(0.0, 4.0, -30.0), Vector3(6.0, 8.0, 0.3))
	await tree.physics_frame
	check(_blocked_to(archer, point, far_wall), "a wall 8 m high at 30 m: blocked")
	high.free()
	far_wall.free()
	_release([archer] as Array[Shooter])
	return true


## The reticle goes back to plain whenever the command is produced without the aim: a menu opened in the middle of a blocked aim.
func test_a_menu_or_a_lost_focus_clears_the_blocked_reticle() -> bool:
	var shooter := _shooter(0, Unit.WeaponSlot.BOW, 40.0)
	var origin := shooter.unit.global_position
	var pillar := _box(origin + Vector3(-0.125, 1.5, -2.0), Vector3(0.75, 3.0, 1.0))
	await _hold(shooter)
	check(shooter.player.aim_blocked, "a pillar at the bow: blocked while the aim is held")
	shooter.player.menu_open = true
	for frame: int in 4:
		await tree.physics_frame
		shooter.rig._process(1.0 / 60.0)
	check(not shooter.player.aim_blocked, "a menu opens: the controller no longer says blocked (the command is produced without the aim)")
	shooter.player.menu_open = false
	for frame: int in 4:
		await tree.physics_frame
		shooter.rig._process(1.0 / 60.0)
	check(shooter.player.aim_blocked, "the menu closed, the aim still held: blocked again")
	await _let_go()
	pillar.free()
	_release([shooter] as Array[Shooter])
	return true


## The player aims alone: no magnet towards a man near the reticle, no correction of the drop, no slowing of the look over a target. The
## command carries the line from the muzzle to the point the reticle covers and nothing else (the sight set for a distance, `zero_distance`,
## is the weapon's own and does not follow the target).
func test_there_is_no_aim_assist_the_arrow_goes_to_the_point_under_the_reticle_and_nowhere_else() -> bool:
	var slot := Unit.WeaponSlot.BOW
	var shooter := _shooter(0, slot, 40.0)
	var origin := shooter.unit.global_position
	var hud := RangedHud.new()
	fx.root.add_child(hud)
	hud.bind(shooter.unit)
	await _hold(shooter)
	var ray := _camera_ray(shooter)
	var camera: Vector3 = ray[0]
	var direction: Vector3 = ray[1]
	var before := shooter.player.log.back() as UnitCommand
	# a man 0.45 m beside the line of the reticle at 20 m
	var depth := (origin.z - 20.0 - camera.z) / direction.z
	var on_line := camera + direction * depth
	var man := fx.spawn(Vector3(on_line.x + 0.8, 0.0, on_line.z), PI, 980 + _lane, DummyController.new(), 1, _tough())
	for frame: int in 20:
		await tree.physics_frame
		shooter.rig._process(1.0 / 60.0)
	var after := shooter.player.log.back() as UnitCommand
	check(absf(after.look_yaw - before.look_yaw) < 1.0e-3 and absf(after.look_pitch - before.look_pitch) < 1.0e-3, "a man 0.8 m beside the line of the reticle at 20 m: the command does not turn towards him, 2.3 degrees away (a tolerance of 0.06 degrees: %.5f, %.5f against %.5f, %.5f)" % [after.look_yaw, after.look_pitch, before.look_yaw, before.look_pitch])
	# the arrow goes where the reticle is: the angle between the command and the line from the muzzle to the point the camera covers is nil
	var data := shooter.unit.equipment.active_ranged()
	var covered := _axis_point(shooter, shooter.rig.camera.global_transform)
	var muzzle := shooter.unit.ranged.muzzle_point(data, after.look_yaw, after.look_pitch)
	var asked := Basis.from_euler(Vector3(after.look_pitch, after.look_yaw, 0.0)) * Vector3.FORWARD
	check(rad_to_deg(asked.angle_to((covered - muzzle).normalized())) < 0.02, "and the command goes from the muzzle to the point the reticle covers, to 0.02 degrees (%.4f)" % rad_to_deg(asked.angle_to((covered - muzzle).normalized())))
	# the drop is the player's: the sight is set for a distance of the weapon, whatever is aimed at
	check(data.zero_distance > 0.0 and data.zero_distance < 40.0, "the sight of the weapon is set for %.0f m (fixed in the .tres): beyond it the player aims higher" % data.zero_distance)
	await _let_go()
	man.free()
	hud.free()
	_release([shooter] as Array[Shooter])
	return true


func test_the_camera_sits_above_and_to_the_right_of_the_right_shoulder() -> bool:
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var offsets: Array[Vector3] = []
		for pitch: float in PITCHES:
			offsets.append(Vector3(INF, INF, INF))
		var watch := func(index: int, archer: Unit, rig: UnitCameraRig, _tick: int) -> void:
			if rig.aim_amount() < 0.999 or archer.ranged.state != UnitRanged.State.HELD and archer.ranged.state != UnitRanged.State.READY:
				return
			var skeleton := (archer.visual as UnitVisual).get_skeleton()
			var shoulder: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightUpperArm")).origin
			var frame := Basis.from_euler(Vector3(0.0, archer.look_yaw, 0.0)) # level: the frame of the look without its pitch
			var local := frame.inverse() * (rig.camera.global_position - shoulder)
			# the smallest height above the shoulder and the smallest way to its right, over the aim
			if not offsets[index].is_finite():
				offsets[index] = local
			offsets[index] = Vector3(minf(offsets[index].x, local.x), minf(offsets[index].y, local.y), maxf(offsets[index].z, local.z))
		await _play(slot, PITCHES, watch)
		for index: int in PITCHES.size():
			var local := offsets[index]
			print("CAMERA %s %+.0f deg: at least %.2f m to the right of the right shoulder joint, %.2f m above it" % [_label(slot), PITCHES[index], local.x, local.y])
			check(local.x > 0.25, "%s %+.0f deg: the camera is to the right of the right shoulder (%.2f m)" % [_label(slot), PITCHES[index], local.x])
			if PITCHES[index] <= 0.0:
				check(local.y > 0.1, "%s %+.0f deg: and above it when the aim is level or down (%.2f m); aiming up the arm of the camera swings it under the shoulder, as in any third person orbit" % [_label(slot), PITCHES[index], local.y])
	return true


## The preference of the left shoulder puts the camera on the other side of the head, the side of the arm that holds the bow: the same
## measure, the same limit.
func test_with_the_camera_over_the_left_shoulder_the_head_and_the_arms_still_stay_off_the_reticle() -> bool:
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var worst: Array[Dictionary] = []
		for pitch: float in PITCHES:
			worst.append({})
		var watch := func(index: int, archer: Unit, rig: UnitCameraRig, _tick: int) -> void:
			if rig.aim_amount() < 0.999:
				return
			var now := gaps(archer, rig.camera.global_transform)
			for key: String in now:
				worst[index][key] = minf(float(worst[index].get(key, 180.0)), float(now[key]))
		await _play(slot, PITCHES, watch, 460, -1)
		for index: int in PITCHES.size():
			var parts: Array[String] = []
			for key: String in worst[index]:
				parts.append("%s %.1f" % [key, worst[index][key]])
			print("LEFT %s %+.0f deg: %s" % [_label(slot), PITCHES[index], "; ".join(parts)])
			for key: String in worst[index]:
				check(float(worst[index][key]) >= min_gap(key), "left shoulder, %s %+.0f deg: the %s is %.1f degrees from the axis (at least %.1f)" % [_label(slot), PITCHES[index], key, worst[index][key], min_gap(key)])
	return true
