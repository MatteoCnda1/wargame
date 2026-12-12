extends TestSuite
## Checks the generated battle_01 map: terrain data, river, ford, caves and collisions.

const MAP_SCENE := "res://maps/battle_01/battle_01.tscn"
const LAYOUT := "res://maps/battle_01/battle_01_layout.tres"

var _map: Node3D
var _terrain: Terrain3D
var _layout: MapLayout


func before_all() -> void:
	_layout = load(LAYOUT)
	_map = (load(MAP_SCENE) as PackedScene).instantiate()
	tree.root.add_child(_map)
	_terrain = _map.get_node("Terrain3D")
	# Let Terrain3D load its regions and build the collision shapes.
	for i in 10:
		await tree.physics_frame


func after_all() -> void:
	_map.queue_free()
	await tree.process_frame


func test_terrain_loaded() -> bool:
	check_eq(_terrain.data.get_region_count(), 16, "16 regions of 256 m")
	check_eq(_terrain.collision_mode, Terrain3DCollision.FULL_GAME, "full collision for bots everywhere")
	var h := _terrain.data.get_height(Vector3(0, 0, 80))
	check(h > 14.0 and h < 30.0, "central plain height %.1f" % h)
	return true


func test_river_is_deep_and_ford_is_shallow() -> bool:
	var river := _layout.river
	var deep_point := Vector3(330, 0, -230)
	var bed := _terrain.data.get_height(deep_point)
	check(river.water_level - bed > 1.2, "river deep enough to block (%.2f m)" % (river.water_level - bed))
	var ford := river.fords[0].position
	var ford_bed := _terrain.data.get_height(Vector3(ford.x, 0, ford.y))
	var depth := river.water_level - ford_bed
	check(depth > 0.1 and depth < 0.7, "ford is wadeable (%.2f m)" % depth)
	return true


func test_ground_collision() -> bool:
	var hit := _raycast(Vector3(0, 200, 80), Vector3(0, -50, 80))
	var h := _terrain.data.get_height(Vector3(0, 0, 80))
	check(not hit.is_empty() and absf(hit.position.y - h) < 0.5, "ray hits the terrain at its height")
	return true


## Walks a ray through the cave from outside the entrance: the terrain hole must
## not block it, and the cave walls must exist (a ray sideways hits them).
func test_cave_entrance_is_open() -> bool:
	var cave := _layout.caves[0]
	var p0 := cave.points[0]
	var p1 := cave.points[1]
	var floor_y := _cave_floor_y(0)
	var forward := Vector3(p1.x - p0.x, 0, p1.z - p0.z).normalized()
	var start := Vector3(p0.x, floor_y + 1.6, p0.z) - forward * 6.0
	var hit := _raycast(start, start + forward * 16.0)
	check(hit.is_empty(), "nothing blocks the cave entrance (hit at %s)" % [hit.get("position", "-")])
	var inside := Vector3(p0.x, floor_y + 1.6, p0.z) + forward * 8.0
	var right := Vector3(-forward.z, 0, forward.x)
	var wall := _raycast(inside, inside + right * 10.0)
	check(not wall.is_empty(), "cave wall collision exists")
	var ground := _raycast(inside, inside + Vector3.DOWN * 5.0)
	check(not ground.is_empty() and absf(ground.position.y - floor_y) < 1.0, "cave floor under the entrance")
	return true


## Rules of the low vegetation: small objects that must sit on the ground, with
## the pivot baked into the mesh (see tools/extract_low_vegetation.gd).
const LOW_VEGETATION_RULES: Array[String] = ["ferns", "shrubs", "dead_branches", "stumps"]
## Rules whose instances lie on the ground and are checked against the terrain.
const GROUND_LEVEL_RULES: Array[String] = ["dead_branches", "stumps"]


## The rule that scatters each scene, by scene file.
func _rule_by_scene() -> Dictionary[String, ScatterRule]:
	var result: Dictionary[String, ScatterRule] = {}
	for rule: ScatterRule in _layout.vegetation:
		for scene: PackedScene in rule.scenes:
			result[scene.resource_path] = rule
	return result


