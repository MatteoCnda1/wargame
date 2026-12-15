class_name AimConvergence
extends RefCounted
## Where the arrow is pointed when the camera is not on the line of the arrow (third person over the shoulder, docs/TECH.md 5.6).
## The player's controller looks at what the reticle (the middle of the screen) covers: the first thing of the world, of
## the vegetation or of a unit that the camera ray meets in front of the shooter, or else the point of the ray at the sighting
## distance of the weapon. The command then carries the direction from the muzzle to that point, so the simulation never
## reads the camera (the same command comes out of a gamepad, a replay or the network). Pure functions: no node is kept.

## How close to the muzzle the point may be (metres): nearer than that the direction would swing wildly, and the raw look is kept.
const MIN_POINT_DISTANCE := 0.6
## Number of times the muzzle is worked out again from the direction found (it depends on the direction: the offset is in the look frame).
const ITERATIONS := 3
## The chord of the arc that is tested for obstacles (seconds of flight): about 4 ticks, 3 to 4 m of an arrow in the air.
const ARC_DT := 1.0 / 15.0
## At most this many chords (a safety: 4 s of flight). A longer path is not tested further.
const MAX_ARC_STEPS := 60
## An arc whose launch angle differs from the straight line by more than this (radians) is out of range: the straight line is tested.
const MAX_ARC_BEND := 0.35


## What the reticle covers: the point, and the thing the camera ray met there (null when it met nothing: the point is then
## the sighting distance of the weapon, in the air).
class Target:
	extends RefCounted
	var point: Vector3 = Vector3.ZERO
	var collider: Object = null


## The point the reticle covers. `origin` and `direction` are the camera ray; the ray starts where the shooter's eye is
## abeam (what lies between the camera and the shooter is not aimed at). `exclude` holds the shooter's own body.
static func aim_point(space: PhysicsDirectSpaceState3D, origin: Vector3, direction: Vector3, eye: Vector3, mask: int,
		exclude: Array[RID], max_distance: float, fallback_distance: float) -> Target:
	var along := maxf(0.0, direction.dot(eye - origin))
	var start := origin + direction * along
	var target := Target.new()
	target.point = start + direction * fallback_distance
	if space != null and max_distance > 0.0:
		var query := PhysicsRayQueryParameters3D.create(start, start + direction * max_distance, mask)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			target.point = hit.get("position", start) as Vector3
			target.collider = hit.get("collider") as Object
	return target


## What `solve` found: the look angles of the arrow (yaw, pitch, radians) and whether the arrow can go to the point at all.
class Solution:
	extends RefCounted
	var angles: Vector2 = Vector2.ZERO
	## False when the point is too close to the muzzle or not in front of it: `angles` is then the fallback. The arrow cannot
	## go where the reticle is (a wall against the muzzle, something beside the bow that the camera sees past).
	var reachable: bool = true


## The yaw and pitch (radians, Unit convention: pitch up is positive, yaw 0 looks to -Z) of the direction that goes from
## the muzzle to `point`, `muzzle_for` being a Callable (yaw: float, pitch: float) -> Vector3 that gives the muzzle for a
## look. `fallback` is returned when the point is too close to the muzzle or not in front of it.
static func angles_to(muzzle_for: Callable, point: Vector3, yaw: float, pitch: float, fallback: Vector2) -> Vector2:
	return solve(muzzle_for, point, yaw, pitch, fallback).angles


## `angles_to` that also says whether the point could be reached.
static func solve(muzzle_for: Callable, point: Vector3, yaw: float, pitch: float, fallback: Vector2) -> Solution:
	var solution := Solution.new()
	var angles := Vector2(yaw, pitch)
	for i: int in ITERATIONS:
		var muzzle: Vector3 = muzzle_for.call(angles.x, angles.y)
		var to_point := point - muzzle
		if to_point.length() < MIN_POINT_DISTANCE:
			solution.angles = fallback
			solution.reachable = false
			return solution
		var forward := Basis.from_euler(Vector3(angles.y, angles.x, 0.0)) * Vector3.FORWARD
		if to_point.dot(forward) <= 0.0:
			solution.angles = fallback
			solution.reachable = false
			return solution
		var d := to_point.normalized()
		angles = Vector2(atan2(-d.x, -d.z), asin(clampf(d.y, -1.0, 1.0)))
	solution.angles = angles
	return solution


