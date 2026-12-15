extends TestSuite
## Phase 3, tactical view: what is read from the terrain of battle_01 (docs/TECH.md 5.7). The height of the ground against the
## physics engine, the click on the map at several angles and heights, grazing and on cliffs, and the high camera that never
## goes under the ground nor through the scenery.

const MAP_SCENE := "res://maps/battle_01/battle_01.tscn"
## The accuracy asked of a click (metres).
const CLICK_TOLERANCE: float = 0.05
const WINDOW := Vector2(1600.0, 900.0)

var _map: Node3D
var _terrain: Terrain3D
var _settings: TacticalViewSettings
var _space: PhysicsDirectSpaceState3D
var _rng := RandomNumberGenerator.new()


func before_all() -> void:
	_map = (load(MAP_SCENE) as PackedScene).instantiate()
	tree.root.add_child(_map)
	_terrain = _map.get_node("Terrain3D")
	var camera := Camera3D.new() # the terrain wants a camera for its levels of detail (it logs an error without one)
	_map.add_child(camera)
	_terrain.set_camera(camera)
	for i in 10:
		await tree.physics_frame
	_settings = TacticalViewSettings.default()
	_space = tree.root.get_world_3d().direct_space_state
	_rng.seed = 20261214


func after_all() -> void:
	_map.queue_free()
	await tree.process_frame


## The height the physics engine gives under (x, z), from a ray that crosses the ground (NAN when it hits nothing).
func _physics_height(x: float, z: float, near_y: float) -> float:
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, near_y + 4.0, z), Vector3(x, near_y - 4.0, z), 1)
	var hit := _space.intersect_ray(query)
	return NAN if hit.is_empty() else (hit["position"] as Vector3).y


func _random_ground() -> Vector3:
	for attempt: int in 50:
		var x := _rng.randf_range(-440.0, 440.0)
		var z := _rng.randf_range(-440.0, 440.0)
		var h := TerrainSurface.height_at(_terrain, x, z)
		if not is_nan(h):
			return Vector3(x, h, z)
	return Vector3.ZERO


## A ground point whose triangle is steep (normal.y under `max_normal_y`).
func _steep_ground(max_normal_y: float) -> Vector3:
	for attempt: int in 4000:
		var point := _random_ground()
		if TerrainSurface.normal_at(_terrain, point.x, point.z).y < max_normal_y:
			return point
	return Vector3.ZERO


## Is the point under this window position well defined? A ray that grazes a ridge, or runs along the ground at under two
## degrees, hits the ground at a point that moves by metres if the ray moves by a millimetre: no click can be asked to be exact
## there. The test is the physics engine's own: the rays one pixel to each side must land within half a metre of the centre's.
func _is_stable(pose: Transform3D, screen: Vector2) -> bool:
	var origin := pose.origin
	var centre := _physics_ray_hit(origin, TacticalProjection.ray_direction(pose, _settings.fov, WINDOW, screen))
	if centre.is_empty():
		return false
	for offset: Vector2 in [Vector2(1.0, 0.0), Vector2(-1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.0, -1.0)]:
		var other := _physics_ray_hit(origin, TacticalProjection.ray_direction(pose, _settings.fov, WINDOW, screen + offset))
		if other.is_empty() or (other["position"] as Vector3).distance_to(centre["position"] as Vector3) > 0.5:
			return false
	return true


## The first thing the physics engine meets, when it is the terrain (a rock or a cave wall in the way is scenery, not ground: nothing).
func _physics_ray_hit(origin: Vector3, direction: Vector3) -> Dictionary:
	var hit := _space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + direction * 2500.0, 1))
	if hit.is_empty() or hit["collider"] != _terrain:
		return {}
	return hit


# --- The ground ------------------------------------------------------------------------------------------------------------

