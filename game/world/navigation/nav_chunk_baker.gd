# The clean-up of baked polygons (_clean) is adapted from Terrain3D's navmesh
# baker (addons/terrain_3d/menu/baker.gd), Copyright © 2023-2026 Cory Petkovsek,
# Roope Palmroos, and Contributors, MIT license. Changes: vertices rounded to
# the nearest cell instead of down, one pass on a chunk without the editor.
class_name NavChunkBaker
extends RefCounted
## Bakes the navigation mesh of a map in square chunks that join edge to edge.
## A chunk can be baked again on its own later (trenches, fortifications)
## without touching its neighbours.
##
## Sources: the Terrain3D surface where its navigation bit is set, extra meshes
## (cave floors and walls, rocks) and tree trunks as projected obstructions.

## Copied for each chunk: agent size, cell size and border.
var template: NavigationMesh
var chunk_size: float
var terrain: Terrain3D
## Vertical extent of the baking box.
var height_range := Vector2(-100.0, 400.0)

## Extra geometry as world space triangles, read once from the meshes.
var _faces: Array[PackedVector3Array] = []
var _face_bounds: Array[AABB] = []
var _trunks: TreeColliderSet


func _init(navmesh_template: NavigationMesh, chunk: float, map_terrain: Terrain3D) -> void:
	template = navmesh_template
	chunk_size = chunk
	terrain = map_terrain


func add_mesh(mesh: Mesh, transform: Transform3D) -> void:
	var faces := mesh.get_faces()
	for i in faces.size():
		faces[i] = transform * faces[i]
	_faces.append(faces)
	_face_bounds.append(transform * mesh.get_aabb())


## Extra geometry already in world space (a flat list of triangle vertices).
func add_faces(faces: PackedVector3Array) -> void:
	_faces.append(faces)
	var box := AABB(faces[0], Vector3.ZERO)
	for p in faces:
		box = box.expand(p)
	_face_bounds.append(box)


func set_trunks(trunks: TreeColliderSet) -> void:
	_trunks = trunks


## Chunk keys covering a square map centered on the origin.
func chunk_keys(half_size: float) -> Array[Vector2i]:
	var keys: Array[Vector2i] = []
	var first := floori(-half_size / chunk_size)
	var last := ceili(half_size / chunk_size) - 1
	for z in range(first, last + 1):
		for x in range(first, last + 1):
			keys.append(Vector2i(x, z))
	return keys


## Bakes one chunk; null when nothing walkable lies in it.
func bake_chunk(key: Vector2i) -> NavigationMesh:
	var navmesh := template.duplicate() as NavigationMesh
	var border := navmesh.border_size
	# The baking box includes a border of the neighbouring chunks: Recast cuts
	# it away again, so that the chunk edges are not eroded by the agent radius
	# and line up with the neighbours.
	var bounds := AABB(
		Vector3(key.x * chunk_size - border, height_range.x, key.y * chunk_size - border),
		Vector3(chunk_size + border * 2.0, height_range.y - height_range.x, chunk_size + border * 2.0))
	navmesh.filter_baking_aabb = bounds

	var source := NavigationMeshSourceGeometryData3D.new()
	var faces := terrain.generate_nav_mesh_source_geometry(bounds, true)
	if not faces.is_empty():
		source.add_faces(faces, Transform3D.IDENTITY)
	for k in _faces.size():
		if _face_bounds[k].intersects(bounds):
			source.add_faces(_faces[k], Transform3D.IDENTITY)
	if not source.has_data():
		return null
	_add_trunks(source, bounds)

	NavigationServer3D.bake_from_source_geometry_data(navmesh, source)
	navmesh.filter_baking_aabb = AABB()
	_clean(navmesh)
	if navmesh.get_polygon_count() == 0:
		return null
	return navmesh


