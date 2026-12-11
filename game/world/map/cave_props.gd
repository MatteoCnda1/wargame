class_name CaveProps
extends RefCounted
## Small generated meshes for the cave openings: hewn beams for the old
## shoring, and roots hanging from the rock. Both add to a Soup, which
## becomes one ArrayMesh surface.

const BEAM_SIDES := 8
const BEAM_RINGS := 7
## Roundness of a beam's section: 2 is a circle, higher is squarer.
const BEAM_SQUARENESS := 4.5
## Length of the wood texture, in meters.
const UV_TILE := 2.0


## Triangles being built.
class Soup:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	func add_vertex(p: Vector3, uv: Vector2) -> int:
		vertices.append(p)
		uvs.append(uv)
		return vertices.size() - 1

	func add_triangle(a: int, b: int, c: int) -> void:
		indices.append_array([a, b, c])

	func is_empty() -> bool:
		return indices.is_empty()

	## A mesh with one surface (normals and tangents generated).
	func to_mesh() -> ArrayMesh:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in vertices.size():
			st.set_uv(uvs[k])
			st.add_vertex(vertices[k])
		for i in indices:
			st.add_index(i)
		st.generate_normals()
		st.generate_tangents()
		return st.commit()


## A hewn beam from `a` to `b` with a section of `size` meters: an
## almost-square section with uneven edges, a slight bow and a little taper.
static func add_beam(soup: Soup, a: Vector3, b: Vector3, size: float, rng: RandomNumberGenerator) -> void:
	var axis := b - a
	var length := axis.length()
	var dir := axis / length
	var ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var side := dir.cross(ref).normalized()
	var up := side.cross(dir).normalized()
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.9
	var bow_side := rng.randf_range(-0.05, 0.05) * length
	var bow_up := rng.randf_range(-0.03, 0.03) * length
	var base := soup.vertices.size()
	var twist := rng.randf_range(-0.25, 0.25)
	for r in BEAM_RINGS:
		var t := float(r) / (BEAM_RINGS - 1)
		var bow := sin(PI * t)
		var center := a + axis * t + side * bow_side * bow + up * bow_up * bow
		for k in BEAM_SIDES:
			var angle := TAU * float(k) / BEAM_SIDES + PI / BEAM_SIDES + twist * t
			var c := cos(angle)
			var s := sin(angle)
			var radius := size * 0.5 * (1.0 + noise.get_noise_2d(float(k) * 3.7, t * length * 2.0) * 0.12) * lerpf(1.0, 0.88, t)
			var x := signf(c) * pow(absf(c), 2.0 / BEAM_SQUARENESS) * radius
			var y := signf(s) * pow(absf(s), 2.0 / BEAM_SQUARENESS) * radius
			soup.add_vertex(center + side * x + up * y, Vector2(float(k) / BEAM_SIDES * size * 4.0 / UV_TILE, t * length / UV_TILE))
	for r in BEAM_RINGS - 1:
		for k in BEAM_SIDES:
			var k2 := (k + 1) % BEAM_SIDES
			var v00 := base + r * BEAM_SIDES + k
			var v01 := base + r * BEAM_SIDES + k2
			var v10 := v00 + BEAM_SIDES
			var v11 := v01 + BEAM_SIDES
			soup.add_triangle(v00, v10, v01)
			soup.add_triangle(v01, v10, v11)
	# End caps.
	for end in 2:
		var ring := 0 if end == 0 else BEAM_RINGS - 1
		var center := a if end == 0 else b
		var center_index := soup.add_vertex(center, Vector2(0.5, 0.5))
		for k in BEAM_SIDES:
			var k2 := (k + 1) % BEAM_SIDES
			var v0 := base + ring * BEAM_SIDES + k
			var v1 := base + ring * BEAM_SIDES + k2
			if end == 0:
				soup.add_triangle(center_index, v0, v1)
			else:
				soup.add_triangle(center_index, v1, v0)


## A root: a tube along `points`, tapering from `radius` to a thin tip.
static func add_root(soup: Soup, points: PackedVector3Array, radius: float, sides := 5) -> void:
	var count := points.size()
	if count < 2:
		return
	var base := soup.vertices.size()
	var normal := Vector3.RIGHT
	var along := 0.0
	for i in count:
		var tangent := (points[mini(i + 1, count - 1)] - points[maxi(i - 1, 0)]).normalized()
		# Parallel transport of the frame, so the tube does not twist.
		normal = (normal - tangent * normal.dot(tangent))
		if normal.length_squared() < 0.0001:
			normal = tangent.cross(Vector3.UP if absf(tangent.y) < 0.9 else Vector3.RIGHT)
		normal = normal.normalized()
		var binormal := tangent.cross(normal)
		if i > 0:
			along += points[i].distance_to(points[i - 1])
		var t := float(i) / (count - 1)
		var r := radius * lerpf(1.0, 0.18, pow(t, 0.8))
		for k in sides:
			var angle := TAU * float(k) / sides
			soup.add_vertex(points[i] + (normal * cos(angle) + binormal * sin(angle)) * r, Vector2(float(k) / sides, along / 0.6))
	for i in count - 1:
		for k in sides:
			var k2 := (k + 1) % sides
			var v00 := base + i * sides + k
			var v01 := base + i * sides + k2
			var v10 := v00 + sides
			var v11 := v01 + sides
			soup.add_triangle(v00, v10, v01)
			soup.add_triangle(v01, v10, v11)
