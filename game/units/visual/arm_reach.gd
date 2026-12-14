class_name ArmReach
extends RefCounted
## Two-bone arm solve on a Skeleton3D: puts the hand bone at a target and orients it, the elbow
## staying on the side of a hint. Used by the first person view (UnitVisual) and mirrors the
## authoring solve of tools/build_animation_library.gd.

## Poses the arm of `side` ("Left" or "Right") so that its hand bone sits at `target` (skeleton
## space) with `hand_basis` (skeleton space), the elbow towards `elbow_hint` (skeleton space).
## The collar bone follows the shoulder swing by `collar_share`, at most `collar_max_degrees`.
## `clearance`, when not empty, is [BodyClearanceProfile, body points in the space of the skeleton (`BodyClearance.body_points`), optionally
## the farthest the hand may be pushed out of the body (m; the profile's by default)]:
## the elbow is then turned round the line shoulder-hand, from the side of the hint, until neither segment of the arm nor the fist
## goes into the head, the neck or the trunk (the point of the circle nearest to the hint that is clear, at most `solver_max_turn_degrees`
## away, so that the elbow stays on its own side of the body; the least deep if none is: the hand is then pushed out, see below).
## Returns the distance by which the target was out of reach (0 = reached).
static func reach(skeleton: Skeleton3D, side: String, target: Vector3, hand_basis: Basis, elbow_hint: Vector3,
		collar_share: float, collar_max_degrees: float, clearance: Array = []) -> float:
	var upper: int = skeleton.find_bone(side + "UpperArm")
	var lower: int = skeleton.find_bone(side + "LowerArm")
	var hand: int = skeleton.find_bone(side + "Hand")
	var collar: int = skeleton.find_bone(side + "Shoulder")
	if upper < 0 or lower < 0 or hand < 0 or collar < 0 or not target.is_finite():
		return 0.0
	skeleton.force_update_all_bone_transforms()
	var collar_pose: Transform3D = skeleton.get_bone_global_pose(collar)
	var to_arm: Vector3 = skeleton.get_bone_global_pose(upper).origin - collar_pose.origin
	var to_aim: Vector3 = target - collar_pose.origin
	var share: Quaternion = Quaternion.IDENTITY.slerp(swing(to_arm.normalized(), to_aim.normalized()), collar_share)
	var angle: float = share.get_angle()
	if angle > deg_to_rad(collar_max_degrees):
		share = Quaternion.IDENTITY.slerp(share, deg_to_rad(collar_max_degrees) / angle)
	var collar_parent: Basis = skeleton.get_bone_global_pose(skeleton.get_bone_parent(collar)).basis
	skeleton.set_bone_pose_rotation(collar, (collar_parent.inverse() * Basis(share) * collar_pose.basis).orthonormalized().get_rotation_quaternion())
	skeleton.force_update_all_bone_transforms()
	var shoulder: Transform3D = skeleton.get_bone_global_pose(upper)
	var elbow_pose: Transform3D = skeleton.get_bone_global_pose(lower)
	var wrist_pose: Transform3D = skeleton.get_bone_global_pose(hand)
	var s: Vector3 = shoulder.origin
	var e: Vector3 = elbow_pose.origin
	var w: Vector3 = wrist_pose.origin
	var l1: float = s.distance_to(e)
	var l2: float = e.distance_to(w)
	var max_reach: float = l1 + l2 - 0.002
	var missed: float = maxf(0.0, (target - s).length() - max_reach)
	var goal: Vector3 = target
	var direction: Vector3 = Vector3.FORWARD
	var new_wrist: Vector3 = target
	var new_elbow: Vector3 = e
	# With a body to keep out of: when no bend of the elbow clears it, the hand is pushed out along the shortest way (a few
	# centimetres at most, `solver_hand_push`) and the arm solved again.
	var pushes: int = (clearance[0] as BodyClearanceProfile).solver_pushes if not clearance.is_empty() else 0
	for attempt: int in pushes + 1:
		var to_target: Vector3 = goal - s
		var d: float = clampf(to_target.length(), 0.05, max_reach)
		direction = to_target.normalized()
		var a: float = (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
		var h: float = sqrt(maxf(l1 * l1 - a * a, 0.0))
		var pole: Vector3 = elbow_hint - direction * elbow_hint.dot(direction)
		pole = pole.normalized() if pole.length() > 0.0001 else Vector3.DOWN
		new_wrist = s + direction * d
		if not clearance.is_empty():
			pole = clear_pole(s, direction, a, h, pole, new_wrist, hand_basis, clearance)
			pole = _steady_pole(side, s, direction, a, h, pole, new_wrist, hand_basis, clearance)
		new_elbow = s + direction * a + pole * h
		if clearance.is_empty() or attempt == pushes:
			break
		var profile: BodyClearanceProfile = clearance[0]
		var arm: Array[Vector3] = [s, new_elbow, new_wrist, new_wrist + hand_basis.y * profile.fist_along]
		var push: Array = BodyClearance.arm_push(arm, clearance[1], profile)
		if float(push[0]) <= profile.solver_tolerance:
			break
		var moved: Vector3 = (goal + (push[1] as Vector3) * (float(push[0]) + 0.002) * 1.5) - target
		var farthest: float = float(clearance[2]) if clearance.size() > 2 and float(clearance[2]) > 0.0 else profile.solver_hand_push
		if moved.length() > farthest:
			moved = moved.normalized() * farthest
		goal = target + moved
	var swing_upper := Basis(swing((e - s).normalized(), (new_elbow - s).normalized()))
	var upper_basis: Basis = swing_upper * shoulder.basis
	var swing_lower := Basis(swing((swing_upper * (w - e)).normalized(), (new_wrist - new_elbow).normalized()))
	var lower_basis: Basis = swing_lower * (swing_upper * elbow_pose.basis)
	var parent_basis: Basis = skeleton.get_bone_global_pose(skeleton.get_bone_parent(upper)).basis
	skeleton.set_bone_pose_rotation(upper, (parent_basis.inverse() * upper_basis).orthonormalized().get_rotation_quaternion())
	skeleton.set_bone_pose_rotation(lower, (upper_basis.inverse() * lower_basis).orthonormalized().get_rotation_quaternion())
	skeleton.set_bone_pose_rotation(hand, (lower_basis.inverse() * hand_basis).orthonormalized().get_rotation_quaternion())
	skeleton.force_update_all_bone_transforms()
	return missed


## How deep (m) the arm goes into the body when the elbow is at `s + direction * a + pole * h`.
static func _arm_depth(s: Vector3, direction: Vector3, a: float, h: float, pole: Vector3, wrist: Vector3, hand_basis: Basis, clearance: Array) -> float:
	var profile: BodyClearanceProfile = clearance[0]
	var arm: Array[Vector3] = [s, s + direction * a + pole * h, wrist, wrist + hand_basis.y * profile.fist_along]
	return float(BodyClearance.arm_penetration(arm, clearance[1], profile)[0])


## The elbow bend `pole` moved at most `clearance[4]` radians (where that is as clear of the body as the jump would be) from the one of the last solve of this arm (`clearance[3]`, a dictionary
## side -> pole kept by the caller): the elbow never jumps from one side of the line shoulder-hand to the other between two frames.
static func _steady_pole(side: String, s: Vector3, direction: Vector3, a: float, h: float, pole: Vector3, wrist: Vector3, hand_basis: Basis, clearance: Array) -> Vector3:
	if clearance.size() < 5 or not (clearance[3] is Dictionary):
		return pole
	var memory: Dictionary = clearance[3]
	var before: Vector3 = memory.get(side, Vector3.ZERO)
	if before != Vector3.ZERO:
		before = (before - direction * before.dot(direction))
	if before.length() > 0.0001:
		before = before.normalized()
		var angle: float = before.signed_angle_to(pole, direction)
		var most: float = float(clearance[4])
		if absf(angle) > most:
			# Only where the slower turn goes no deeper into the body than the jump: the body comes first.
			var slower: Vector3 = before.rotated(direction, signf(angle) * most)
			var tolerance: float = (clearance[0] as BodyClearanceProfile).solver_tolerance
			if _arm_depth(s, direction, a, h, slower, wrist, hand_basis, clearance) <= maxf(tolerance, _arm_depth(s, direction, a, h, pole, wrist, hand_basis, clearance)):
				pole = slower
	memory[side] = pole
	return pole


## The elbow bend nearest to `pole` (a unit vector across the line shoulder-hand) that keeps the arm out of the body.
static func clear_pole(s: Vector3, direction: Vector3, a: float, h: float, pole: Vector3, wrist: Vector3, hand_basis: Basis, clearance: Array) -> Vector3:
	var tolerance: float = (clearance[0] as BodyClearanceProfile).solver_tolerance
	var here: float = _arm_depth(s, direction, a, h, pole, wrist, hand_basis, clearance)
	if here <= tolerance:
		return pole
	var best: Vector3 = pole
	var best_depth: float = here
	var steps: int = (clearance[0] as BodyClearanceProfile).solver_steps
	var farthest: int = mini(steps / 2, int(round((clearance[0] as BodyClearanceProfile).solver_max_turn_degrees / (360.0 / float(steps)))))
	for k: int in range(1, farthest + 1):
		for sign_turn: float in [1.0, -1.0]:
			var candidate: Vector3 = pole.rotated(direction, sign_turn * TAU * float(k) / float(steps))
			var candidate_depth: float = _arm_depth(s, direction, a, h, candidate, wrist, hand_basis, clearance)
			if candidate_depth <= tolerance:
				return candidate
			if candidate_depth < best_depth:
				best_depth = candidate_depth
				best = candidate
	return best


## The bones an arm solve changes, in the order the solve sets them.
static func bones_of(skeleton: Skeleton3D, side: String) -> PackedInt32Array:
	return PackedInt32Array([skeleton.find_bone(side + "Shoulder"), skeleton.find_bone(side + "UpperArm"),
			skeleton.find_bone(side + "LowerArm"), skeleton.find_bone(side + "Hand")])


static func swing(from: Vector3, to: Vector3) -> Quaternion:
	if from.dot(to) > 0.99999:
		return Quaternion.IDENTITY
	if from.dot(to) < -0.99999:
		return Quaternion(from.cross(Vector3.UP).normalized() if absf(from.y) < 0.9 else Vector3.RIGHT, PI)
	return Quaternion(from, to)
