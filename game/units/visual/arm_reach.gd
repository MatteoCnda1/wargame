class_name ArmReach
extends RefCounted
## Two-bone arm solve on a Skeleton3D: puts the hand bone at a target and orients it, the elbow
## staying on the side of a hint. Used by the first person view (UnitVisual) and mirrors the
## authoring solve of tools/build_animation_library.gd.

## The most rounds of the solve that settle the forearm, the wrist and the hand of a gripping hand before the last (`grip` of `reach`).
const GRIP_PASSES: int = 5
## ... until the wrist and the hand change by less than this (m).
const GRIP_TOLERANCE: float = 0.003

## Poses the arm of `side` ("Left" or "Right") so that its hand bone sits at `target` (skeleton
## space) with `hand_basis` (skeleton space), the elbow towards `elbow_hint` (skeleton space).
## The collar bone follows the shoulder swing by `collar_share`, at most `collar_max_degrees`.
## `clearance`, when not empty, is [BodyClearanceProfile, body points in the space of the skeleton (`BodyClearance.body_points`), optionally
## the farthest the hand may be pushed out of the body (m; the profile's by default)]:
## the elbow is then turned round the line shoulder-hand, from the side of the hint, until neither segment of the arm nor the fist
## goes into the head, the neck or the trunk (the point of the circle nearest to the hint that is clear, at most `solver_max_turn_degrees`
## away, so that the elbow stays on its own side of the body; the least deep if none is: the hand is then pushed out, see below).
## `grip`, when not empty, is [point of the hand that must be at `grip_target` (in the frame of the hand bone), `grip_target` (skeleton space),
## the direction the index side of the hand follows (skeleton space), optionally the hand basis of the tick before (skeleton space) and the
## most the hand may turn from it (radians)]: the hand is then held straight on the forearm (the axis of the hand bone along the
## line elbow-wrist, `ArmReach.straight_hand`), and the wrist is put where that makes the point of the hand reach the target:
## `target` and `hand_basis` are only the first guess of that (a few rounds of the solve settle the elbow, the forearm and the wrist).
## Returns the distance by which the target was out of reach (0 = reached).
static func reach(skeleton: Skeleton3D, side: String, target: Vector3, hand_basis: Basis, elbow_hint: Vector3,
		collar_share: float, collar_max_degrees: float, clearance: Array = [], grip: Array = []) -> float:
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
	var missed: float = 0.0
	var new_wrist: Vector3 = target
	var new_elbow: Vector3 = e
	# With a grip, the wrist is where the point of the hand that holds is at the target: the hand bone is held straight on the forearm,
	# which depends on where the wrist is (and on the bend of the elbow, which the body to keep out of decides). The offset from the wrist
	# to that point (`offset`) is what is looked for: rounds of the solve (Anderson mixing of the last two: the plain rounds only
	# converge slowly when the elbow is open) until it no longer changes, first without the body, then, from there, with it.
	var offset: Vector3 = hand_basis * (grip[0] as Vector3) if not grip.is_empty() else Vector3.ZERO
	var previous_offset: Vector3 = offset
	var previous_out: Vector3 = offset
	var previous_known: bool = false
	# The first rounds are made without the body to keep out of (cheap), the last ones with it.
	var with_body: bool = grip.is_empty() or clearance.is_empty()
	var pass_index: int = 0
	var clear_memory: Dictionary = {}
	# The bend the solve looks for (the nearest to this one that is clear of the body): the hint, then the bend of the round before.
	var hint_vector: Vector3 = elbow_hint
	var last_pole: Vector3 = Vector3.ZERO
	# How far the last round had to push the hand out of the body: the next starts from there, not from the target.
	var carried_push: Vector3 = Vector3.ZERO
	while true:
		var clear: Array = clearance if with_body else []
		if not grip.is_empty():
			target = (grip[1] as Vector3) - offset
			if not clear.is_empty() and clearance.size() > 4 and clearance[3] is Dictionary:
				# Every round starts from the bend of the last tick (the elbow turns by one tick's share however many rounds are made).
				clear = clearance.duplicate()
				clear[3] = (clearance[3] as Dictionary).duplicate()
		missed = maxf(0.0, (target - s).length() - max_reach)
		var goal: Vector3 = target + carried_push
		var direction: Vector3 = Vector3.FORWARD
		new_wrist = goal
		new_elbow = e
		# With a body to keep out of: when no bend of the elbow clears it, the hand is pushed out along the shortest way (a few
		# centimetres at most, `solver_hand_push`) and the arm solved again.
		var pushes: int = (clear[0] as BodyClearanceProfile).solver_pushes if not clear.is_empty() else 0
		for attempt: int in pushes + 1:
			var to_target: Vector3 = goal - s
			var d: float = clampf(to_target.length(), 0.05, max_reach)
			direction = to_target.normalized()
			var a: float = (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
			var h: float = sqrt(maxf(l1 * l1 - a * a, 0.0))
			var pole: Vector3 = hint_vector - direction * hint_vector.dot(direction)
			pole = pole.normalized() if pole.length() > 0.0001 else Vector3.DOWN
			new_wrist = s + direction * d
			if not clear.is_empty():
				pole = clear_pole(s, direction, a, h, pole, new_wrist, hand_basis, clear)
				pole = _steady_pole(side, s, direction, a, h, pole, new_wrist, hand_basis, clear)
			new_elbow = s + direction * a + pole * h
			last_pole = pole
			if clear.is_empty() or attempt == pushes:
				break
			var profile: BodyClearanceProfile = clear[0]
			var arm: Array[Vector3] = [s, new_elbow, new_wrist, new_wrist + hand_basis.y * profile.fist_along]
			var push: Array = BodyClearance.arm_push(arm, clear[1], profile)
			if float(push[0]) <= profile.solver_tolerance:
				break
			var moved: Vector3 = (goal + (push[1] as Vector3) * (float(push[0]) + 0.002) * 1.5) - target
			var farthest: float = float(clear[2]) if clear.size() > 2 and float(clear[2]) > 0.0 else profile.solver_hand_push
			if moved.length() > farthest:
				moved = moved.normalized() * farthest
			goal = target + moved
		carried_push = goal - target if not grip.is_empty() else Vector3.ZERO
		if not grip.is_empty() and clear.size() > 4 and clear[3] is Dictionary:
			clear_memory = clear[3]
		if grip.is_empty():
			break
		if last_pole != Vector3.ZERO and not clear.is_empty():
			hint_vector = last_pole
		hand_basis = straight_hand(new_wrist - new_elbow, grip[2] as Vector3, hand_basis)
		if grip.size() > 4:
			hand_basis = turned_towards(grip[3] as Basis, hand_basis, float(grip[4]))
		var out: Vector3 = hand_basis * (grip[0] as Vector3)
		var residual: Vector3 = out - offset
		pass_index += 1
		if residual.length() < GRIP_TOLERANCE:
			if with_body:
				break
			with_body = true
			previous_known = false
			offset = out
			continue
		if pass_index >= GRIP_PASSES:
			break
		var next: Vector3 = out
		if previous_known:
			var change: Vector3 = residual - (previous_out - previous_offset)
			if change.length_squared() > 1.0e-10:
				next = out - (residual.dot(change) / change.length_squared()) * (out - previous_out)
		previous_offset = offset
		previous_out = out
		previous_known = true
		offset = next
	if not grip.is_empty() and not clear_memory.is_empty():
		(clearance[3] as Dictionary)[side] = clear_memory.get(side, Vector3.ZERO)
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


## The basis of a hand held straight on the forearm: its axis (the fingers, y) along `forearm`, its x axis (the index side) as near as it can
## be to `across` (the string, when the hand hooks it); the palm (z) follows. `fallback` when `forearm` or `across` is nothing.
static func straight_hand(forearm: Vector3, across: Vector3, fallback: Basis) -> Basis:
	if forearm.length() < 0.0001:
		return fallback
	var y: Vector3 = forearm.normalized()
	var x: Vector3 = across - y * across.dot(y)
	if x.length() < 0.05:
		x = fallback.x - y * fallback.x.dot(y)
	x = x.normalized()
	return Basis(x, y, x.cross(y))


## The turn (radians, about the line shoulder-wrist) of an elbow that lies at `toward` (a unit vector square to the line) to the nearest place where
## the forearm, of length `lower_length`, is no further than `skew` (a sine) from square to `bar`. `wrist_from_circle` is the wrist less the centre
## of the circle the elbow turns on (of radius `height`), `sideways` is the unit vector that turns `toward` a quarter turn. 0 when `toward` is fine.
static func elbow_turn(wrist_from_circle: Vector3, toward: Vector3, sideways: Vector3, height: float, bar: Vector3, lower_length: float, skew: float) -> float:
	# The forearm is the wrist less the elbow: its dot with the bar is a - r cos(turn - phi).
	var a: float = wrist_from_circle.dot(bar)
	var bu: float = toward.dot(bar)
	var bw: float = sideways.dot(bar)
	var r: float = height * sqrt(bu * bu + bw * bw)
	var m: float = skew * lower_length
	if r < 0.000001:
		return 0.0
	var phi: float = atan2(bw, bu)
	var lo: float = (a - m) / r
	var hi: float = (a + m) / r
	if lo > 1.0:
		return phi # not reachable: the nearest to square is the turn that makes cos = 1
	if hi < -1.0:
		return wrapf(phi + PI, -PI, PI)
	var t1: float = acos(clampf(hi, -1.0, 1.0))
	var t2: float = acos(clampf(lo, -1.0, 1.0))
	var theta0: float = wrapf(-phi, -PI, PI)
	if (theta0 >= t1 and theta0 <= t2) or (theta0 >= -t2 and theta0 <= -t1):
		return 0.0
	var best: float = 0.0
	var best_gap: float = 1.0e9
	for edge: float in [t1, t2, -t1, -t2]:
		var gap: float = absf(wrapf(edge - theta0, -PI, PI))
		if gap < best_gap:
			best_gap = gap
			best = edge
	return wrapf(best + phi, -PI, PI)


## `to` as far as `from` turns towards it by at most `most` radians (the hand never flips between two ticks, however the elbow jumps).
static func turned_towards(from: Basis, to: Basis, most: float) -> Basis:
	var q_from: Quaternion = from.get_rotation_quaternion()
	var q_to: Quaternion = to.get_rotation_quaternion()
	var angle: float = q_from.angle_to(q_to)
	if angle <= most:
		return to
	return Basis(q_from.slerp(q_to, most / angle))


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