## Every instance stored in the regions, as (rule, world position). Terrain3D keeps
## the transforms relative to their region, so the region origin is added.
func _placed_instances() -> Array[Dictionary]:
	var rules := _rule_by_scene()
	var result: Array[Dictionary] = []
	for region: Terrain3DRegion in _terrain.data.get_regions_active():
		var origin := Vector3(region.location.x, 0.0, region.location.y) * float(_terrain.region_size) * _terrain.vertex_spacing
		for mesh_id: int in region.instances:
			var mesh_asset := _terrain.assets.get_mesh_asset(mesh_id) as Terrain3DMeshAsset
			if mesh_asset == null or mesh_asset.scene_file == null:
				continue
			var rule: ScatterRule = rules.get(mesh_asset.scene_file.resource_path)
			var cells: Dictionary = region.instances[mesh_id]
			for cell: Vector2i in cells:
				for transform: Transform3D in cells[cell][0]:
					result.append({"rule": rule, "position": transform.origin + origin})
	return result


func test_vegetation_instanced() -> bool:
	check(_terrain.assets.get_mesh_count() >= 8, "one mesh asset per variant (%d)" % _terrain.assets.get_mesh_count())
	# Terrain3DMeshAsset.get_instance_count() is only maintained in the editor:
	# count the instances stored in the regions.
	var instances := _placed_instances()
	var expected_colliders := 0
	var unknown := 0
	for instance in instances:
		var rule: ScatterRule = instance.rule
		if rule == null:
			unknown += 1
		elif rule.collision:
			expected_colliders += 1
	check_eq(unknown, 0, "every instance comes from a rule of the layout")
	check(instances.size() > 800, "vegetation scattered over the map (%d)" % instances.size())
	var colliders := (_map.get_node("TreeCollision") as TreeColliders).data
	check_eq(colliders.size(), expected_colliders,
		"one collider per instance of a rule with collision (%d / %d)" % [colliders.size(), expected_colliders])
	# Tree bases are set into the ground, never floating. The reference is the
	# terrain collision (a ray on layer "world"), not Terrain3D's get_height(),
	# which reads the pixel without interpolation.
	var floating := 0.0
	var buried := 0.0
	# NaN fails every comparison, so count invalid trunks explicitly: one NaN
	# body hides its neighbours from Jolt's ray casts.
	var invalid := 0
	for k in colliders.size():
		var t := colliders.trunks[k]
		if not (is_finite(t.x) and is_finite(t.y) and is_finite(t.z) and is_finite(t.w) and is_finite(colliders.heights[k])):
			invalid += 1
			continue
		var hit := _raycast(Vector3(t.x, t.y + 30.0, t.z), Vector3(t.x, t.y - 30.0, t.z), 1)
		if hit.is_empty():
			invalid += 1
			continue
		var d: float = t.y - (hit.position as Vector3).y
		floating = maxf(floating, d)
		buried = maxf(buried, -d)
	check_eq(invalid, 0, "every trunk is finite and stands on the terrain collision")
	check(floating < 0.05, "no tree floats (worst %.2f m above ground)" % floating)
	check(buried < 1.5, "trees and rocks not sunk too deep (worst %.2f m)" % buried)
	return true


## Stumps and dead branches lie on the ground: checks the placed instances (so the
## world position computed from the region data too) against the terrain collision.
func test_ground_level_vegetation() -> bool:
	var checked := 0
	var missed := 0
	var worst := 0.0
	var worst_sink := 0.0
	var worst_flat_sink := 0.0
	for instance in _placed_instances():
		var rule: ScatterRule = instance.rule
		if rule == null or not (rule.rule_name in GROUND_LEVEL_RULES):
			continue
		var position: Vector3 = instance.position
		var hit := _raycast(position + Vector3.UP * 30.0, position + Vector3.DOWN * 30.0, 1)
		if hit.is_empty():
			missed += 1
			continue
		checked += 1
		var error := position.y - (hit.position as Vector3).y
		worst = maxf(worst, error)
		worst_sink = maxf(worst_sink, -error - rule.sink)
		if rule.footprint_scale <= 0.0:
			worst_flat_sink = maxf(worst_flat_sink, -error - rule.sink)
	check(checked > 0, "stumps and dead branches placed (%d)" % checked)
	check_eq(missed, 0, "no stump or branch without terrain under it")
	check(worst < 0.1, "stumps and branches do not float (worst %.2f m above ground)" % worst)
	check(worst_sink < 0.3, "stumps and branches are not buried (worst %.2f m below their sink)" % worst_sink)
	# Branches are 15 cm high: a few centimeters more and they disappear.
	check(worst_flat_sink < 0.03, "flat-lying branches rest on the ground (worst %.2f m below their sink)" % worst_flat_sink)
	return true