## True when the arrow cannot go from the muzzle to the thing the reticle covers (`target`), tested the way the arrow itself meets
## things (ProjectileSystem._sweep): the world with the projectiles' mask, the hit volumes of the living units and their raised
## shields. The camera sees past what the arrow cannot pass (a low wall at the bow, a pillar beside it, a palisade in front of the
## enemy, a man between the bow and the target). The path is the arc the arrow flies when the shooter compensates the drop (the
## launch angle that reaches the point at the speed of the weapon, drag included); a drop that is not compensated is the
## shooter's range to judge, not an obstacle. The aimed thing itself never blocks: a unit aimed at is not an obstacle to itself,
## and the world object aimed at blocks only when the arrow meets it more than `margin` metres before the point (the camera ray
## meets it a little further than the arrow when the line comes in at a slant).
static func is_blocked(space: PhysicsDirectSpaceState3D, shooter: Unit, eye: Vector3, muzzle: Vector3, target: Target,
		data: RangedWeaponData, margin: float) -> bool:
	if space == null:
		return false
	var rules := ProjectileSystem.rules
	var exclude: Array[RID] = [shooter.get_rid()]
	var near := PhysicsRayQueryParameters3D.create(eye, muzzle, rules.world_mask)
	near.exclude = exclude
	if not space.intersect_ray(near).is_empty():
		return true
	var point := target.point
	var flat := Vector2(point.x - muzzle.x, point.z - muzzle.z)
	var flat_length := flat.length()
	if flat_length < 0.000001:
		return false
	var heading := flat / flat_length
	var speed := data.speed_at(1.0)
	var drag_k := data.projectile.drag_k(rules.air_density)
	var rise := point.y - muzzle.y
	var straight := atan2(rise, flat_length)
	var pitch := straight
	if speed > 0.0:
		pitch = Ballistics.pitch_for(speed, flat_length, rise, drag_k, rules.gravity, ARC_DT)
		if absf(pitch - straight) > MAX_ARC_BEND:
			pitch = straight # out of range: the arrow cannot get there, which is for the shooter to judge
	var aimed_unit := target.collider as Unit
	var candidates := _units_near_line(muzzle, point, shooter, aimed_unit, rules.near_unit_radius)
	var velocity := Vector3(heading.x * cos(pitch), sin(pitch), heading.y * cos(pitch)) * speed
	var position := muzzle
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = rules.world_mask
	query.exclude = exclude
	for i: int in MAX_ARC_STEPS:
		var to: Vector3
		if speed > 0.0:
			Ballistics.step(position, velocity, drag_k, rules.gravity, ARC_DT, out)
			to = out[0]
		else:
			to = point
		var progress := Vector2(to.x - muzzle.x, to.z - muzzle.z).dot(heading)
		var last := progress >= flat_length
		if last:
			# The last chord ends at the point (not beyond).
			var before := Vector2(position.x - muzzle.x, position.z - muzzle.z).dot(heading)
			to = position.lerp(to, clampf((flat_length - before) / maxf(progress - before, 0.000001), 0.0, 1.0)) if speed > 0.0 else point
		if _chord_blocked(space, query, position, to, muzzle, heading, flat_length, margin, target.collider, shooter, candidates):
			return true
		if last:
			break
		position = to
		velocity = out[1]
	return false


## The living units (neither the shooter nor the aimed unit) that the vertical plane of the path passes within `radius` of.
static func _units_near_line(from: Vector3, to: Vector3, shooter: Unit, aimed: Unit, radius: float) -> Array[Unit]:
	var result: Array[Unit] = []
	var a := Vector2(from.x, from.z)
	var segment := Vector2(to.x, to.z) - a
	var length_squared := segment.length_squared()
	for unit: Unit in UnitContacts.units():
		if unit == shooter or unit == aimed or not is_instance_valid(unit) or unit.is_dead:
			continue
		var p := Vector2(unit.global_position.x, unit.global_position.z) - a
		var t := 0.0 if length_squared < 0.000001 else clampf(p.dot(segment) / length_squared, 0.0, 1.0)
		if (p - segment * t).length_squared() <= radius * radius:
			result.append(unit)
	return result


static func _chord_blocked(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D, from: Vector3, to: Vector3,
		muzzle: Vector3, heading: Vector2, flat_length: float, margin: float, aimed: Object, shooter: Unit,
		candidates: Array[Unit]) -> bool:
	if from.distance_squared_to(to) < 0.000001:
		return false
	query.from = from
	query.to = to
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		if hit.get("collider") != aimed:
			return true
		var at := hit.get("position", to) as Vector3
		var progress := Vector2(at.x - muzzle.x, at.z - muzzle.z).dot(heading)
		if progress < flat_length - margin:
			return true
	var rules := ProjectileSystem.rules
	for unit: Unit in candidates:
		if not ProjectileSystem.is_near_unit(unit, from, to):
			continue
		if not HitVolumes.first_hit(unit, from, to).is_empty():
			return true
		if unit.solid.has_shield and ProjectileSystem.shield_hit_fraction(unit, from, to, rules.shield_margin) >= 0.0:
			return true
	return false
