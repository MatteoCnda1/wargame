class_name BodyClearance
extends RefCounted
## How far the arms of a mannequin go into its own head, neck and trunk (volumes of `BodyClearanceProfile` drawn from the bones
## of the skeleton, see there). Presentation only. All positions are in the world.

const PARTS: Array[String] = ["head", "neck", "torso"]


## The positions of the volumes of the body: [head centre, neck from, neck to, trunk from, trunk to], in the world, or in the
## space of the skeleton with `in_skeleton_space`.
static func body_points(skeleton: Skeleton3D, profile: BodyClearanceProfile, in_skeleton_space: bool = false) -> Array[Vector3]:
	var to_world: Transform3D = Transform3D.IDENTITY if in_skeleton_space else skeleton.global_transform
	var head: Transform3D = to_world * skeleton.get_bone_global_pose(skeleton.find_bone("Head"))
	var neck: Vector3 = (to_world * skeleton.get_bone_global_pose(skeleton.find_bone("Neck"))).origin
	var upper_chest: Transform3D = to_world * skeleton.get_bone_global_pose(skeleton.find_bone("UpperChest"))
	var spine: Vector3 = (to_world * skeleton.get_bone_global_pose(skeleton.find_bone("Chest"))).origin
	var centre: Vector3 = head.origin + head.basis.y * profile.head_up + head.basis.z * profile.head_forward
	return [centre, neck, head.origin, spine, upper_chest.origin + upper_chest.basis.y * profile.torso_top_above_upper_chest]


## The arm of `side` ("Left" or "Right"): [shoulder, elbow, wrist, fist centre].
static func arm_points(skeleton: Skeleton3D, side: String, profile: BodyClearanceProfile, in_skeleton_space: bool = false) -> Array[Vector3]:
	var to_world: Transform3D = Transform3D.IDENTITY if in_skeleton_space else skeleton.global_transform
	var hand: Transform3D = to_world * skeleton.get_bone_global_pose(skeleton.find_bone(side + "Hand"))
	return [(to_world * skeleton.get_bone_global_pose(skeleton.find_bone(side + "UpperArm"))).origin,
			(to_world * skeleton.get_bone_global_pose(skeleton.find_bone(side + "LowerArm"))).origin,
			hand.origin, hand.origin + hand.basis.y * profile.fist_along]


## The depth (m) by which the capsule `a`-`b` (radius `radius`) goes into the sphere or capsule `c`-`d` (radius `other`); 0 when apart.
static func depth(a: Vector3, b: Vector3, radius: float, c: Vector3, d: Vector3, other: float) -> float:
	return maxf(0.0, radius + other - segment_distance(a, b, c, d))