func test_height_is_the_triangle_of_the_collision() -> bool:
	var worst := 0.0
	var steep_checked := 0
	for i: int in 1500:
		var point := _random_ground()
		var reference := _physics_height(point.x, point.z, point.y)
		if is_nan(reference):
			continue
		worst = maxf(worst, absf(reference - point.y))
		if TerrainSurface.normal_at(_terrain, point.x, point.z).y < 0.8:
			steep_checked += 1
	check(worst < 0.0005, "height_at agrees with the physics ray to under half a millimetre (worst %.3f mm)" % (worst * 1000.0))
	check(steep_checked > 20, "and the sample includes steep cells (%d)" % steep_checked)
	# The bilinear height of Terrain3D is not the surface: the reason this class exists.
	var worst_bilinear := 0.0
	for i: int in 1500:
		var point := _random_ground()
		worst_bilinear = maxf(worst_bilinear, absf(_terrain.data.get_surface_height(point) - point.y))
	check(worst_bilinear > 0.01, "get_surface_height is off by centimetres on a steep cell (%.1f cm): it cannot serve for a click" % (worst_bilinear * 100.0))
	return true


func test_height_is_nan_outside_the_terrain() -> bool:
	check(is_nan(TerrainSurface.height_at(_terrain, 5000.0, 0.0)), "no ground outside the regions")
	var bounds := TerrainSurface.bounds(_terrain)
	check(bounds.size.x >= 1024.0 and bounds.size.y >= 1024.0, "the bounds cover the 4 x 4 regions (%s)" % bounds)
	return true


func test_normal_points_up_and_is_a_unit_vector() -> bool:
	for i: int in 200:
		var point := _random_ground()
		var normal := TerrainSurface.normal_at(_terrain, point.x, point.z)
		check(absf(normal.length() - 1.0) < 1e-5 and normal.y > 0.0, "unit normal pointing up at %s" % [point])
	return true


# --- The click ---------------------------------------------------------------------------------------------------------------

func _camera_looking_at(ground: Vector3, yaw: float, pitch_degrees: float, distance: float) -> TacticalCamera:
	var camera := TacticalCamera.new()
	camera.settings = _settings
	camera.terrain = _terrain
	tree.root.add_child(camera)
	camera.place(ground, yaw, deg_to_rad(pitch_degrees), distance)
	return camera


## The window centre looks at the focus: the pick there must land on the ground point looked at, whatever the angle and
## the height, on level ground and on cliffs. Where a ridge stands in the way the click lands on the ridge, which is not an error.
func test_click_at_the_centre_hits_the_point_looked_at() -> bool:
	var worst := 0.0
	var count := 0
	var tried := 0
	var spots: Array[Vector3] = []
	for i: int in 12:
		spots.append(_random_ground())
	for i: int in 6:
		spots.append(_steep_ground(0.5))
	for spot: Vector3 in spots:
		for pitch: float in [10.0, 20.0, 35.0, 55.0, 75.0, 85.0]:
			for distance: float in [8.0, 30.0, 120.0, 220.0]:
				var yaw := _rng.randf_range(-PI, PI)
				var camera := _camera_looking_at(spot, yaw, pitch, distance)
				var pose := camera.pose()
				camera.queue_free()
				tried += 1
				var pick := MapPicker.pick(pose, _settings.fov, WINDOW, WINDOW * 0.5, _terrain, [], _space, _settings)
				if not pick.has_point:
					check(false, "a click at the centre finds the ground (pitch %.0f, distance %.0f, at %s)" % [pitch, distance, spot])
					continue
				var seen := _physics_ray_hit(pose.origin, TacticalProjection.ray_direction(pose, _settings.fov, WINDOW, WINDOW * 0.5))
				if not seen.is_empty() and (seen["position"] as Vector3).distance_to(spot) > 0.5:
					continue # a ridge hides the point looked at: the click is on the ridge (compared with the physics ray in the next test)
				if not _is_stable(pose, WINDOW * 0.5):
					continue
				count += 1
				var gap := pick.point.distance_to(spot)
				if gap > CLICK_TOLERANCE:
					print("DEBUG centre gap %.3f m: spot %s pitch %.0f dist %.0f pick %s" % [gap, spot, pitch, distance, pick.point])
				worst = maxf(worst, gap)
	print("tactical click at the centre: %d of %d well defined, worst %.2f mm" % [count, tried, worst * 1000.0])
	check(count > 250, "a lot of angles and heights tried (%d of %d well defined)" % [count, tried])
	check(worst < CLICK_TOLERANCE, "the click lands within %.0f cm of the point looked at (worst %.2f cm)" % [CLICK_TOLERANCE * 100.0, worst * 100.0])
	return true


