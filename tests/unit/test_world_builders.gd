extends TestSuite
## Unit checks of the procedural world builders on small synthetic inputs.


func test_path_field_distances() -> bool:
	var field := PathField.new(PackedVector2Array([Vector2(-20, 0), Vector2(20, 0)]), 64, Vector2(-32, -32), 10.0, 1.0)
	var i := field.index_of(Vector2(0, 5))
	check(absf(field.distance[i] - 5.0) < 0.01, "distance to a straight line")
	check(field.lateral[i] > 0.0, "south of an eastward line is the right side (positive)")
	check(absf(field.along[i] - 20.0) < 0.5, "distance along the line")
	check(field.distance[field.index_of(Vector2(0, -20))] == INF, "out of reach stays INF")
	return true


func test_cave_mesh_faces_inward() -> bool:
	var cave := MapCave.new()
	cave.points = PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, -20), Vector3(0, 0, -40)])
	cave.widths = PackedFloat32Array([6, 6, 6])
	cave.heights = PackedFloat32Array([4, 4, 4])
	var path := CavePath.new(cave, 10.0, 128, Vector2(-64, -64), 8.0)
	var mesh := CaveMeshBuilder.new(1).build(path)
	check_eq(mesh.get_surface_count(), 2, "floor and arch surfaces")
	var floor_up := _average_normal_y(mesh, 0, func(v: Vector3) -> bool: return true)
	check(floor_up > 0.8, "floor normals point up (%.2f)" % floor_up)
	var ceiling := _average_normal_y(mesh, 1, func(v: Vector3) -> bool: return v.y > 10.0 + 3.5)
	check(ceiling < -0.5, "ceiling normals point down (%.2f)" % ceiling)
	return true


## The shape of a styled opening on a synthetic hillside: wide enough to walk
## through, irregular (no mirror symmetry) and, for the timbered style, a frame
## that leaves 3 m between the posts and a lintel above head height.
func test_cave_entrance_styles() -> bool:
	var cave := MapCave.new()
	cave.points = PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, -20), Vector3(0, 0, -40)])
	cave.widths = PackedFloat32Array([7, 7, 7])
	cave.heights = PackedFloat32Array([4.5, 4.5, 4.5])
	var path := CavePath.new(cave, 10.0, 128, Vector2(-64, -64), 8.0)
	var ground := func(p: Vector2) -> float: return 10.0 + maxf(-p.y, 0.0) * 0.5
	for style_path: String in ["res://game/data/caves/natural_cleft.tres", "res://game/data/caves/timbered.tres"]:
		var style := load(style_path) as CaveStyle
		var e := CaveEntrance.new(path, 0, style, 5, ground)
		var tag := style_path.get_file()
		var floor_width := absf(e.profile[0].x - e.profile[e.profile.size() - 1].x)
		check(floor_width >= 3.0, "%s: at least 3 m of floor at the opening (%.1f)" % [tag, floor_width])
		check(e.contains(0.0, 1.0) and e.contains(0.0, 2.5), "%s: the middle of the opening is open" % tag)
		check(not e.contains(0.0, e.top_height() + 0.5), "%s: nothing open above the lintel" % tag)
		var asymmetry := 0.0
		for k in 5:
			var x := e.half_width * (0.2 + 0.15 * k)
			asymmetry = maxf(asymmetry, absf(e.top_at(x) - e.top_at(-x)))
		check(asymmetry > 0.03, "%s: the lintel is uneven (%.2f m)" % [tag, asymmetry])
		# A perfect half-ellipse of the same size would have this height at 0.7 hw.
		var ellipse := e.height * sqrt(1.0 - 0.49)
		check(absf(e.top_at(e.half_width * 0.7) - ellipse) > 0.05 or absf(e.top_at(-e.half_width * 0.7) - ellipse) > 0.05, "%s: not a half-ellipse" % tag)
		if style.kind == CaveStyle.Kind.TIMBERED:
			var frame := CaveTimber.new(e, 3)
			check(frame.post_x * 2.0 - style.timber_post >= 3.0, "timbered: 3 m between the posts (%.1f)" % (frame.post_x * 2.0 - style.timber_post))
			check(frame.clear_height >= 2.5, "timbered: the lintel is above head height (%.1f)" % frame.clear_height)
			check_eq(frame.posts.size(), 2, "timbered: two posts collide")
	return true


func test_tree_lods() -> bool:
	var species: TreeSpecies = load("res://game/data/vegetation/oak.tres")
	var gen := TreeGenerator.new(species, 7)
	gen.generate()
	var tris: Array[int] = []
	for lod in 3:
		var mesh := gen.build_mesh(lod)
		var count := 0
		for s in mesh.get_surface_count():
			count += mesh.surface_get_array_index_len(s) / 3
		tris.append(count)
	check(tris[0] > tris[1] and tris[1] > tris[2], "triangle count decreases with LOD %s" % [tris])
	check(tris[0] < 20000, "LOD0 under 20k triangles (%d)" % tris[0])
	check(gen.height >= species.height_min and gen.height <= species.height_max, "height in range")
	var again := TreeGenerator.new(species, 7)
	again.generate()
	check_eq(_mesh_hash(again.build_mesh(0)), _mesh_hash(gen.build_mesh(0)), "same seed, same tree (vertex for vertex)")
	# Bark normals point away from the trunk axis.
	var arrays := gen.build_mesh(0).surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var trunk := gen.limbs[0]
	var outward := 0
	for k in 40:
		var axis := trunk.points[3]
		var radial := Vector3(vertices[k].x - axis.x, 0.0, vertices[k].z - axis.z)
		if radial.dot(normals[k]) > 0.0:
			outward += 1
	check(outward >= 36, "trunk normals face outward (%d/40)" % outward)
	return true


