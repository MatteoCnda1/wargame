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


## The point the reticle covers. `origin` and `direction` are the camera ray; the ray starts where the shooter's eye is
## abeam (what lies between the camera and the shooter is not aimed at). `exclude` holds the shooter's own body.
static func aim_point(space: PhysicsDirectSpaceState3D, origin: Vector3, direction: Vector3, eye: Vector3, mask: int,
		exclude: Array[RID], max_distance: float, fallback_distance: float) -> Vector3:
	var along := maxf(0.0, direction.dot(eye - origin))
	var start := origin + direction * along
	if space != null and max_distance > 0.0:
		var query := PhysicsRayQueryParameters3D.create(start, start + direction * max_distance, mask)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			return hit.get("position", start) as Vector3
	return start + direction * fallback_distance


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


## True when something of `mask` (the shooter's own body excluded) lies on the way of the arrow before the point the reticle
## covers: on the short line from the eye to the muzzle, or on the line from the muzzle to `point` nearer than `margin` metres from
## it (the thing the camera ray met is itself on that line, a little before `point` when the line comes in at a slant). The
## camera sees past what the arrow cannot pass (a low wall at the bow, a pillar beside it, a ridge under the line).
static func is_blocked(space: PhysicsDirectSpaceState3D, eye: Vector3, muzzle: Vector3, point: Vector3, mask: int,
		exclude: Array[RID], margin: float) -> bool:
	if space == null:
		return false
	var near := PhysicsRayQueryParameters3D.create(eye, muzzle, mask)
	near.exclude = exclude
	if not space.intersect_ray(near).is_empty():
		return true
	var length := muzzle.distance_to(point)
	if length <= margin:
		return false
	var query := PhysicsRayQueryParameters3D.create(muzzle, point, mask)
	query.exclude = exclude
	var hit := space.intersect_ray(query)
	return not hit.is_empty() and muzzle.distance_to(hit.get("position", point) as Vector3) < length - margin
