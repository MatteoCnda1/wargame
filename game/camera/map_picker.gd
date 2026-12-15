class_name MapPicker
extends RefCounted
## What is under a point of the window: the ground of the terrain and the unit, if any (docs/TECH.md 5.8).
##  - The ground comes from the terrain's own triangles (`TerrainSurface.raycast`): exact on a slope and when the ray grazes the
##    ground, which a sampled march or a bilinear height would not be.
##  - The unit is the one whose body (the segment from its feet to its head) is nearest to the cursor on the screen, within
##    `pick_radius_px`: a unit seen from a hundred metres is a few pixels wide and must still be clickable. A unit behind a hill,
##    a wall or a tree trunk is not picked (the terrain is tested on its triangles, the scenery with a physics ray).
## Nothing here reads or writes the simulation; it is a question asked of the picture.

## The answer.
class Pick extends RefCounted:
	## The ray went through the window point.
	var ray_origin: Vector3 = Vector3.ZERO
	var ray_direction: Vector3 = Vector3.FORWARD
	## The ray met the ground.
	var has_point: bool = false
	var point: Vector3 = Vector3.ZERO
	var normal: Vector3 = Vector3.UP
	## The unit under the cursor (null: none).
	var unit: Unit
	## Distance in pixels from the cursor to that unit's body.
	var unit_distance_px: float = INF


## `units` are the candidates; `space` and `terrain` may be null (no scenery test, no ground). Without a terrain the ground is
## the plane y = `flat_y` when that is a number (a scene with a flat floor), else there is none. `screen_units`: the feet already
## projected for this frame (the magnet shares them); built here when null.
static func pick(pose: Transform3D, fov_degrees: float, size: Vector2, screen: Vector2, terrain: Terrain3D,
		units: Array[Unit], space: PhysicsDirectSpaceState3D, settings: TacticalViewSettings, flat_y: float = NAN,
		screen_units: TacticalProjection.UnitScreen = null) -> Pick:
	var result := Pick.new()
	result.ray_origin = pose.origin
	result.ray_direction = TacticalProjection.ray_direction(pose, fov_degrees, size, screen)
	if terrain != null:
		var hit := TerrainSurface.raycast(terrain, result.ray_origin, result.ray_direction, settings.ray_max_distance,
				settings.terrain_slope_limit, settings.march_max_step)
		if hit != null:
			result.has_point = true
			result.point = hit.point
			result.normal = hit.normal
	elif not is_nan(flat_y) and result.ray_direction.y < -1e-6 and result.ray_origin.y > flat_y:
		var t := (flat_y - result.ray_origin.y) / result.ray_direction.y
		if t <= settings.ray_max_distance:
			result.has_point = true
			result.point = result.ray_origin + result.ray_direction * t
			result.point.y = flat_y
	if screen_units == null:
		screen_units = TacticalProjection.UnitScreen.new(TacticalProjection.Frame.new(pose, fov_degrees, size), units)
	result.unit = pick_unit(screen, terrain, screen_units, space, settings, result)
	return result


static func pick_unit(screen: Vector2, terrain: Terrain3D, screen_units: TacticalProjection.UnitScreen,
		space: PhysicsDirectSpaceState3D, settings: TacticalViewSettings, into: Pick = null) -> Unit:
	var best: Unit = null
	var best_score := INF
	var best_distance := INF
	var inner := settings.pick_radius_px * 0.5
	var frame := screen_units.frame
	var terrain_rid := RID()
	if terrain != null and terrain.get_collision() != null:
		terrain_rid = terrain.get_collision().get_rid()
	for i: int in screen_units.units.size():
		var a := screen_units.feet[i]
		if is_nan(a.x):
			continue
		# The feet first: the head is at most `unit_height` of the way up, which on the screen is at most this many pixels from
		# the feet (the head can be nearer to the camera than the feet), so a unit whose feet are further than that from the
		# cursor, plus the radius, cannot be picked and its head is not even projected.
		var near_depth := a.z - settings.unit_height
		if near_depth > 0.1:
			var reach := settings.pick_radius_px + settings.unit_height * frame.focal / near_depth
			if Vector2(a.x - screen.x, a.y - screen.y).length_squared() > reach * reach:
				continue
		var unit := screen_units.units[i]
		var feet := unit.global_position
		var b := frame.project(feet + Vector3.UP * settings.unit_height)
		if is_nan(b.x):
			continue
		var distance := _distance_to_segment(screen, Vector2(a.x, a.y), Vector2(b.x, b.y))
		if distance > settings.pick_radius_px:
			continue
		# Inside half the radius every unit is "under" the cursor and the nearest to the camera wins; further out, the closest.
		var score := maxf(distance - inner, 0.0) * 1000.0 + a.z
		if score >= best_score:
			continue
		if settings.pick_needs_sight and not _in_sight(frame.pose.origin, feet + Vector3.UP * settings.unit_height * 0.6, terrain, space, settings, terrain_rid):
			continue
		best = unit
		best_score = score
		best_distance = distance
	if into != null:
		into.unit_distance_px = best_distance
	return best


## Is nothing solid between the camera and `target`? The terrain on its triangles, the scenery with a ray.
static func _in_sight(from: Vector3, target: Vector3, terrain: Terrain3D, space: PhysicsDirectSpaceState3D,
		settings: TacticalViewSettings, terrain_rid: RID) -> bool:
	var to_target := target - from
	var length := to_target.length()
	if length < 0.5:
		return true
	var direction := to_target / length
	if terrain != null:
		var hit := TerrainSurface.raycast(terrain, from, direction, length - 0.3, settings.terrain_slope_limit,
				settings.march_max_step)
		if hit != null:
			return false
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(from, target - direction * 0.3, settings.sight_mask)
		if terrain_rid.is_valid():
			query.exclude = [terrain_rid]
		if not space.intersect_ray(query).is_empty():
			return false
	return true


static func _distance_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var length_squared := ab.length_squared()
	if length_squared < 1e-6:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / length_squared, 0.0, 1.0)
	return p.distance_to(a + ab * t)