func _average_normal_y(mesh: Mesh, surface: int, keep: Callable) -> float:
	var arrays := mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var sum := 0.0
	var count := 0
	for k in vertices.size():
		if keep.call(vertices[k]):
			sum += normals[k].y
			count += 1
	return sum / maxi(count, 1)


## A slope next to a flat: water must cut the slope, leave the flat alone,
## and give the same result for the same seed.
func test_erosion_cuts_slopes() -> bool:
	const SIZE := 96
	var grid := PackedFloat32Array()
	grid.resize(SIZE * SIZE)
	for y in SIZE:
		for x in SIZE:
			# Left half: a 30 degree slope (cells of 2 m) with gentle waves so
			# that the water gathers. Right half: flat.
			var slope := maxf(48.0 - x, 0.0) * 2.0 * tan(deg_to_rad(30.0))
			grid[y * SIZE + x] = 10.0 + slope + sin(y * 0.4) * 0.3
	var settings: ErosionSettings = load("res://game/data/terrain/erosion_temperate.tres").duplicate()
	settings.droplets_per_cell = 1.0
	var first := TerrainErosion.new(settings, SIZE, grid.duplicate())
	first.run(42)
	var second := TerrainErosion.new(settings, SIZE, grid.duplicate())
	second.run(42)
	check_eq(hash(second.heights), hash(first.heights), "same seed, same erosion")
	var cut_slope := 0.0
	var cut_flat := 0.0
	var bad := 0
	for y in range(8, SIZE - 8):
		for x in range(8, SIZE - 8):
			var i := y * SIZE + x
			if not is_finite(first.heights[i]):
				bad += 1
				continue
			var change := absf(first.heights[i] - grid[i])
			if x < 40:
				cut_slope += change
			elif x > 60:
				cut_flat += change
	check_eq(bad, 0, "every eroded height is finite")
	check(cut_slope > 0.0, "the slope is eroded")
	check(cut_slope > cut_flat * 5.0, "the slope changes far more than the flat (%.1f vs %.1f)" % [cut_slope, cut_flat])
	return true


func test_small_layout_builds_finite_and_deterministic() -> bool:
	var layout := _small_layout()
	var first := TerrainBuilder.new(layout)
	first.build()
	check(first.errors.is_empty(), "no build error %s" % [first.errors])
	var bad := 0
	for h in first.heights:
		if not is_finite(h):
			bad += 1
	check_eq(bad, 0, "every height is finite, even with a one-sided ridge")
	var second := TerrainBuilder.new(layout)
	second.build()
	check_eq(hash(second.heights), hash(first.heights), "same layout, same heights")
	var scatter := VegetationScatter.new(first)
	scatter.scatter(layout.vegetation)
	var again := VegetationScatter.new(second)
	again.scatter(layout.vegetation)
	check(scatter.colliders.size() > 0, "trees placed on the small map (%d)" % scatter.colliders.size())
	check_eq(hash(again.colliders.trunks), hash(scatter.colliders.trunks), "same layout, same trees")
	var off_map := 0
	for t in scatter.colliders.trunks:
		if not (is_finite(t.y) and t.x >= -128.0 and t.z >= -128.0 and t.x <= 127.0 and t.z <= 127.0):
			off_map += 1
	check_eq(off_map, 0, "every trunk is finite and on the map")
	return true


## 256 m map with every kind of shape, including a ridge whose right side has
## no width (used to divide 0 by 0).
func _small_layout() -> MapLayout:
	var layout := MapLayout.new()
	layout.map_name = "test_small"
	layout.size = 256
	layout.region_size = 64
	layout.border_width = 20.0
	layout.nav_margin = 10.0
	layout.movement = load("res://game/data/navigation/infantry_movement.tres")
	var ridge := MapRidge.new()
	ridge.points = PackedVector2Array([Vector2(-80, -60), Vector2(80, -60)])
	ridge.height = 25.0
	ridge.right_width = 0.0
	ridge.left_width = 40.0
	ridge.end_taper = 20.0
	layout.ridges = [ridge]
	var hill := MapHill.new()
	hill.center = Vector2(60, 60)
	hill.radius = 40.0
	layout.hills = [hill]
	var river := MapRiver.new()
	river.points = PackedVector2Array([Vector2(-20, -128), Vector2(0, 0), Vector2(-10, 128)])
	river.valley_width = 20.0
	var ford := MapFord.new()
	ford.position = Vector2(0, 0)
	river.fords = [ford]
	layout.river = river
	var road := MapPath.new()
	road.points = PackedVector2Array([Vector2(-128, 10), Vector2(128, -5)])
	layout.roads = [road]
	var cave := MapCave.new()
	cave.points = PackedVector3Array([Vector3(-40, 0, -45), Vector3(-40, 1, -75)])
	cave.widths = PackedFloat32Array([5, 5])
	cave.heights = PackedFloat32Array([4, 4])
	cave.open_end = false
	layout.caves = [cave]
	var forest := MapZone.new()
	forest.center = Vector2(-60, 60)
	forest.radius = 40.0
	layout.forests = [forest]
	layout.vegetation = [load("res://game/data/vegetation/scatter/oak_trees.tres") as ScatterRule]
	var erosion: ErosionSettings = load("res://game/data/terrain/erosion_temperate.tres").duplicate()
	erosion.droplets_per_cell = 0.3
	layout.erosion = erosion
	return layout


func _mesh_hash(mesh: ArrayMesh) -> int:
	var h := 0
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		h = hash([h, arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX]])
	return h
