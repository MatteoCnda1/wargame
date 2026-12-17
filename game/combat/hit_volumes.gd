class_name HitVolumes
extends RefCounted
## Where a projectile meets a unit: the volumes of HitVolumeProfile placed from the simulation state of the unit
## (never the displayed skeleton). `first_hit` finds the first volume a segment of flight crosses.

const PROFILE_PATH := "res://game/data/combat/hit_volume_profile.tres"

static var profile: HitVolumeProfile

## Where the left arm is in the list of volumes (`_crouched` and `_from_blow` and the standing list all put it third) and the end of a volume (`[zone, start, end, radius]`).
const LEFT_ARM_VOLUME: int = 2
const VOLUME_END: int = 2

## [zone, a, b, radius] of the volumes of the last `volumes_of` call (a sphere has a == b).
static var _out: Array = []


static func ensure() -> void:
	if profile == null:
		profile = load(PROFILE_PATH) as HitVolumeProfile


## The profile in use (loaded on first use): tests read the head from it.
static func profile_or_load() -> HitVolumeProfile:
	ensure()
	return profile


## The volumes of `unit`, in its own frame. Reused array: copy what must be kept. Each is [zone, a, b, radius].
## The order is fixed: head, trunk, then for the left side (x < 0) the arm and the leg, then the same for the right side.
static func volumes_of(unit: Unit) -> Array:
	ensure()
	var p := profile
	var stats := unit.stats
	var crouching: bool = unit.locomotion.is_crouching
	var scale: float = (stats.eye_height_crouch / stats.eye_height_stand) if crouching else 1.0
	var eye: float = stats.eye_height_crouch if crouching else stats.eye_height_stand
	_out.clear()
	# An archer standing side on: the trunk is turned about the spine (left shoulder forward) and the upper body sits back, away from
	# the string (UnitRanged, never the pose on screen): the shoulders, the head and the top of the trunk follow.
	var turn: float = unit.ranged.stance_angle()
	var stance: float = unit.ranged.stance_fraction()
	var shift: Vector3 = unit.ranged.stance_offset()
	var state := unit.combat.state
	# The guard is reached as the shield goes up (the animation raises it with `state_progress`), and held by the impact.
	var guard: float = 0.0
	if state == Unit.CombatState.BLOCK_IMPACT:
		guard = 1.0
	elif state == Unit.CombatState.BLOCKING:
		guard = clampf(unit.combat.state_progress, 0.0, 1.0)
	var ranged_active: bool = unit.equipment.is_ranged_active()
	if not crouching and not ranged_active:
		# During a blow the body is where the animation draws it, baked tick by tick (BakedBlow): the arm that swings, the shoulders that turn.
		var blow := BakedBlow.of_unit(unit)
		if blow != null:
			return _from_blow(p, blow, state, unit.combat.state_ticks)
	if crouching and guard == 0.0 and not ranged_active:
		_crouched(p)
		if unit.solid.holds_handle:
			var grip: Vector3 = unit.solid.grip_point()
			(_out[LEFT_ARM_VOLUME] as Array)[VOLUME_END] = Vector3(grip.x, grip.y, -grip.z)
		return _out
	var head := Vector3(p.head_offset.x, eye + p.head_offset.y, p.head_offset.z) + shift
	_out.append([Unit.Zone.HEAD, head, head, p.head_radius])
	_out.append([Unit.Zone.TORSO, Vector3(0.0, p.torso_bottom * scale, p.torso_bottom_back), Vector3(0.0, p.torso_top * scale, p.torso_top_back) + shift, p.torso_radius])
	var shoulder_y: float = p.shoulder_height * scale
	# The line between the shoulders: its angle (the left shoulder forward), half its length and its middle, from the rest pose to the
	# guard, then to the stance of the archer (the weapon's turn on top, and the extra turn of the collar bones).
	var angle: float = deg_to_rad(lerpf(p.rest_shoulder_turn_degrees, p.guard_shoulder_turn_degrees, guard)) + turn + deg_to_rad(p.stance_shoulder_extra_degrees) * stance
	var half: float = lerpf(lerpf(p.rest_shoulder_half_width, p.guard_shoulder_half_width, guard), p.stance_shoulder_half_width, stance)
	var middle: Vector2 = p.rest_shoulder_centre.lerp(p.guard_shoulder_centre, guard).lerp(p.stance_shoulder_centre, stance)
	var crossbow: bool = ranged_active and unit.equipment.active_ranged().is_crossbow()
	if crossbow:
		angle = deg_to_rad(p.crossbow_shoulder_turn_degrees)
		half = p.crossbow_shoulder_half_width
		middle = p.crossbow_shoulder_centre
		shoulder_y = p.crossbow_shoulder_height * scale
	var along := Vector3(cos(angle) * half, 0.0, sin(angle) * half)
	var shoulders: Array[Vector3] = [Vector3(middle.x, shoulder_y, middle.y) - along + shift, Vector3(middle.x, shoulder_y, middle.y) + along + shift]
	var string_drawn: bool = ranged_active and not crossbow and unit.ranged.tension >= p.string_hand_from_tension
	for index: int in 2:
		var side: float = -1.0 if index == 0 else 1.0
		var hand: Vector3 = (p.rest_hand_left if index == 0 else p.rest_hand_right).lerp(p.guard_hand_left if index == 0 else p.guard_hand_right, guard)
		hand.y *= scale
		if index == 0 and not ranged_active and unit.solid.holds_handle:
			# The shield arm ends where the fist closes on the handle of the shield, as the shield is now (the arm drawn is solved to it).
			var grip: Vector3 = unit.solid.grip_point()
			hand = Vector3(grip.x, grip.y, -grip.z)
		elif index == 0 and guard > 0.0 and not ranged_active and unit.solid.has_shield:
			var extra: Vector3 = unit.solid.stance.guard_lift - p.guard_lift_reference
			hand += Vector3(extra.x, extra.y, -extra.z) * guard # the profile is in the frame of the node (-z forward), the stance in the one of the simulation
		if ranged_active:
			if crossbow:
				hand = p.crossbow_hand_left if index == 0 else p.crossbow_hand_right
				hand.y *= scale
			elif side < 0.0:
				hand = p.bow_hand
				hand.y = eye + (p.bow_hand.y - stats.eye_height_stand) if crouching else p.bow_hand.y
			elif string_drawn:
				# The string hand of the bow, drawn: at the anchor by the face (with the head), the arm folded behind the arrow.
				hand = Vector3(p.string_hand_side, (eye - p.string_hand_below_eye * scale), p.string_hand_back) + shift
			else:
				hand = p.bow_nock_hand
				hand.y = eye + (p.bow_nock_hand.y - stats.eye_height_stand) if crouching else p.bow_nock_hand.y
		_out.append([Unit.Zone.ARMS, shoulders[index], hand, p.arm_radius])
		var hip: Vector3 = p.hip_left if index == 0 else p.hip_right
		var foot: Vector3 = p.foot_left if index == 0 else p.foot_right
		hip.y *= scale
		_out.append([Unit.Zone.LEGS, hip, foot, p.leg_radius])
	return _out