## Off centre and grazing: the result lies on the physics surface (an independent reference), within the tolerance.
func test_click_off_centre_agrees_with_the_physics_ray() -> bool:
	var worst := 0.0
	var count := 0
	var tried := 0
	for i: int in 60:
		var spot := _random_ground() if i % 4 != 0 else _steep_ground(0.6)
		var pitch := [10.0, 14.0, 25.0, 50.0, 80.0][i % 5] as float
		var camera := _camera_looking_at(spot, _rng.randf_range(-PI, PI), pitch, [10.0, 25.0, 60.0, 150.0][i % 4] as float)
		var pose := camera.pose()
		camera.queue_free()
		for k: int in 8:
			var screen := Vector2(_rng.randf_range(2.0, WINDOW.x - 2.0), _rng.randf_range(2.0, WINDOW.y - 2.0))
			tried += 1
			if not _is_stable(pose, screen):
				continue
			var pick := MapPicker.pick(pose, _settings.fov, WINDOW, screen, _terrain, [], _space, _settings)
			var hit := _physics_ray_hit(pose.origin, TacticalProjection.ray_direction(pose, _settings.fov, WINDOW, screen))
			if not pick.has_point:
				check(false, "the march finds the ground the physics ray finds (pitch %.0f, %s)" % [pitch, screen])
				continue
			count += 1
			var gap := pick.point.distance_to(hit["position"] as Vector3)
			if gap > CLICK_TOLERANCE:
				print("DEBUG off-centre gap %.3f m: pitch %.0f spot %s screen %s pick %s physics %s" % [gap, pitch, spot, screen, pick.point, hit["position"]])
			worst = maxf(worst, gap)
	print("tactical click off centre: %d of %d well defined, worst %.2f mm" % [count, tried, worst * 1000.0])
	check(count > 250, "many off-centre clicks compared (%d of %d well defined)" % [count, tried])
	check(worst < CLICK_TOLERANCE, "within %.0f cm of the physics surface (worst %.2f cm)" % [CLICK_TOLERANCE * 100.0, worst * 100.0])
	return true


func test_grazing_rays_find_the_hill_in_front() -> bool:
	# From eye height, a ray a few degrees under the horizon towards a hill must hit the hill where the physics ray does.
	var worst := 0.0
	var count := 0
	var tried := 0
	for i: int in 60:
		var spot := _random_ground()
		var angle := _rng.randf_range(-PI, PI)
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var origin := spot + Vector3.UP * 1.8
		for slope_degrees: float in [-1.5, -3.0, -6.0]:
			var ray := (direction + Vector3.UP * tan(deg_to_rad(-slope_degrees) * -1.0)).normalized()
			var reference := _physics_ray_hit(origin, ray)
			tried += 1
			if reference.is_empty():
				continue # out of the map
			# Stable: the rays a hair to each side meet the ground in the same place.
			var side := ray.cross(Vector3.UP).normalized() * 0.0005
			var near_a := _physics_ray_hit(origin, (ray + side).normalized())
			var near_b := _physics_ray_hit(origin, (ray - side).normalized())
			if near_a.is_empty() or near_b.is_empty() or (near_a["position"] as Vector3).distance_to(reference["position"]) > 0.5 \
					or (near_b["position"] as Vector3).distance_to(reference["position"]) > 0.5:
				continue
			var hit := TerrainSurface.raycast(_terrain, origin, ray, 2500.0, _settings.terrain_slope_limit, _settings.march_max_step)
			if hit == null:
				check(false, "a grazing ray (%.1f deg) finds the ground the physics ray finds at %.0f m" % [slope_degrees, origin.distance_to(reference["position"])])
				continue
			count += 1
			worst = maxf(worst, hit.point.distance_to(reference["position"] as Vector3))
	print("tactical grazing rays: %d of %d well defined, worst %.2f mm" % [count, tried, worst * 1000.0])
	check(count > 40, "grazing rays compared (%d of %d well defined)" % [count, tried])
	check(worst < CLICK_TOLERANCE, "grazing hits within %.0f cm of the physics surface (worst %.2f cm)" % [CLICK_TOLERANCE * 100.0, worst * 100.0])
	return true