## The shortest distance between the segments a-b and c-d.
static func segment_distance(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> float:
	var u: Vector3 = b - a
	var v: Vector3 = d - c
	var w: Vector3 = a - c
	var uu: float = u.dot(u)
	var uv: float = u.dot(v)
	var vv: float = v.dot(v)
	var uw: float = u.dot(w)
	var vw: float = v.dot(w)
	var denominator: float = uu * vv - uv * uv
	var s: float = 0.0
	var t: float = 0.0
	if denominator > 1.0e-9:
		s = clampf((uv * vw - vv * uw) / denominator, 0.0, 1.0)
	t = vv if vv < 1.0e-9 else clampf((uv * s + vw) / vv, 0.0, 1.0)
	if uu > 1.0e-9:
		s = clampf((uv * t - uw) / uu, 0.0, 1.0)
	else:
		s = 0.0
	return (a + u * s).distance_to(c + v * t)


## The deepest an arm ([shoulder, elbow, wrist, fist centre]) goes into the body (`body` from `body_points`), and into which part
## (0 head, 1 neck, 2 trunk): [depth, part]. The upper arm is measured from `upper_arm_skip` beyond the shoulder, the forearm whole,
## the fist as a sphere.
static func arm_penetration(arm: Array[Vector3], body: Array[Vector3], profile: BodyClearanceProfile) -> Array:
	var radii: Array[float] = [profile.head_radius, profile.neck_radius, profile.torso_radius]
	var froms: Array[Vector3] = [body[0], body[1], body[3]]
	var tos: Array[Vector3] = [body[0], body[2], body[4]]
	var upper_from: Vector3 = arm[0] + (arm[1] - arm[0]).normalized() * minf(profile.upper_arm_skip, arm[0].distance_to(arm[1]))
	var deepest: float = 0.0
	var part: int = 0
	for i: int in 3:
		var here: float = maxf(depth(upper_from, arm[1], profile.upper_arm_radius, froms[i], tos[i], radii[i]),
				maxf(depth(arm[1], arm[2], profile.forearm_radius, froms[i], tos[i], radii[i]),
				depth(arm[2], arm[3], profile.fist_radius, froms[i], tos[i], radii[i])))
		if here > deepest:
			deepest = here
			part = i
	return [deepest, part]


## The closest points of the segments a-b and c-d: [on a-b, on c-d].
static func closest_points(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> Array[Vector3]:
	var u: Vector3 = b - a
	var v: Vector3 = d - c
	var w: Vector3 = a - c
	var uu: float = u.dot(u)
	var uv: float = u.dot(v)
	var vv: float = v.dot(v)
	var uw: float = u.dot(w)
	var vw: float = v.dot(w)
	var denominator: float = uu * vv - uv * uv
	var s: float = 0.0
	var t: float = 0.0
	if denominator > 1.0e-9:
		s = clampf((uv * vw - vv * uw) / denominator, 0.0, 1.0)
	t = vv if vv < 1.0e-9 else clampf((uv * s + vw) / vv, 0.0, 1.0)
	if uu > 1.0e-9:
		s = clampf((uv * t - uw) / uu, 0.0, 1.0)
	else:
		s = 0.0
	return [a + u * s, c + v * t]


## The deepest penetration of an arm into the body as [depth, direction]: the direction (unit vector) the arm has to move to get out
## along the shortest way (from the closest point of the body to the closest point of the arm).
static func arm_push(arm: Array[Vector3], body: Array[Vector3], profile: BodyClearanceProfile) -> Array:
	var radii: Array[float] = [profile.head_radius, profile.neck_radius, profile.torso_radius]
	var froms: Array[Vector3] = [body[0], body[1], body[3]]
	var tos: Array[Vector3] = [body[0], body[2], body[4]]
	var upper_from: Vector3 = arm[0] + (arm[1] - arm[0]).normalized() * minf(profile.upper_arm_skip, arm[0].distance_to(arm[1]))
	var segments: Array = [[upper_from, arm[1], profile.upper_arm_radius], [arm[1], arm[2], profile.forearm_radius], [arm[2], arm[3], profile.fist_radius]]
	var deepest: float = 0.0
	var direction: Vector3 = Vector3.ZERO
	for i: int in 3:
		for segment: Array in segments:
			var here: float = depth(segment[0], segment[1], segment[2], froms[i], tos[i], radii[i])
			if here > deepest:
				var points: Array[Vector3] = closest_points(segment[0], segment[1], froms[i], tos[i])
				var away: Vector3 = points[0] - points[1]
				if away.length() > 1.0e-6:
					deepest = here
					direction = away.normalized()
	return [deepest, direction]


## The worst penetration of each arm into each part of the body: {"Right head": m, "Right neck": m, ..., "Left torso": m}.
static func worst(skeleton: Skeleton3D, profile: BodyClearanceProfile) -> Dictionary:
	var body: Array[Vector3] = body_points(skeleton, profile)
	var radii: Array[float] = [profile.head_radius, profile.neck_radius, profile.torso_radius]
	var froms: Array[Vector3] = [body[0], body[1], body[3]]
	var tos: Array[Vector3] = [body[0], body[2], body[4]]
	var out: Dictionary = {}
	for side: String in ["Left", "Right"]:
		var arm: Array[Vector3] = arm_points(skeleton, side, profile)
		var upper_from: Vector3 = arm[0] + (arm[1] - arm[0]).normalized() * minf(profile.upper_arm_skip, arm[0].distance_to(arm[1]))
		for i: int in 3:
			var deepest: float = depth(upper_from, arm[1], profile.upper_arm_radius, froms[i], tos[i], radii[i])
			deepest = maxf(deepest, depth(arm[1], arm[2], profile.forearm_radius, froms[i], tos[i], radii[i]))
			deepest = maxf(deepest, depth(arm[2], arm[3], profile.fist_radius, froms[i], tos[i], radii[i]))
			out["%s %s" % [side, PARTS[i]]] = deepest
	return out