## Terrain3D draws a LOD mesh at the instance origin and ignores the transform of
## its node: low vegetation must carry its pivot and rotation in the vertices.
func test_low_vegetation_pivot_baked() -> bool:
	for rule: ScatterRule in _layout.vegetation:
		if not (rule.rule_name in LOW_VEGETATION_RULES):
			continue
		for scene: PackedScene in rule.scenes:
			var root := scene.instantiate()
			var label := scene.resource_path.get_file().get_basename()
			for child in root.get_children():
				check((child as Node3D).transform.is_equal_approx(Transform3D.IDENTITY), "%s: %s keeps the identity transform" % [label, child.name])
			var box := (root.get_child(0) as MeshInstance3D).mesh.get_aabb()
			check(absf(box.position.y) < 0.01, "%s: lowest point on the ground (%.3f m)" % [label, box.position.y])
			check(absf(box.get_center().x) < 0.1 and absf(box.get_center().z) < 0.1, "%s: centered above its origin" % label)
			if rule.rule_name == "dead_branches":
				check(box.size.y <= maxf(box.size.x, box.size.z), "%s lies on the ground (%.2f m high, %.2f m long)" % [label, box.size.y, maxf(box.size.x, box.size.z)])
			root.free()
	return true


func test_tree_trunks_block() -> bool:
	var colliders := (_map.get_node("TreeCollision") as TreeColliders).data
	var hits := 0
	var tried := 0
	for k in range(0, colliders.size(), 97):
		var t := colliders.trunks[k]
		# Aimed at the middle of the collider as built (rocks and stumps are low).
		var height := TreeColliders.collider_height(colliders.heights[k], colliders.minimum_heights[k])
		var at := Vector3(t.x, t.y + height * 0.5, t.z)
		var hit := _raycast(at + Vector3(4, 0, 0), at, 2)
		tried += 1
		if not hit.is_empty() and hit.collider is TreeColliders:
			hits += 1
	check(tried > 5 and hits == tried, "a ray toward a trunk stops on it (%d / %d)" % [hits, tried])
	return true


## A stump collider is as tall as the stump, not as a tree: a ray just above it
## passes, one at mid-height stops.
func test_stump_colliders_match_their_height() -> bool:
	var colliders := (_map.get_node("TreeCollision") as TreeColliders).data
	var stumps := 0
	var blocked_low := 0
	var passed_over := 0
	for k in colliders.size():
		if colliders.minimum_heights[k] >= 1.0:
			continue
		var t := colliders.trunks[k]
		var height := TreeColliders.collider_height(colliders.heights[k], colliders.minimum_heights[k])
		stumps += 1
		var low := Vector3(t.x, t.y + height * 0.5, t.z)
		var low_hit := _raycast(low + Vector3(4, 0, 0), low, 2)
		if not low_hit.is_empty() and low_hit.collider is TreeColliders:
			blocked_low += 1
		var high := Vector3(t.x, t.y + height + 0.25, t.z)
		if _raycast(high + Vector3(4, 0, 0), high, 2).is_empty():
			passed_over += 1
	check(stumps > 0, "stump colliders exist (%d)" % stumps)
	check_eq(blocked_low, stumps, "a ray at mid-height stops on every stump")
	check_eq(passed_over, stumps, "a ray 0.25 m above every stump passes over it")
	return true


func test_collision_shapes_finite() -> bool:
	# A single NaN point gives its body NaN bounds in Jolt's broad phase, which
	# hides the neighbouring bodies from ray casts without any error.
	var shapes := 0
	var bad := 0
	for node in _map.find_children("*", "CollisionShape3D", true, false):
		var shape := (node as CollisionShape3D).shape
		var points := PackedVector3Array()
		if shape is ConcavePolygonShape3D:
			points = (shape as ConcavePolygonShape3D).get_faces()
		elif shape is ConvexPolygonShape3D:
			points = (shape as ConvexPolygonShape3D).points
		shapes += 1
		for q in points:
			if not (is_finite(q.x) and is_finite(q.y) and is_finite(q.z)):
				bad += 1
				break
	check(shapes > 20, "cave and rock collision shapes found (%d)" % shapes)
	check_eq(bad, 0, "no collision shape has a NaN or infinite point")
	return true