## The far jumps of the ray cast must never step over a ridge: rays from far away and from a few metres up, aimed at the steepest
## places of the map, found by their triangles (the bound on the slope is what is tested here).
func test_rays_at_steep_relief_from_afar() -> bool:
	var worst := 0.0
	var count := 0
	var tried := 0
	for i: int in 60:
		var target := _steep_ground(0.45) # a triangle steeper than 63 degrees
		if target == Vector3.ZERO:
			continue
		# Not under a rock: the colliders of the scenery sit on the ground and hide it from the physics engine's rays.
		var down := _physics_ray_hit(target + Vector3.UP * 20.0, Vector3.DOWN)
		if down.is_empty() or absf((down["position"] as Vector3).y - target.y) > 0.001:
			continue
		for distance: float in [25.0, 60.0, 140.0, 260.0]:
			for height: float in [2.0, 9.0, 40.0, 90.0]:
				var angle := _rng.randf_range(-PI, PI)
				var origin := target + Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
				var ground := TerrainSurface.height_at(_terrain, origin.x, origin.z)
				if is_nan(ground):
					continue
				origin.y = maxf(ground, target.y) + height
				var ray := (target + Vector3.UP * 0.3 - origin).normalized()
				tried += 1
				var reference := _physics_ray_hit(origin, ray)
				if reference.is_empty():
					continue
				var side := ray.cross(Vector3.UP).normalized() * 0.0005
				var near_a := _physics_ray_hit(origin, (ray + side).normalized())
				var near_b := _physics_ray_hit(origin, (ray - side).normalized())
				if near_a.is_empty() or near_b.is_empty() or (near_a["position"] as Vector3).distance_to(reference["position"]) > 0.5 \
						or (near_b["position"] as Vector3).distance_to(reference["position"]) > 0.5:
					continue
				var hit := TerrainSurface.raycast(_terrain, origin, ray, 2500.0, _settings.terrain_slope_limit, _settings.march_max_step)
				if hit == null:
					check(false, "a ray at a steep place from %.0f m finds the ground the physics ray finds" % distance)
					continue
				count += 1
				var error := hit.point.distance_to(reference["position"] as Vector3)
				worst = maxf(worst, error)
	print("tactical steep relief rays: %d of %d well defined, worst %.2f mm" % [count, tried, worst * 1000.0])
	check(count > 80, "rays at steep relief compared (%d of %d well defined)" % [count, tried])
	check(worst < CLICK_TOLERANCE, "within %.0f cm of the physics surface (worst %.2f cm)" % [CLICK_TOLERANCE * 100.0, worst * 100.0])
	return true