## The volumes of a body in a blow, from the landmarks baked at that tick of that phase.
static func _from_blow(p: HitVolumeProfile, blow: BakedBlow, state: int, tick: int) -> Array:
	var head := blow.landmark(state, tick, BakedBlow.Pose.HEAD)
	_out.append([Unit.Zone.HEAD, head, head, p.head_radius])
	_out.append([Unit.Zone.TORSO, blow.landmark(state, tick, BakedBlow.Pose.TRUNK_BOTTOM), blow.landmark(state, tick, BakedBlow.Pose.TRUNK_TOP), p.torso_radius])
	_out.append([Unit.Zone.ARMS, blow.landmark(state, tick, BakedBlow.Pose.SHOULDER_L), blow.landmark(state, tick, BakedBlow.Pose.HAND_L), p.arm_radius])
	_out.append([Unit.Zone.LEGS, blow.landmark(state, tick, BakedBlow.Pose.HIP_L), blow.landmark(state, tick, BakedBlow.Pose.FOOT_L), p.leg_radius])
	_out.append([Unit.Zone.ARMS, blow.landmark(state, tick, BakedBlow.Pose.SHOULDER_R), blow.landmark(state, tick, BakedBlow.Pose.HAND_R), p.arm_radius])
	_out.append([Unit.Zone.LEGS, blow.landmark(state, tick, BakedBlow.Pose.HIP_R), blow.landmark(state, tick, BakedBlow.Pose.FOOT_R), p.leg_radius])
	return _out