func test_navigation_chunks() -> bool:
	var chunks := _map.get_node("Navigation").get_children()
	check_eq(chunks.size(), 256, "one navigation region per 64 m chunk")
	# Godot reports "edge errors" when an edge is shared by more than two
	# polygons (overlaps left by Recast); the baker removes them.
	var broken := 0
	for region: NavigationRegion3D in chunks:
		var navmesh := region.navigation_mesh
		var cell := Vector3(navmesh.cell_size, navmesh.cell_height, navmesh.cell_size)
		var vertices := navmesh.vertices
		var edges := {}
		for i in navmesh.get_polygon_count():
			var polygon := navmesh.get_polygon(i)
			for j in polygon.size():
				var a := Vector3i((vertices[polygon[j]] / cell).floor())
				var b := Vector3i((vertices[polygon[(j + 1) % polygon.size()]] / cell).floor())
				var key := str([a, b]) if str(a) < str(b) else str([b, a])
				edges[key] = edges.get(key, 0) + 1
		for count: int in edges.values():
			if count > 2:
				broken += 1
	check_eq(broken, 0, "no navigation edge shared by more than two polygons")
	return true


func test_path_across_map() -> bool:
	await _wait_navigation()
	var path := _path(Vector2(-420, 30), Vector2(430, 0))
	check(_reaches(path, Vector2(430, 0)), "a path goes from the west edge to the east edge")
	var length := _length(path)
	check(length < 851.0 * 1.3, "the path is not a long detour (%.0f m for 851 m)" % length)
	return true


func test_river_crossed_at_ford() -> bool:
	await _wait_navigation()
	# Both points are north of the ford, on either side of the river: deep
	# water is not navigable, so the path goes down to the ford and back.
	var path := _path(Vector2(200, -300), Vector2(450, -300))
	check(_reaches(path, Vector2(450, -300)), "the river can be crossed")
	var ford: Vector2 = _layout.river.fords[0].position
	var nearest := INF
	for q in path:
		nearest = minf(nearest, Vector2(q.x, q.z).distance_to(ford))
	check(nearest < 20.0, "the crossing is at the ford (%.0f m from it)" % nearest)
	return true


func test_path_through_caves() -> bool:
	await _wait_navigation()
	# Through the ridge cave, from one mouth to the other.
	var path := _path(Vector2(-118, -230), Vector2(-45, -395))
	check(_reaches(path, Vector2(-45, -395)), "a path joins both mouths of the ridge cave")
	check(_underground(path) > 10, "it goes through the tunnel (%d points underground)" % _underground(path))
	# Into the dead-end grotto.
	path = _path(Vector2(-298, -262), Vector2(-312, -310), 20.8)
	check(_reaches(path, Vector2(-312, -310)), "a path leads to the back of the west grotto")
	check(_underground(path) > 5, "the grotto floor is navigable (%d points underground)" % _underground(path))
	return true


## The three styled openings, as [cave, end].
const ENTRANCES: Array[Array] = [[0, 0], [0, 1], [1, 0]]
## Heights at which the free width is probed: ankles, belt, head.
const PROBE_HEIGHTS: Array[float] = [0.3, 1.0, 1.9]
## Smallest free width of a soldier column, in meters, and of the navigation
## mesh across an opening (the agents keep their radius off the walls and need
## 1.75 m of headroom, which the arch of the tunnel only gives in its middle).
const MIN_FREE_WIDTH := 3.0
const MIN_NAVIGATION_WIDTH := 2.5
## The earthwork around an opening may add at most this much ground, in cubic
## meters and as a rise: the openings are cut into the hill, not built on it.
const MAX_FILL := 150.0
const MAX_RISE := 1.0
const CAPSULE_RADIUS := 0.35
const CAPSULE_HEIGHT := 1.8
const WALK_SPEED := 3.0