## The ray is clipped to the box of the terrain: from outside it starts at the edge, and a ray that leaves the map or never comes
## in is not walked at all.
func test_rays_clipped_to_the_map_box() -> bool:
	var box := TerrainSurface.bounds(_terrain)
	var matched := 0
	var rim := 0
	var worst := 0.0
	for i: int in 80:
		# From outside the map, over the edge, towards a point inside, from a few metres up to well above the hills.
		var inside := _random_ground()
		var down := _physics_ray_hit(inside + Vector3.UP * 20.0, Vector3.DOWN) # not under a rock (see the steep relief test)
		if down.is_empty() or absf((down["position"] as Vector3).y - inside.y) > 0.001:
			continue
		var angle := _rng.randf_range(-PI, PI)
		var side := Vector3(cos(angle), 0.0, sin(angle))
		var origin := inside + side * 700.0
		origin.y = inside.y + _rng.randf_range(6.0, 120.0)
		var ray := (inside + Vector3.UP * 0.4 - origin).normalized()
		var reference := _physics_ray_hit(origin, ray)
		if reference.is_empty():
			continue
		var hit := TerrainSurface.raycast(_terrain, origin, ray, 2500.0, _settings.terrain_slope_limit, _settings.march_max_step)
		if hit == null:
			check(false, "a ray that comes in over the edge meets the ground the physics ray meets")
			continue
		var on_the_rim := hit.point.x > box.end.x - 1.5 or hit.point.x < box.position.x + 1.5 or hit.point.z > box.end.y - 1.5 or hit.point.z < box.position.y + 1.5
		if on_the_rim:
			# The ray came in through the side of the map, under the ground at the edge: the physics engine has no wall there and lets
			# it through; here it hits where it goes in, under the ground of the rim (as a ray that starts under the ground does).
			rim += 1
			var rim_ground := TerrainSurface.height_at(_terrain, hit.point.x, hit.point.z) # nan on the last row: its cells have no far corner
			check(is_nan(rim_ground) or hit.point.y <= rim_ground + 0.001, "a ray entering through the side is stopped under the ground of the rim (%s, ground %s)" % [hit.point, rim_ground])
			continue
		matched += 1
		worst = maxf(worst, hit.point.distance_to(reference["position"] as Vector3))
	print("tactical rays from outside the map: %d matched, %d on the rim, worst %.2f mm" % [matched, rim, worst * 1000.0])
	check(matched > 10 and worst < CLICK_TOLERANCE, "rays from outside land within 5 cm of the physics surface (%d, worst %.2f mm)" % [matched, worst * 1000.0])
	# Leaving the map, grazing or slightly up, from just inside the edge: nothing.
	var edge := Vector3(box.end.x - 3.0, 0.0, 0.0)
	edge.y = TerrainSurface.height_at(_terrain, edge.x, edge.z) + 2.5
	check(TerrainSurface.raycast(_terrain, edge, Vector3(1.0, -0.01, 0.0).normalized(), 2500.0) == null, "a grazing ray that leaves the map hits nothing")
	check(TerrainSurface.raycast(_terrain, edge, Vector3(1.0, 0.05, 0.3).normalized(), 2500.0) == null, "nor one going up and out")
	check(TerrainSurface.raycast(_terrain, Vector3(box.end.x + 50.0, edge.y + 40.0, 0.0), Vector3(1.0, -0.2, 0.0).normalized(), 2500.0) == null, "nor one that starts outside and goes away")
	# Parallel to an edge and outside: it never comes in.
	check(TerrainSurface.raycast(_terrain, Vector3(box.end.x + 10.0, 60.0, 0.0), Vector3(0.0, -0.1, 1.0).normalized(), 2500.0) == null, "a ray along the outside of the map hits nothing")
	# The ray that is inside the box for only a stretch at the end of its length.
	var towards := TerrainSurface.raycast(_terrain, Vector3(box.end.x + 100.0, edge.y + 30.0, 10.0), Vector3(-1.0, -0.3, 0.0).normalized(), 2500.0)
	check(towards != null and towards.distance > 100.0, "a ray from outside going in finds the ground behind the edge (%s)" % [towards.point if towards else null])
	return true


func test_rays_that_hit_nothing() -> bool:
	var spot := _random_ground()
	var up := TerrainSurface.raycast(_terrain, spot + Vector3.UP * 10.0, Vector3(0.3, 0.2, 0.1), 2500.0)
	check(up == null, "a ray that goes up from above the ground hits nothing")
	var away := TerrainSurface.raycast(_terrain, Vector3(4000.0, 200.0, 0.0), Vector3(1.0, -0.2, 0.0), 2500.0)
	check(away == null, "a ray that leaves the map hits nothing")
	var under := TerrainSurface.raycast(_terrain, spot - Vector3.UP * 3.0, Vector3.DOWN, 100.0)
	check(under != null and under.distance == 0.0, "a ray that starts under the ground hits at its start")
	var down := TerrainSurface.raycast(_terrain, spot + Vector3.UP * 50.0, Vector3.DOWN, 100.0)
	check(down != null and down.point.distance_to(spot) < 0.001, "straight down: the point under it, to a millimetre (%s)" % [down.point if down else null])
	check(down != null and down.normal.y > 0.0, "with the normal of the ground")
	return true


