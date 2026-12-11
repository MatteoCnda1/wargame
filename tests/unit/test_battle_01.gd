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
	for region: Terrain3DRegion in _terrain.data.get_regions_active():
		for mesh_id: int in region.instances:
			var cells: Dictionary = region.instances[mesh_id]
			for cell: Vector2i in cells:
				total += (cells[cell][0] as Array).size()
	check(total > 800, "trees scattered over the map (%d)" % total)
	var colliders := (_map.get_node("TreeCollision") as TreeColliders).data
	check_eq(colliders.size(), total, "one trunk collider per tree")
	# Tree bases are set into the ground, never floating.
	var floating := 0.0
	var buried := 0.0
	# NaN fails every comparison, so count invalid trunks explicitly: one NaN
	# body hides its neighbours from Jolt's ray casts.
	var invalid := 0
	for k in colliders.size():
		var t := colliders.trunks[k]
		var d := t.y - _terrain.data.get_height(Vector3(t.x, 0, t.z))
		if not (is_finite(d) and is_finite(t.w) and is_finite(colliders.heights[k])):
			invalid += 1
			continue
		floating = maxf(floating, d)
		buried = maxf(buried, -d)
	check_eq(invalid, 0, "every trunk is finite and stands on terrain")
	check(floating < 0.05, "no tree floats (worst %.2f m above ground)" % floating)
	check(buried < 1.5, "trees not sunk too deep (worst %.2f m)" % buried)
	return true


func test_tree_trunks_block() -> bool:
	var colliders := (_map.get_node("TreeCollision") as TreeColliders).data
	var hits := 0
	var tried := 0
	for k in range(0, colliders.size(), 97):
		var t := colliders.trunks[k]
		var at := Vector3(t.x, t.y + 1.2, t.z)
		var hit := _raycast(at + Vector3(4, 0, 0), at, 2)
		tried += 1
		if not hit.is_empty() and hit.collider is TreeColliders:
			hits += 1
	check(tried > 5 and hits == tried, "a ray toward a trunk stops on it (%d / %d)" % [hits, tried])
	return true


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