## The three styled openings: a soldier column fits through (3 m of free floor
## width at ankle, belt and head height), the middle stays free of collision,
## the opening lies at the foot of a wall higher than the tunnel, and the
## earthwork around it is a cut, not a fill.
func test_cave_entrances_walkable_and_walled() -> bool:
	for entry in ENTRANCES:
		var tag := "cave %d end %d" % [entry[0], entry[1]]
		var m := _mouth(entry[0], entry[1])
		var mouth: Vector3 = m.position
		var out: Vector3 = m.out
		var right := Vector3(-out.z, 0.0, out.x)
		# Free width from the mouth in to the first rings, at three heights.
		# A ray that hits nothing is a failure, not a wide passage. The first
		# meter inside is skipped: the rock skin of the mouth has no collider
		# of its own, a ray lying in the seam between the tunnel and the
		# terrain can slip through; the capsule walk covers that zone.
		for u: float in [1.0, -1.0, -3.0, -6.0]:
			for height: float in PROBE_HEIGHTS:
				var c := mouth + out * u + Vector3.UP * height
				var hit_l := _raycast(c, c - right * 12.0)
				var hit_r := _raycast(c, c + right * 12.0)
				var seen := not hit_l.is_empty() and not hit_r.is_empty()
				var width := (hit_l.position as Vector3).distance_to(hit_r.position) if seen else 0.0
				check(seen and width >= MIN_FREE_WIDTH, "%s: %.1f m free at u=%.0f, %.1f m high%s" % [tag, width, u, height, "" if seen else " (a ray hit nothing)"])
		# The middle line is free from 8 m outside to 8 m inside.
		var from := mouth + out * 8.0 + Vector3.UP * 1.6
		var line := _raycast(from, from - out * 16.0)
		check(line.is_empty(), "%s: nothing blocks the middle line (hit at %s)" % [tag, line.get("position", "-")])
		# The opening is set into a wall that stands well above its top.
		var top: float = m.top
		var wall := _terrain.data.get_height(mouth - out * 4.0) - mouth.y
		check(wall >= top + 3.0, "%s: the hill stands %.1f m above the floor 4 m inside (opening %.1f m)" % [tag, wall, top])
		# Earthwork measured at build time: no fill.
		var holder: Node = m.holder
		check(float(holder.get_meta(&"fill")) <= MAX_FILL, "%s: %.0f m3 of ground added" % [tag, holder.get_meta(&"fill")])
		check(float(holder.get_meta(&"max_rise")) <= MAX_RISE, "%s: the ground rises by %.2f m at most" % [tag, holder.get_meta(&"max_rise")])
	return true


## A capsule (0.35 m radius, 1.8 m high) walks at 3 m/s through each threshold on
## lanes 0.45 m apart, in both directions: it must neither fall under the map nor
## stop on the way.
func test_capsule_walks_through_thresholds() -> bool:
	for entry in ENTRANCES:
		var m := _mouth(entry[0], entry[1])
		var mouth: Vector3 = m.position
		var out: Vector3 = m.out
		var right := Vector3(-out.z, 0.0, out.x)
		var lane_limit: float = float(m.half_width) - 0.8
		for into in [true, false]:
			var tag := "cave %d end %d, %s" % [entry[0], entry[1], "in" if into else "out"]
			var from_u := 6.0 if into else -3.0
			var to_u := -3.0 if into else 6.0
			var heading := (-out if into else out) * WALK_SPEED
			var bodies: Array[CharacterBody3D] = []
			var lanes: Array[float] = []
			var x := -lane_limit
			while x <= lane_limit + 0.001:
				var at := mouth + out * from_u + right * x
				var ground := _raycast(at + Vector3.UP * 3.0, at + Vector3.DOWN * 4.0)
				if ground.is_empty():
					check(false, "%s: no ground under the start of lane %.2f" % [tag, x])
					x += 0.45
					continue
				var body := CharacterBody3D.new()
				var shape := CollisionShape3D.new()
				var capsule := CapsuleShape3D.new()
				capsule.radius = CAPSULE_RADIUS
				capsule.height = CAPSULE_HEIGHT
				shape.shape = capsule
				body.add_child(shape)
				# Only the world blocks it, not the other lanes.
				body.collision_layer = 0
				body.collision_mask = 1
				body.floor_snap_length = 0.4
				body.floor_max_angle = deg_to_rad(45.0)
				tree.root.add_child(body)
				body.global_position = (ground.position as Vector3) + Vector3.UP * (CAPSULE_HEIGHT * 0.5 + 0.05)
				bodies.append(body)
				lanes.append(x)
				x += 0.45
			var lowest: Array[float] = []
			lowest.resize(bodies.size())
			lowest.fill(INF)
			var steps := int(ceil((absf(to_u - from_u) / WALK_SPEED) * Engine.physics_ticks_per_second)) + 20
			for step in steps:
				await tree.physics_frame
				for k in bodies.size():
					var body := bodies[k]
					body.velocity = Vector3(heading.x, body.velocity.y - 20.0 / Engine.physics_ticks_per_second, heading.z)
					body.move_and_slide()
					lowest[k] = minf(lowest[k], body.global_position.y)
			var fallen := 0
			var stuck := 0
			for k in bodies.size():
				var body := bodies[k]
				var progress := absf((body.global_position - (mouth + out * from_u + right * lanes[k])).dot(out))
				if lowest[k] < mouth.y - 1.5:
					fallen += 1
				elif progress < absf(to_u - from_u) - 1.0:
					stuck += 1
					print("  stuck: %s lane %.2f after %.1f m of %.1f" % [tag, lanes[k], progress, absf(to_u - from_u)])
				body.queue_free()
			check_eq(fallen, 0, "%s: no lane falls under the map (%d lanes)" % [tag, bodies.size()])
			check_eq(stuck, 0, "%s: no lane stops on the way" % tag)
	return true


