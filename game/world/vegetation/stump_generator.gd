class_name StumpGenerator
extends RefCounted
## Tree stumps of a felled forest, built from a lathe profile: a bark trunk with
## roots that flare out at the base, and a cut top (flat with growth rings, or
## broken and jagged). Unlike the scanned stump, whose broad base reads as a rock
## mound, these stand up with a clear trunk. One mesh per level of detail, with
## the bark on surface 0 and the cut wood on surface 1.

## Variant shapes: flat saw cut, broken high, rotten and hollow-topped.
enum Shape { CUT, BROKEN, ROTTEN }

## Level of detail: sides around the trunk, rings up the trunk, roots kept.
const LODS: Array[Dictionary] = [
	{sides = 22, rings = 8, roots = 1.0},
	{sides = 12, rings = 4, roots = 1.0},
	{sides = 8, rings = 2, roots = 0.6},
]
## Meters of bark texture repeat.
const BARK_TILE := 1.1

var shape := Shape.CUT
var height := 0.7
var radius := 0.34
var bark_material: Material
var cut_material: Material
var rng := RandomNumberGenerator.new()

var _root_count := 5
var _root_angles := PackedFloat32Array()
var _root_reach := PackedFloat32Array()
var _top_heights := PackedFloat32Array()
var _noise := FastNoiseLite.new()

const TOP_SAMPLES := 64


func _init(stump_shape: Shape, seed: int) -> void:
	shape = stump_shape
	rng.seed = seed
	_noise.seed = seed
	_noise.frequency = 1.3
	height = rng.randf_range(0.55, 0.8)
	radius = rng.randf_range(0.3, 0.4)
	if shape == Shape.BROKEN:
		height = rng.randf_range(0.9, 1.3)
	elif shape == Shape.ROTTEN:
		height = rng.randf_range(0.45, 0.65)
		radius = rng.randf_range(0.36, 0.46)
	_root_count = rng.randi_range(4, 6)
	for r in _root_count:
		_root_angles.append(TAU * (r + rng.randf_range(-0.25, 0.25)) / _root_count)
		_root_reach.append(rng.randf_range(0.6, 1.1))
	for k in TOP_SAMPLES:
		var a := TAU * k / TOP_SAMPLES
		var jag := 0.0
		match shape:
			Shape.CUT:
				jag = 0.03 * _noise.get_noise_2d(cos(a) * 2.0, sin(a) * 2.0)
			Shape.BROKEN:
				# A high splintered side and a low one: a trunk snapped by a storm.
				var splinter := 0.5 + 0.5 * cos(a - 1.2)
				jag = -0.55 * (1.0 - splinter) + 0.12 * _noise.get_noise_2d(cos(a) * 7.0, sin(a) * 7.0)
			Shape.ROTTEN:
				jag = 0.12 * _noise.get_noise_2d(cos(a) * 3.0, sin(a) * 3.0)
		_top_heights.append(height * (1.0 + jag))


## Radius of the trunk at angle `a` and height `y`: the trunk itself, a flare at the
## foot and the roots that run out along the ground.
func _radius_at(a: float, y: float, roots: float) -> float:
	var r := radius * (1.0 + 0.1 * _noise.get_noise_2d(cos(a) * 3.0 + 9.0, sin(a) * 3.0 + y * 2.0))
	var foot := exp(-maxf(y, 0.0) / 0.22)
	var flare := 0.18 * foot
	var lobes := 0.0
	for k in _root_count:
		var d := absf(angle_difference(a, _root_angles[k]))
		lobes = maxf(lobes, _root_reach[k] * exp(-d * d * 3.0))
	return r * (1.0 + flare + 0.38 * lobes * roots * exp(-maxf(y, 0.0) / 0.2))


func _top_at(a: float) -> float:
	var t := fposmod(a, TAU) / TAU * TOP_SAMPLES
	var k := floori(t) % TOP_SAMPLES
	return lerpf(_top_heights[k], _top_heights[(k + 1) % TOP_SAMPLES], t - floorf(t))