## Trunks cut a hole of their radius, widened by the agent radius.
func _add_trunks(source: NavigationMeshSourceGeometryData3D, bounds: AABB) -> void:
	if _trunks == null:
		return
	var area := Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z)
	for k in _trunks.size():
		var t := _trunks.trunks[k]
		if not area.has_point(Vector2(t.x, t.z)):
			continue
		# Half a cell wider than the trunk: Recast marks the cells whose center
		# is inside, and a thin trunk could miss every center.
		var radius := t.w + template.cell_size * 0.5
		var outline := PackedVector3Array()
		for i in 8:
			var a := TAU * i / 8.0
			outline.append(Vector3(t.x + cos(a) * radius, 0.0, t.z + sin(a) * radius))
		# From below the base (the trunk is set into sloping ground) to above
		# the agent height.
		source.add_projected_obstruction(outline, t.y - 1.0, maxf(_trunks.heights[k], template.agent_height) + 1.0, false)


## Rounds the vertices to the cell grid, so that neighbouring chunks share
## exactly the same edge vertices and the navigation map joins them, then
## removes what the rounding and Recast leave broken (Godot issue #85548):
## repeated vertices, polygons reduced to a line, and overlapping polygons, seen
## as edges shared by three polygons or more.
func _clean(navmesh: NavigationMesh) -> void:
	var cell := Vector3(navmesh.cell_size, navmesh.cell_height, navmesh.cell_size)
	var vertices := navmesh.vertices
	for i in vertices.size():
		vertices[i] = (vertices[i] / cell).round() * cell

	var polygons: Array[PackedInt32Array] = []
	for i in navmesh.get_polygon_count():
		var kept := PackedInt32Array()
		var seen := PackedVector3Array()
		for index in navmesh.get_polygon(i):
			if not seen.has(vertices[index]):
				seen.append(vertices[index])
				kept.append(index)
		if kept.size() >= 3:
			polygons.append(kept)

	var removed := PackedByteArray()
	removed.resize(polygons.size())
	# A polygon with two overlapping edges or more is the extra one.
	var overlaps := PackedInt32Array()
	overlaps.resize(polygons.size())
	for users: PackedInt32Array in _edge_users(polygons, removed, vertices, cell).values():
		if users.size() > 2:
			for q in users:
				overlaps[q] += 1
	for q in polygons.size():
		if overlaps[q] >= 2:
			removed[q] = 1
	# Edges still shared by three polygons or more: the smallest one goes.
	for pass_index in 8:
		var crowded := false
		for users: PackedInt32Array in _edge_users(polygons, removed, vertices, cell).values():
			if users.size() <= 2:
				continue
			crowded = true
			var smallest := users[0]
			for q in users:
				if _area(polygons[q], vertices) < _area(polygons[smallest], vertices):
					smallest = q
			removed[smallest] = 1
		if not crowded:
			break
	navmesh.clear_polygons()
	navmesh.vertices = vertices
	for q in polygons.size():
		if removed[q] == 0:
			navmesh.add_polygon(polygons[q])


## Polygons using each edge, keyed by the edge's two rounded vertices.
func _edge_users(polygons: Array[PackedInt32Array], removed: PackedByteArray, vertices: PackedVector3Array, cell: Vector3) -> Dictionary[String, PackedInt32Array]:
	var edges: Dictionary[String, PackedInt32Array] = {}
	for q in polygons.size():
		if removed[q] != 0:
			continue
		var polygon := polygons[q]
		for j in polygon.size():
			var a := Vector3i((vertices[polygon[j]] / cell).round())
			var b := Vector3i((vertices[polygon[(j + 1) % polygon.size()]] / cell).round())
			var key := str([a, b]) if str(a) < str(b) else str([b, a])
			var users: PackedInt32Array = edges.get(key, PackedInt32Array())
			users.append(q)
			edges[key] = users
	return edges


## Area of a polygon seen from above.
func _area(polygon: PackedInt32Array, vertices: PackedVector3Array) -> float:
	var sum := 0.0
	for j in polygon.size():
		var a := vertices[polygon[j]]
		var b := vertices[polygon[(j + 1) % polygon.size()]]
		sum += a.x * b.z - b.x * a.z
	return absf(sum) * 0.5