func test_camera_projection_agrees_with_camera3d() -> bool:
	# The maths of TacticalProjection is the one of a Camera3D (so a click and the picture agree).
	var viewport := tree.root
	var size := viewport.get_visible_rect().size
	var camera := Camera3D.new()
	camera.fov = _settings.fov
	tree.root.add_child(camera)
	camera.make_current()
	camera.global_transform = Transform3D(Basis.from_euler(Vector3(-0.8, 0.5, 0.0)), Vector3(10.0, 60.0, -20.0))
	await tree.process_frame
	var worst_angle := 0.0
	var worst_pixels := 0.0
	for i: int in 30:
		var screen := Vector2(_rng.randf_range(0.0, size.x), _rng.randf_range(0.0, size.y))
		var mine := TacticalProjection.ray_direction(camera.global_transform, _settings.fov, size, screen)
		worst_angle = maxf(worst_angle, mine.angle_to(camera.project_ray_normal(screen)))
		var world := camera.global_position + camera.project_ray_normal(screen) * _rng.randf_range(5.0, 90.0)
		var projected := TacticalProjection.project(camera.global_transform, _settings.fov, size, world)
		worst_pixels = maxf(worst_pixels, Vector2(projected.x, projected.y).distance_to(camera.unproject_position(world)))
	camera.queue_free()
	check(worst_angle < 1e-5, "ray directions agree with Camera3D (%s rad)" % worst_angle)
	check(worst_pixels < 0.01, "projected positions agree with Camera3D (%.4f px)" % worst_pixels)
	return true


# --- The camera ---------------------------------------------------------------------------------------------------------------

## Every pose of the sweep must be above the ground under the camera, as the physics engine sees it, by the clearance.
func test_camera_never_goes_under_the_terrain() -> bool:
	var camera := TacticalCamera.new()
	camera.settings = _settings
	camera.terrain = _terrain
	tree.root.add_child(camera)
	var worst_margin := INF
	var poses := 0
	var spots: Array[Vector3] = []
	for i: int in 14:
		spots.append(_random_ground())
	for i: int in 6:
		spots.append(_steep_ground(0.4))
	for spot: Vector3 in spots:
		for yaw_step: int in 8:
			for pitch: float in [_settings.pitch_min_degrees, 20.0, 45.0, _settings.pitch_max_degrees]:
				for distance: float in [_settings.distance_min, 20.0, 80.0, _settings.distance_max]:
					camera.place(spot, float(yaw_step) * TAU / 8.0, deg_to_rad(pitch), distance)
					var position := camera.pose().origin
					var ground := _physics_height(position.x, position.z, position.y)
					if is_nan(ground):
						ground = TerrainSurface.height_at(_terrain, position.x, position.z)
					poses += 1
					if not is_nan(ground):
						worst_margin = minf(worst_margin, position.y - ground)
	camera.queue_free()
	check(poses > 2000, "a sweep of %d poses" % poses)
	check(worst_margin >= _settings.ground_clearance - 0.01, "never nearer the ground than the clearance %.1f m (worst %.3f m)" % [_settings.ground_clearance, worst_margin])
	return true


## The same while the camera moves: panned at full speed with the boost over cliffs and valleys, zoomed in and out, tilted.
func test_camera_stays_above_the_ground_while_moving() -> bool:
	var camera := TacticalCamera.new()
	camera.settings = _settings
	camera.terrain = _terrain
	tree.root.add_child(camera)
	var worst_margin := INF
	var frames := 0
	var start := _steep_ground(0.5)
	for run: int in 4:
		camera.place(start, float(run) * 1.3, deg_to_rad(_settings.pitch_min_degrees + 4.0 * run), _settings.distance_min + 10.0 * run)
		var input := TacticalCameraInput.new()
		input.boost = true
		for frame: int in 600:
			# Walk in a direction that changes, in and out and up and down.
			input.pan = Vector2.from_angle(float(frame) * 0.02 + float(run)).normalized()
			input.tilt = sin(float(frame) * 0.05)
			input.zoom_axis = sin(float(frame) * 0.031 + float(run))
			input.rotate = cos(float(frame) * 0.017)
			camera.step(input, 1.0 / 60.0)
			var position := camera.pose().origin
			var ground := _physics_height(position.x, position.z, position.y)
			if not is_nan(ground):
				worst_margin = minf(worst_margin, position.y - ground)
			frames += 1
	camera.queue_free()
	check(frames == 2400, "frames moved (%d)" % frames)
	check(worst_margin >= _settings.ground_clearance - 0.01, "above the ground by the clearance on every frame (worst %.3f m)" % worst_margin)
	return true


