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
	check_eq(again.cards.size(), gen.cards.size(), "same seed, same tree")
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
