class_name ArmReach
extends RefCounted
## Two-bone arm solve on a Skeleton3D: puts the hand bone at a target and orients it, the elbow
## staying on the side of a hint. Used by the first person view (UnitVisual) and mirrors the
## authoring solve of tools/build_animation_library.gd.

## Poses the arm of `side` ("Left" or "Right") so that its hand bone sits at `target` (skeleton
## space) with `hand_basis` (skeleton space), the elbow towards `elbow_hint` (skeleton space).
## The collar bone follows the shoulder swing by `collar_share`, at most `collar_max_degrees`.
## Returns the distance by which the target was out of reach (0 = reached).
static func reach(skeleton: Skeleton3D, side: String, target: Vector3, hand_basis: Basis, elbow_hint: Vector3,
		collar_share: float, collar_max_degrees: float) -> float:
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
	var to_target: Vector3 = target - s
	var max_reach: float = l1 + l2 - 0.002
	var missed: float = maxf(0.0, to_target.length() - max_reach)
	var d: float = clampf(to_target.length(), 0.05, max_reach)
	var direction: Vector3 = to_target.normalized()
	var a: float = (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h: float = sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pole: Vector3 = elbow_hint - direction * elbow_hint.dot(direction)
	pole = pole.normalized() if pole.length() > 0.0001 else Vector3.DOWN
	var new_elbow: Vector3 = s + direction * a + pole * h
	var new_wrist: Vector3 = s + direction * d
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