## A wall between the look point and the camera pulls the camera in front of it; the wall is never crossed.
func test_camera_does_not_cross_the_scenery() -> bool:
	var spot := _random_ground()
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40.0, 40.0, 1.0)
	shape.shape = box
	wall.add_child(shape)
	tree.root.add_child(wall)
	# The wall stands 15 m behind the look point, on the side the camera is at (yaw 0: the camera is on +Z).
	wall.global_position = spot + Vector3(0.0, 10.0, 15.0)
	await tree.physics_frame
	await tree.physics_frame
	var camera := TacticalCamera.new()
	camera.settings = _settings
	camera.terrain = _terrain
	tree.root.add_child(camera)
	camera.place(spot, 0.0, deg_to_rad(30.0), 60.0)
	var position := camera.pose().origin
	check(position.z < wall.global_position.z - 0.5 * 1.0, "the camera is in front of the wall (z %.2f, wall at %.2f)" % [position.z, wall.global_position.z])
	check(position.distance_to(spot) < 40.0, "the arm was shortened (%.1f m instead of 60)" % position.distance_to(spot))
	# Without the wall the arm is as long as asked, and it grows back at the limited speed.
	wall.queue_free()
	await tree.physics_frame
	await tree.physics_frame
	var before := camera.pose().origin.distance_to(spot)
	camera.step(TacticalCameraInput.new(), 1.0 / 60.0)
	var after := camera.pose().origin.distance_to(spot)
	check(after > before and after - before < 1.0, "the arm grows back gradually (%.3f m in one frame)" % (after - before))
	for i: int in 120:
		camera.step(TacticalCameraInput.new(), 1.0 / 60.0)
	check(camera.pose().origin.distance_to(spot) > 55.0, "and reaches its length again")
	camera.queue_free()
	return true


func test_camera_stays_inside_the_terrain() -> bool:
	var camera := TacticalCamera.new()
	camera.settings = _settings
	camera.terrain = _terrain
	tree.root.add_child(camera)
	camera.place(Vector3(0.0, 0.0, 0.0), 0.0, deg_to_rad(50.0), 40.0)
	var input := TacticalCameraInput.new()
	input.pan = Vector2(1.0, 1.0)
	input.boost = true
	for i: int in 3000:
		camera.step(input, 1.0 / 60.0)
	var bounds := TerrainSurface.bounds(_terrain)
	check(bounds.grow(-_settings.terrain_margin + 0.01).has_point(Vector2(camera.focus.x, camera.focus.z)), "the look point cannot leave the terrain (%s in %s)" % [camera.focus, bounds])
	camera.queue_free()
	return true


## The far jumps of the ray cast rest on a bound of the slope of the ground (`terrain_slope_limit`): a steeper map would make
## it step over a ridge. Every triangle of battle_01 is read, and the bound must stay above the steepest.
func test_the_slope_bound_covers_the_whole_map() -> bool:
	var bounds := TerrainSurface.bounds(_terrain)
	var steepest := 0.0
	var x := bounds.position.x
	while x < bounds.end.x - 1.0:
		var z := bounds.position.y
		while z < bounds.end.y - 1.0:
			var h00 := TerrainSurface.height_at(_terrain, x, z)
			var h10 := TerrainSurface.height_at(_terrain, x + 1.0, z)
			var h01 := TerrainSurface.height_at(_terrain, x, z + 1.0)
			var h11 := TerrainSurface.height_at(_terrain, x + 1.0, z + 1.0)
			if not (is_nan(h00) or is_nan(h10) or is_nan(h01) or is_nan(h11)):
				# The two triangles of the cell, diagonal (x, z) to (x + 1, z + 1): gradient of each plane.
				steepest = maxf(steepest, Vector2(h10 - h00, h11 - h10).length())
				steepest = maxf(steepest, Vector2(h11 - h01, h01 - h00).length())
			z += 1.0
		x += 1.0
	print("tactical terrain: steepest triangle of battle_01 = %.2f (bound %.2f)" % [steepest, _settings.terrain_slope_limit])
	check(steepest > 0.5, "the scan found the relief (%.2f)" % steepest)
	check(steepest <= _settings.terrain_slope_limit, "the bound %.2f covers the steepest triangle %.2f" % [_settings.terrain_slope_limit, steepest])
	return true


