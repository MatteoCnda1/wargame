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


func test_vegetation_instanced() -> bool:
	var assets := _terrain.assets
	check(assets.get_mesh_count() >= 8, "one mesh asset per tree variant (%d)" % assets.get_mesh_count())
	# Terrain3DMeshAsset.get_instance_count() is only maintained in the editor:
	# count the instances stored in the regions.
	var total := 0
	var collision_names: Array[String] = []
	for rule: ScatterRule in _layout.vegetation:
		if not rule.collision:
			continue
		for scene: PackedScene in rule.scenes:
			collision_names.append(scene.resource_path.get_file().get_basename())
	var expected_colliders := 0
	for region: Terrain3DRegion in _terrain.data.get_regions_active():
		for mesh_id: int in region.instances:
			var cells: Dictionary = region.instances[mesh_id]
			var mesh_asset := assets.get_mesh_asset(mesh_id) as Terrain3DMeshAsset
			for cell: Vector2i in cells:
				var count := (cells[cell][0] as Array).size()
				total += count
				if mesh_asset != null and String(mesh_asset.name) in collision_names:
					expected_colliders += count
	check(total > 800, "vegetation scattered over the map (%d)" % total)
	var colliders := (_map.get_node("TreeCollision") as TreeColliders).data
	check_eq(colliders.size(), expected_colliders,
		"colliders match exactly the collision-enabled vegetation (%d / %d)" % [colliders.size(), expected_colliders])
	for rule: ScatterRule in _layout.vegetation:
		if rule.rule_name in ["ferns", "shrubs", "dead_branches"]:
			check(not rule.collision, "%s does not block soldiers" % rule.rule_name)
		elif rule.rule_name == "stumps":
			check(rule.collision, "stumps block soldiers")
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
	var low_vegetation := 0
	var low_vegetation_ground_error := 0.0
	for region: Terrain3DRegion in _terrain.data.get_regions_active():
		var region_origin := Vector2(region.get("location")) * float(region.region_size)
		for mesh_id: int in region.instances:
			var mesh_asset := _terrain.assets.get_mesh_asset(mesh_id) as Terrain3DMeshAsset
			if mesh_asset == null or not (String(mesh_asset.name).begins_with("tree_stump_01_") or String(mesh_asset.name).begins_with("dry_branches_medium_01_") or String(mesh_asset.name).begins_with("dead_quiver_branch_01_")):
				continue
			for cell: Vector2i in region.instances[mesh_id]:
				var transforms: Array = region.instances[mesh_id][cell][0]
				for transform: Transform3D in transforms:
					var base := transform.origin
					var x := region_origin.x + base.x
					var z := region_origin.y + base.z
					var hit := _raycast(Vector3(x, base.y + 30.0, z), Vector3(x, base.y - 30.0, z), 1)
					if hit.is_empty():
						continue
					var error := absf(base.y - (hit.position as Vector3).y)
					low_vegetation_ground_error = maxf(low_vegetation_ground_error, error)
					low_vegetation += 1
	check_eq(low_vegetation, 72, "every stump and branch instance can be checked against terrain")
	check(low_vegetation_ground_error < 0.5, "stumps and branches sit at ground level (worst %.2f m)" % low_vegetation_ground_error)
	return true


func test_tree_trunks_block() -> bool:
	var colliders := (_map.get_node("TreeCollision") as TreeColliders).data
	var hits := 0
	var tried := 0
	for k in range(0, colliders.size(), 97):
		var t := colliders.trunks[k]
		# Rocks can be lower than a trunk at chest height.
		var at := Vector3(t.x, t.y + minf(1.2, colliders.heights[k] * 0.5), t.z)
		var hit := _raycast(at + Vector3(4, 0, 0), at, 2)
		tried += 1
		if not hit.is_empty() and hit.collider is TreeColliders:
			hits += 1
	check(tried > 5 and hits == tried, "a ray toward a trunk stops on it (%d / %d)" % [hits, tried])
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
	var mesh: Mesh = (_map.get_node("Caves/Cave%d" % cave_index) as MeshInstance3D).mesh
	var floor_arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = floor_arrays[Mesh.ARRAY_VERTEX]
	var p0 := _layout.caves[cave_index].points[0]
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