## The crouched pose, as measured (HitVolumeProfile.crouch_*).
static func _crouched(p: HitVolumeProfile) -> Array:
	_out.append([Unit.Zone.HEAD, p.crouch_head, p.crouch_head, p.head_radius])
	_out.append([Unit.Zone.TORSO, p.crouch_trunk_bottom, p.crouch_trunk_top, p.torso_radius])
	_out.append([Unit.Zone.ARMS, p.crouch_shoulder_left, p.crouch_hand_left, p.arm_radius])
	_out.append([Unit.Zone.LEGS, p.crouch_hip_left, p.crouch_foot_left, p.leg_radius])
	_out.append([Unit.Zone.ARMS, p.crouch_shoulder_right, p.crouch_hand_right, p.arm_radius])
	_out.append([Unit.Zone.LEGS, p.crouch_hip_right, p.crouch_foot_right, p.leg_radius])
	return _out


## The first volume of `unit` the segment `from`-`to` (world space) crosses: [fraction, zone, world point], or an empty
## array. A segment that starts inside a volume hits at fraction 0. On a tie the lower zone index wins (head first).
static func first_hit(unit: Unit, from: Vector3, to: Vector3) -> Array:
	var inverse := unit.global_transform.affine_inverse()
	var a: Vector3 = inverse * from
	var b: Vector3 = inverse * to
	var best := 2.0
	var best_zone: int = -1
	for volume: Array in volumes_of(unit):
		var t := segment_capsule(a, b - a, volume[1], volume[2], volume[3])
		if t >= 0.0 and (t < best or (t == best and int(volume[0]) < best_zone)):
			best = t
			best_zone = volume[0]
	if best_zone < 0:
		return []
	return [best, best_zone, from.lerp(to, best)]


## The first fraction (0..1) of the segment `p0` + `d` * t inside the capsule `a`-`b` of radius `r`, or -1.
static func segment_capsule(p0: Vector3, d: Vector3, a: Vector3, b: Vector3, r: float) -> float:
	var ba := b - a
	var baba := ba.dot(ba)
	if baba < 0.000001:
		return segment_sphere(p0, d, a, r)
	var oa := p0 - a
	# Starting inside the capsule is a hit at once.
	var along := clampf(oa.dot(ba) / baba, 0.0, 1.0)
	if (oa - ba * along).length_squared() <= r * r:
		return 0.0
	var bard := ba.dot(d)
	var baoa := ba.dot(oa)
	var rdoa := d.dot(oa)
	var oaoa := oa.dot(oa)
	# `d` is the whole segment of the tick, not a unit direction: the quadratic carries its length (a unit `d` gives the usual form).
	var qa := baba * d.dot(d) - bard * bard
	var qb := baba * rdoa - baoa * bard
	var qc := baba * oaoa - baoa * baoa - r * r * baba
	var best := -1.0
	var h := qb * qb - qa * qc
	if h >= 0.0 and qa > 0.000000001:
		var t := (-qb - sqrt(h)) / qa
		if t >= 0.0 and t <= 1.0:
			var y := baoa + t * bard
			if y > 0.0 and y < baba:
				best = t
	for end: Vector3 in [a, b]:
		var t_end := segment_sphere(p0, d, end, r)
		if t_end >= 0.0 and (best < 0.0 or t_end < best):
			best = t_end
	return best


static func segment_sphere(p0: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := p0 - c
	var qb := oc.dot(d)
	var qa := d.dot(d)
	var qc := oc.dot(oc) - r * r
	if qc <= 0.0:
		return 0.0
	if qa < 0.000000001:
		return -1.0
	var h := qb * qb - qa * qc
	if h < 0.0:
		return -1.0
	var t := (-qb - sqrt(h)) / qa
	return t if t >= 0.0 and t <= 1.0 else -1.0