## A synthetic terrain: a low plain, a ramp of 60 m over 10 m (slope 6, just under the bound of 6.5) and a high plain. Rays from far
## away and from high up, which only the far jumps can get to the ramp from: the bound on the slope is what keeps them from
## stepping over it (a bound that is too low lets the ray jump past the ramp).
func test_the_slope_bound_keeps_far_jumps_from_crossing_a_ramp() -> bool:
	var terrain := Terrain3D.new()
	tree.root.add_child(terrain)
	var camera := Camera3D.new()
	tree.root.add_child(camera)
	terrain.set_camera(camera)
	await tree.physics_frame
	var image := Image.create_empty(512, 512, false, Image.FORMAT_RF)
	for z: int in 512:
		for x: int in 512:
			image.set_pixel(x, z, Color(clampf(float(x - 256) * 6.0, 0.0, 60.0), 0.0, 0.0, 1.0))
	var images: Array[Image] = [image, null, null]
	terrain.data.import_images(images, Vector3(-256.0, 0.0, -256.0), 0.0, 1.0)
	await tree.physics_frame
	check_eq(TerrainSurface.height_at(terrain, 5.0, 5.5), 30.0, "(control) the ramp is where the image put it")
	var bound := _settings.terrain_slope_limit
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var worst := 0.0
	var wrong_with_a_low_bound := 0
	var count := 0
	for i: int in 60:
		var origin := Vector3(-rng.randf_range(100.0, 400.0), rng.randf_range(20.0, 100.0), rng.randf_range(-100.0, 100.0))
		var target := Vector3(rng.randf_range(0.0, 10.0), 0.0, origin.z + rng.randf_range(-3.0, 3.0))
		target.y = target.x * 6.0 + rng.randf_range(-0.5, 0.5)
		var ray := (target - origin).normalized()
		# The analytic first hit: the ray comes from the low plain, over the ramp (y = 6 x) or on to the high plain (y = 60).
		var best := INF
		var low := -origin.y / ray.y if ray.y < 0.0 else INF
		if low >= 0.0 and origin.x + ray.x * low <= 0.0:
			best = minf(best, low)
		var ramp_t := (6.0 * origin.x - origin.y) / (ray.y - 6.0 * ray.x)
		var ramp_x := origin.x + ray.x * ramp_t
		if ramp_t >= 0.0 and ramp_x >= 0.0 and ramp_x <= 10.0:
			best = minf(best, ramp_t)
		var high := (60.0 - origin.y) / ray.y if ray.y < 0.0 else INF
		if high >= 0.0 and origin.x + ray.x * high >= 10.0:
			best = minf(best, high)
		if best == INF:
			continue
		count += 1
		var hit := TerrainSurface.raycast(terrain, origin, ray, 2500.0, bound, _settings.march_max_step)
		if hit == null:
			check(false, "the ray from %s finds the ramp" % origin)
			continue
		worst = maxf(worst, hit.point.distance_to(origin + ray * best))
		var careless := TerrainSurface.raycast(terrain, origin, ray, 2500.0, 0.3, _settings.march_max_step)
		if careless == null or careless.point.distance_to(origin + ray * best) > 0.05:
			wrong_with_a_low_bound += 1
	print("tactical ramp rays: %d, worst %.2f mm, %d wrong with a bound of 0.3" % [count, worst * 1000.0, wrong_with_a_low_bound])
	check(count > 40, "rays at the ramp compared (%d)" % count)
	check(worst < 0.001, "with the bound of the settings every ray lands on the ramp's surface (worst %.3f mm)" % (worst * 1000.0))
	check(wrong_with_a_low_bound > 5, "with a bound far under the ramp's slope the far jumps step over it (%d of %d wrong): the bound is what keeps them from it" % [wrong_with_a_low_bound, count])
	terrain.queue_free()
	camera.queue_free()
	await tree.process_frame
	return true
