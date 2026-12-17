extends SceneTree
## Fits the fists of the soldier body (lot `mpfb2-body`, docs/ASSET_PIPELINE.md 3.1) on the handle of the sword and on the bar of the shield.
##   godot --headless --path . --script res://tools/fit_hand_grips.gd
## For the sword hand (the right one) the handle axis is the one of the model of the sword in the hand; for the shield hand (the left one) it is the x
## axis of the hand (the arm solver turns the bar along it). The tool looks for the middle of the fist `G` (UnitVisual._grip_profile_fist, the left hand's
## frame; the right hand has it mirrored) and a curl scale per finger (index, middle, ring, little; the curl of the three joints of the finger scaled
## together) so that the tips of the four fingers are `grip_tip_radius` from the axis, and prints what to write in `hand_pose_profile.tres`
## (`sword_grip`, `shield_grip`), in `UnitVisual._grip_profile_fist` and in `unit_visual_tuning.tres` (`weapon_offset`).
## The fit is done on a soldier of exactly the base height (the model is not scaled).

const RADIUS_SCALE_PENALTY: float = 0.0004
const FINGERS: Array[int] = [HandPose.INDEX, HandPose.MIDDLE, HandPose.RING, HandPose.LITTLE]

var _root: Node3D


func _initialize() -> void:
	_root = Node3D.new()
	root.add_child(_root)
	await physics_frame
	await physics_frame
	var profile := SoldierBody.PROFILE
	profile.height_spread = 0.0
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	var unit := UnitSpawner.spawn(_root, Vector3.ZERO, 0.0, 1, 0, ScriptedController.new().look(0, 0.0, 0.0), 0, false, stats)
	for i: int in 30:
		unit.simulate_tick()
		CombatResolver.end_tick()
	var visual := unit.visual as UnitVisual
	var skeleton := visual.get_skeleton()
	var grips: HandPoseProfile = visual._grip_profile
	var right := HandPose.new()
	right.setup(skeleton, "Right")
	var left := HandPose.new()
	left.setup(skeleton, "Left")
	# the axis of the handle of the sword in the frame of the right hand bone
	var hand_r: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightHand"))
	var marker: Node3D = (visual._sword as WeaponModel).marker(&"Grip")
	var point_r: Vector3 = hand_r.affine_inverse() * marker.global_position
	var axis_r: Vector3 = (hand_r.basis.inverse() * marker.global_basis.y).normalized()
	print("scale of the model ", visual._model.scale.x, "; sword axis in the right hand ", axis_r, " grip marker ", point_r, " (fist now ", visual._grip_profile_fist * Vector3(-1.0, 1.0, 1.0), ")")
	var radius: float = grips.grip_tip_radius
	var best: PackedFloat64Array = PackedFloat64Array([visual._grip_profile_fist.x, visual._grip_profile_fist.y, visual._grip_profile_fist.z,
			1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0])
	var cost: float = _cost(best, right, left, grips, axis_r, radius)
	print("cost before ", cost)
	var step: float = 0.004
	var scale_step: float = 0.08
	for round_index: int in 400:
		var improved: bool = false
		for k: int in best.size():
			for sign_value: float in [1.0, -1.0]:
				var trial: PackedFloat64Array = best.duplicate()
				trial[k] += sign_value * (step if k < 3 else scale_step)
				var c: float = _cost(trial, right, left, grips, axis_r, radius)
				if c < cost - 1.0e-12:
					cost = c
					best = trial
					improved = true
		if not improved:
			step *= 0.6
			scale_step *= 0.6
			if step < 1.0e-5:
				break
	print("cost after ", cost)
	var g := Vector3(best[0], best[1], best[2])
	print("_grip_profile_fist = Vector3(%.4f, %.4f, %.4f)" % [g.x, g.y, g.z])
	var fist_r: Vector3 = g * Vector3(-1.0, 1.0, 1.0)
	var shift: Vector3 = fist_r - point_r
	var offset: Vector3 = visual.tuning.weapon_offset
	print("weapon_offset: add (in the frame of the hand) %s: was %s" % [shift, offset])
	print("tips (right/sword): ", _tips(right, _scaled(grips.sword_grip, best, 3), fist_r, axis_r))
	print("tips (left/shield): ", _tips(left, _scaled(grips.shield_grip, best, 7), g, Vector3.RIGHT))
	print("sword_grip = ", _fmt(_scaled(grips.sword_grip, best, 3)))
	print("shield_grip = ", _fmt(_scaled(grips.shield_grip, best, 7)))
	unit.free()
	quit()


func _scaled(curls: PackedVector3Array, p: PackedFloat64Array, first: int) -> PackedVector3Array:
	var out: PackedVector3Array = curls.duplicate()
	for n: int in FINGERS.size():
		for j: int in 3:
			var c: Vector3 = out[FINGERS[n] + j]
			out[FINGERS[n] + j] = Vector3(c.x * p[first + n], c.y, c.z)
	return out


func _tips(pose: HandPose, curls: PackedVector3Array, point: Vector3, axis: Vector3) -> Array[String]:
	var out: Array[String] = []
	for finger: int in FINGERS:
		var offset: Vector3 = pose.tip(finger, curls) - point
		var along: float = offset.dot(axis)
		out.append("%.1f mm (along %+.1f)" % [(offset - axis * along).length() * 1000.0, along * 1000.0])
	return out


func _cost(p: PackedFloat64Array, right: HandPose, left: HandPose, grips: HandPoseProfile, axis_r: Vector3, radius: float) -> float:
	var g := Vector3(p[0], p[1], p[2])
	var total: float = 0.0
	var sword: PackedVector3Array = _scaled(grips.sword_grip, p, 3)
	var shield: PackedVector3Array = _scaled(grips.shield_grip, p, 7)
	var fist_r: Vector3 = g * Vector3(-1.0, 1.0, 1.0)
	for entry: Array in [[right, sword, fist_r, axis_r], [left, shield, g, Vector3.RIGHT]]:
		var pose: HandPose = entry[0]
		var curls: PackedVector3Array = entry[1]
		var point: Vector3 = entry[2]
		var axis: Vector3 = entry[3]
		var mean_along: float = 0.0
		for finger: int in FINGERS:
			var offset: Vector3 = pose.tip(finger, curls) - point
			var along: float = offset.dot(axis)
			mean_along += along
			var gap: float = (offset - axis * along).length() - radius
			total += gap * gap
		mean_along /= 4.0
		total += 0.25 * mean_along * mean_along
	for k: int in range(3, p.size()):
		total += RADIUS_SCALE_PENALTY * (p[k] - 1.0) * (p[k] - 1.0)
	return total


func _fmt(curls: PackedVector3Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for c: Vector3 in curls:
		parts.append("%.1f, %.1f, %.1f" % [c.x, c.y, c.z])
	return "PackedVector3Array(" + ", ".join(parts) + ")"