## Through the ridge cave starting from outside the notches, in both directions.
func test_path_through_ridge_entrances() -> bool:
	await _wait_navigation()
	var a := _mouth(0, 0)
	var b := _mouth(0, 1)
	var from := Vector2(a.position.x + a.out.x * 12.0, a.position.z + a.out.z * 12.0)
	var to := Vector2(b.position.x + b.out.x * 12.0, b.position.z + b.out.z * 12.0)
	var path := _path(from, to)
	check(_reaches(path, to), "a path joins the two notches of the ridge cave")
	check(_underground(path) > 10, "it goes through the tunnel (%d points underground)" % _underground(path))
	var back := _path(to, from)
	check(_reaches(back, from), "and back")
	var g := _mouth(1, 0)
	var grotto_from := Vector2(g.position.x + g.out.x * 12.0, g.position.z + g.out.z * 12.0)
	var inside := Vector2(g.position.x - g.out.x * 12.0, g.position.z - g.out.z * 12.0)
	var in_path := _path(grotto_from, inside, g.position.y)
	check(_reaches(in_path, inside), "the west grotto is reachable from its notch")
	return true


## Width of the navigation mesh across each opening: the agents need room to
## pass two abreast (a branch of the old design lost half of it at the threshold).
func test_navigation_width_at_thresholds() -> bool:
	await _wait_navigation()
	var nav_map := _map.get_world_3d().navigation_map
	for entry in ENTRANCES:
		var m := _mouth(entry[0], entry[1])
		var mouth: Vector3 = m.position
		var out: Vector3 = m.out
		var right := Vector3(-out.z, 0.0, out.x)
		var needed := MIN_NAVIGATION_WIDTH
		for u: float in [3.0, 1.0, 0.0, -1.0, -3.0]:
			var width := _navigation_width(nav_map, mouth + out * u, right, float(m.half_width) + 3.0)
			check(width >= needed, "cave %d end %d: %.2f m of navigation mesh at u=%.0f (at least %.2f m)" % [entry[0], entry[1], width, u, needed])
	return true


## Width of the walkable run of navigation mesh containing the center of a
## lateral line, probed every 0.25 m.
func _navigation_width(nav_map: RID, center: Vector3, right: Vector3, reach: float) -> float:
	var walkable := func(x: float) -> bool:
		var p: Vector3 = center + right * x
		var ground := _raycast(p + Vector3.UP * 3.0, p + Vector3.DOWN * 4.0)
		if ground.is_empty():
			return false
		var on_ground: Vector3 = ground.position
		var closest := NavigationServer3D.map_get_closest_point(nav_map, on_ground)
		return Vector2(closest.x - on_ground.x, closest.z - on_ground.z).length() < 0.2 and absf(closest.y - on_ground.y) < 0.6
	if not walkable.call(0.0):
		return 0.0
	var left := 0.0
	while left > -reach and walkable.call(left - 0.25):
		left -= 0.25
	var rite := 0.0
	while rite < reach and walkable.call(rite + 0.25):
		rite += 0.25
	return rite - left