func build_mesh(lod: int) -> ArrayMesh:
	var settings: Dictionary = LODS[lod]
	var sides: int = settings.sides
	var rings: int = settings.rings
	var roots: float = settings.roots
	var mesh := ArrayMesh.new()
	var bark := SurfaceTool.new()
	bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Ring k of every column runs from the ground (y = 0, the pivot) to the cut.
	var grid: Array[PackedVector3Array] = []
	for s in sides + 1:
		var a := TAU * (s % sides) / sides
		var top := _top_at(a)
		var column := PackedVector3Array()
		for k in rings + 1:
			# More rings near the foot, where the flare is.
			var t := pow(float(k) / rings, 1.6)
			var y := lerpf(0.0, top, t)
			var r := _radius_at(a, y, roots)
			# The cut shrinks the top edge a little: bark thickness, wood showing.
			column.append(Vector3(cos(a) * r, y, sin(a) * r))
		grid.append(column)
	for s in sides:
		for k in rings:
			var p00 := grid[s][k]
			var p01 := grid[s][k + 1]
			var p10 := grid[s + 1][k]
			var p11 := grid[s + 1][k + 1]
			var u0 := float(s) / sides * TAU * radius / BARK_TILE
			var u1 := float(s + 1) / sides * TAU * radius / BARK_TILE
			_tri(bark, p00, p01, p11, Vector2(u0, p00.y / BARK_TILE), Vector2(u0, p01.y / BARK_TILE), Vector2(u1, p11.y / BARK_TILE))
			_tri(bark, p00, p11, p10, Vector2(u0, p00.y / BARK_TILE), Vector2(u1, p11.y / BARK_TILE), Vector2(u1, p10.y / BARK_TILE))
	bark.generate_normals()
	bark.generate_tangents()
	bark.commit(mesh)
	mesh.surface_set_material(0, bark_material)

	# Cut top: a fan over the last ring, with a hollow in the middle of rotten ones.
	var cap := SurfaceTool.new()
	cap.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center_y := 0.0
	for s in sides:
		center_y += grid[s][rings].y / sides
	var dish := 0.0
	if shape == Shape.ROTTEN:
		dish = 0.09
	elif shape == Shape.BROKEN:
		dish = 0.03
	var center := Vector3(0.0, center_y - dish, 0.0)
	for s in sides:
		var p0 := grid[s][rings]
		var p1 := grid[s + 1][rings]
		_tri(cap, center, p1, p0, _cap_uv(center), _cap_uv(p1), _cap_uv(p0))
	cap.generate_normals()
	cap.generate_tangents()
	cap.commit(mesh)
	mesh.surface_set_material(1, cut_material)
	return mesh


func _cap_uv(p: Vector3) -> Vector2:
	return Vector2(p.x / (radius * 2.6), p.z / (radius * 2.6)) + Vector2(0.5, 0.5)


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2) -> void:
	for pair: Array in [[a, uv_a], [b, uv_b], [c, uv_c]]:
		st.set_uv(pair[1])
		st.add_vertex(pair[0])


## Radius of the cylinder a collider can use (trunk without the roots).
func collision_radius() -> float:
	return radius * 1.05


## Cut-wood material: growth rings on a pale tan, drawn into an image here so the
## stumps need no texture file (see the generator note in assets/LICENSES.md).
static func make_cut_material(seed: int) -> StandardMaterial3D:
	const SIZE := 256
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.03
	var wobble := FastNoiseLite.new()
	wobble.seed = seed + 1
	wobble.frequency = 0.012
	for y in SIZE:
		for x in SIZE:
			var dx := x - SIZE * 0.5 + wobble.get_noise_2d(x, y) * 18.0
			var dy := y - SIZE * 0.5 + wobble.get_noise_2d(x + 300.0, y) * 18.0
			var d := sqrt(dx * dx + dy * dy)
			var ring := 0.5 + 0.5 * sin(d * 0.85 + noise.get_noise_2d(x, y) * 3.0)
			var base := Color(0.66, 0.52, 0.34).lerp(Color(0.5, 0.36, 0.21), ring * 0.8)
			base = base.darkened(clampf(d / (SIZE * 0.5) - 0.8, 0.0, 0.5) * 0.7)
			image.set_pixel(x, y, base)
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.roughness = 0.92
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return material
