class_name HitVolumes
extends RefCounted
## Where a projectile meets a unit: the volumes of HitVolumeProfile placed from the simulation state of the unit
## (never the displayed skeleton). `first_hit` finds the first volume a segment of flight crosses.

const PROFILE_PATH := "res://game/data/combat/hit_volume_profile.tres"

static var profile: HitVolumeProfile

## [zone, a, b, radius] of the volumes of the last `volumes_of` call (a sphere has a == b).
static var _out: Array = []


static func ensure() -> void:
	if profile == null:
		profile = load(PROFILE_PATH) as HitVolumeProfile


## The profile in use (loaded on first use): tests read the head from it.
static func profile_or_load() -> HitVolumeProfile:
	ensure()
	return profile


## The volumes of `unit`, in its own frame. Reused array: copy what must be kept.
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
	var shift: Vector3 = unit.ranged.stance_offset()
	var head := Vector3(0.0, eye - p.head_below_eye, 0.0) + shift
	_out.append([Unit.Zone.HEAD, head, head, p.head_radius])
	_out.append([Unit.Zone.TORSO, Vector3(0.0, p.torso_bottom * scale, 0.0), Vector3(0.0, p.torso_top * scale, 0.0) + shift, p.torso_radius])
	var shoulder_y: float = p.shoulder_height * scale
	var state := unit.combat.state
	var ranged_active: bool = unit.equipment.is_ranged_active()
	var string_drawn: bool = ranged_active and not unit.equipment.active_ranged().is_crossbow() and unit.ranged.tension >= p.string_hand_from_tension
	for side: float in [-1.0, 1.0]:
		var shoulder := Vector3(side * p.shoulder_half_width, shoulder_y, 0.0)
		if turn != 0.0:
			# About the vertical through the spine, the left (-x) shoulder going forward (-z): x' = x cos - z sin, z' = x sin + z cos.
			var from_spine := Vector3(shoulder.x, 0.0, -p.stance_pivot_back)
			shoulder = Vector3(from_spine.x * cos(turn) - from_spine.z * sin(turn), shoulder_y, p.stance_pivot_back + from_spine.x * sin(turn) + from_spine.z * cos(turn)) + shift
		var hand := Vector3(side * (p.shoulder_half_width + p.hand_hang_out), shoulder_y - p.hand_hang_drop * scale, 0.0)
		if ranged_active:
			hand = Vector3(side * p.ranged_hand_side, p.ranged_hand_height * scale, -p.ranged_hand_forward)
			if side > 0.0 and string_drawn:
				# The string hand of the bow, drawn: at the anchor by the face (with the head), the arm folded behind the arrow.
				hand = Vector3(p.string_hand_side, (eye - p.string_hand_below_eye * scale), p.string_hand_back) + shift
		elif side < 0.0 and (state == Unit.CombatState.BLOCKING or state == Unit.CombatState.BLOCK_IMPACT):
			hand = Vector3(side * p.guard_hand_side, p.guard_hand_height * scale, -p.guard_hand_forward)
		elif side > 0.0 and (state == Unit.CombatState.WINDUP or state == Unit.CombatState.ACTIVE):
			hand = Vector3(side * p.swing_hand_side, p.swing_hand_height * scale, -p.swing_hand_forward)
		_out.append([Unit.Zone.ARMS, shoulder, hand, p.arm_radius])
		_out.append([Unit.Zone.LEGS, Vector3(side * p.leg_half_gap, p.hip_height * scale, 0.0), Vector3(side * p.leg_half_gap, p.foot_height, 0.0), p.leg_radius])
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