## Floor point, outward direction, half width and top of the opening `end` of a
## cave, read from the metadata of the entrance node built with the map.
func _mouth(cave_index: int, end: int) -> Dictionary:
	var holder := _map.get_node("Caves/Cave%d/Entrance%d" % [cave_index, end])
	return {
		"position": holder.get_meta(&"mouth") as Vector3,
		"out": holder.get_meta(&"out") as Vector3,
		"half_width": holder.get_meta(&"half_width"),
		"top": holder.get_meta(&"top"),
		"holder": holder,
	}


func test_trunks_cut_from_navigation() -> bool:
	await _wait_navigation()
	var nav_map := _map.get_world_3d().navigation_map
	var colliders := (_map.get_node("TreeCollision") as TreeColliders).data
	var inside := 0
	for k in colliders.size():
		var t := colliders.trunks[k]
		var closest := NavigationServer3D.map_get_closest_point(nav_map, Vector3(t.x, t.y + 0.3, t.z))
		# Vertices are rounded to the 0.5 m cells: allow a quarter of a meter.
		if Vector2(closest.x - t.x, closest.z - t.z).length() < t.w - 0.25:
			inside += 1
	check_eq(inside, 0, "no walkable navigation inside a trunk")
	return true


## Waits until the navigation map has merged the chunk regions (asynchronous,
## about 1.5 s for this map).
func _wait_navigation() -> void:
	var nav_map := _map.get_world_3d().navigation_map
	var probe := Vector3(0, _terrain.data.get_height(Vector3(0, 0, 0)), 0)
	for i in 1200:
		if NavigationServer3D.map_get_iteration_id(nav_map) > 0 \
				and NavigationServer3D.map_get_closest_point(nav_map, probe).distance_to(probe) < 2.0:
			return
		await tree.physics_frame


## Path between two ground points, searched without a polygon limit (the
## default stops after 4096 polygons, about 300 m on this map).
func _path(from: Vector2, to: Vector2, to_height := NAN) -> PackedVector3Array:
	var nav_map := _map.get_world_3d().navigation_map
	var start := Vector3(from.x, _terrain.data.get_height(Vector3(from.x, 0, from.y)), from.y)
	var target := Vector3(to.x, to_height if is_finite(to_height) else _terrain.data.get_height(Vector3(to.x, 0, to.y)), to.y)
	var params := NavigationPathQueryParameters3D.new()
	params.map = nav_map
	params.start_position = NavigationServer3D.map_get_closest_point(nav_map, start)
	params.target_position = NavigationServer3D.map_get_closest_point(nav_map, target)
	params.path_search_max_polygons = 0
	var result := NavigationPathQueryResult3D.new()
	NavigationServer3D.query_path(params, result)
	return result.path


func _reaches(path: PackedVector3Array, target: Vector2) -> bool:
	return path.size() > 1 and Vector2(path[-1].x, path[-1].z).distance_to(target) < 3.0


func _length(path: PackedVector3Array) -> float:
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i].distance_to(path[i - 1])
	return length


## Path points well below the terrain surface, i.e. inside a cave.
func _underground(path: PackedVector3Array) -> int:
	var count := 0
	for q in path:
		if q.y < _terrain.data.get_height(Vector3(q.x, 0, q.z)) - 3.0:
			count += 1
	return count


func _cave_floor_y(cave_index: int) -> float:
	return _cave_floor_y_at(cave_index, _layout.caves[cave_index].points[0])


func _cave_floor_y_at(cave_index: int, p0: Vector3) -> float:
	var mesh: Mesh = (_map.get_node("Caves/Cave%d" % cave_index) as MeshInstance3D).mesh
	var floor_arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = floor_arrays[Mesh.ARRAY_VERTEX]
	var best := INF
	var y := 0.0
	for v in vertices:
		var d := Vector2(v.x - p0.x, v.z - p0.z).length_squared()
		if d < best:
			best = d
			y = v.y
	return y


func _raycast(from: Vector3, to: Vector3, mask: int = 0xFFFFFFFF) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, mask)
	return _map.get_world_3d().direct_space_state.intersect_ray(query)
