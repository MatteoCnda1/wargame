class_name CaveMeshBuilder
extends RefCounted
## Builds the inside of a cave tunnel: a flat noisy floor and a rough arch, swept
## along a CavePath. Surface 0 is the floor, surface 1 the walls and ceiling.
## Normals point inside the tunnel; materials render both faces so the parts that
## stick out of the hillside look like rock from outside.

const ARCH_SEGMENTS := 22
const FLOOR_SEGMENTS := 6
## Openings are wider than the tunnel to cover the edges of the terrain hole.
const MOUTH_FLARE := 1.35
const FLARE_LENGTH := 4.0
## The tunnel sticks out of each opening as a rock overhang that hides the
## terrain hole edges.
const LIP_LENGTH := 1.5
const LIP_FLARE := 1.45
## Width of the rock collar around each opening, covering the edge of the cut
## in the terrain.
const COLLAR := 2.2
## Arch shape: 2 = half ellipse, higher = straighter walls.
const ARCH_POWER := 2.6
const UV_TILE := 3.0
## Ambient occlusion (vertex color) deep inside, and the distance from the
## opening over which it fades in. The same distance drives the cave shader's
## deep fill light, so the sky light fades out as the fill fades in.
const DEEP_OCCLUSION := 0.15
const OCCLUSION_START := 1.0
const OCCLUSION_END := 14.0

var _noise := FastNoiseLite.new()


func _init(seed: int) -> void:
	_noise.seed = seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 3
	_noise.frequency = 0.18


func build(path: CavePath) -> ArrayMesh:
	var rings_floor: Array[PackedVector3Array] = []
	var rings_arch: Array[PackedVector3Array] = []
	var uv_along := PackedFloat32Array()
	var count := path.positions.size()
	_add_lip(path, 0, rings_floor, rings_arch, uv_along)
	for k in count:
		var frame := _frame(path, k)
		var along := path.cumulative[k]
		var flare := lerpf(MOUTH_FLARE, 1.0, smoothstep(0.0, FLARE_LENGTH, path.from_mouth(along)))
		var w := path.widths[k] * 0.5 * flare
		var h := path.heights[k] * flare
		rings_floor.append(_floor_ring(path.positions[k], frame, w))
		rings_arch.append(_arch_ring(path.positions[k], frame, w, h))
		uv_along.append(along)
	if path.open_end:
		_add_lip(path, 1, rings_floor, rings_arch, uv_along)
	else:
		_add_end_cap(path, rings_floor, rings_arch, uv_along)

	var depth := PackedFloat32Array()
	for along in uv_along:
		var from_mouth := minf(along, path.length - along) if path.open_end else along
		depth.append(smoothstep(OCCLUSION_START, OCCLUSION_END, maxf(from_mouth, 0.0)))
	var mesh := ArrayMesh.new()
	_add_surface(mesh, rings_floor, uv_along, depth)
	_add_surface(mesh, rings_arch, uv_along, depth)
	return mesh


## Right vector (horizontal) at sample k, from the neighbouring samples.
func _frame(path: CavePath, k: int) -> Vector3:
	var a := path.positions[maxi(k - 1, 0)]
	var b := path.positions[mini(k + 1, path.positions.size() - 1)]
	var forward := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	# x east, z south: the right of (dx, dz) is (-dz, dx).
	return Vector3(-forward.z, 0.0, forward.x)


func _floor_ring(center: Vector3, right: Vector3, half_w: float) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for j in FLOOR_SEGMENTS + 1:
		var s := lerpf(-half_w, half_w, float(j) / FLOOR_SEGMENTS)
		var p := center + right * s
		# Small bumps, none at the edges so the floor meets the walls.
		var edge := 1.0 - absf(s) / half_w
		p.y += _noise.get_noise_3dv(p * 2.0) * 0.12 * smoothstep(0.0, 0.3, edge)
		ring.append(p)
	return ring


func _arch_ring(center: Vector3, right: Vector3, half_w: float, height: float) -> PackedVector3Array:
	var ring := PackedVector3Array()
	var rough := clampf(minf(half_w * 2.0, height) * 0.09, 0.25, 0.9)
	for j in ARCH_SEGMENTS + 1:
		var theta := PI * float(j) / ARCH_SEGMENTS
		var c := cos(theta)
		var s := sin(theta)
		var x := signf(c) * pow(absf(c), 2.0 / ARCH_POWER) * half_w
		var y := pow(s, 2.0 / ARCH_POWER) * height
		var p := center + right * x + Vector3.UP * y
		var outward := (right * c + Vector3.UP * s).normalized()
		# No displacement at the floor line so walls and floor stay joined.
		p += outward * _noise.get_noise_3dv(p) * rough * smoothstep(0.0, 0.35, s)
		ring.append(p)
	return ring


## Rings extending the tunnel out of an opening, wider as they go out.
func _add_lip(path: CavePath, end: int, rings_floor: Array[PackedVector3Array], rings_arch: Array[PackedVector3Array], uv_along: PackedFloat32Array) -> void:
	var k := 0 if end == 0 else path.positions.size() - 1
	var out := path.outward(end)
	var right := _frame(path, k)
	var out3 := Vector3(out.x, 0.0, out.y)
	var offsets: Array[float] = [LIP_LENGTH, LIP_LENGTH * 0.5]
	if end != 0:
		offsets.reverse()
	var lip_floor: Array[PackedVector3Array] = []
	var lip_arch: Array[PackedVector3Array] = []
	var lip_along := PackedFloat32Array()
	for offset: float in offsets:
		var flare := lerpf(MOUTH_FLARE, LIP_FLARE, offset / LIP_LENGTH)
		var center := path.positions[k] + out3 * offset
		lip_floor.append(_floor_ring(center, right, path.widths[k] * 0.5 * flare))
		lip_arch.append(_arch_ring(center, right, path.widths[k] * 0.5 * flare, path.heights[k] * flare))
		lip_along.append(-offset if end == 0 else path.length + offset)
	# Collar: the outer lip ring pushed out radially, as a rim around the opening.
	var outer := 0 if end == 0 else 1
	var center := path.positions[k] + out3 * LIP_LENGTH
	var pivot := center + Vector3.UP * path.heights[k] * LIP_FLARE * 0.4
	var collar_arch := PackedVector3Array()
	for p in lip_arch[outer]:
		collar_arch.append(p + (p - pivot).normalized() * COLLAR + out3 * 0.4)
	var collar_floor := PackedVector3Array()
	var half_w := path.widths[k] * 0.5 * LIP_FLARE
	for p in lip_floor[outer]:
		collar_floor.append(p + right * ((p - center).dot(right) / half_w) * COLLAR + out3 * 0.4 + Vector3.DOWN * 0.4)
	var collar_along := -LIP_LENGTH - COLLAR if end == 0 else path.length + LIP_LENGTH + COLLAR
	if end == 0:
		lip_floor.push_front(collar_floor)
		lip_arch.push_front(collar_arch)
		lip_along.insert(0, collar_along)
	else:
		lip_floor.append(collar_floor)
		lip_arch.append(collar_arch)
		lip_along.append(collar_along)
	rings_floor.append_array(lip_floor)
	rings_arch.append_array(lip_arch)
	uv_along.append_array(lip_along)


## Closes a dead end with rings that shrink into a rounded wall.
func _add_end_cap(path: CavePath, rings_floor: Array[PackedVector3Array], rings_arch: Array[PackedVector3Array], uv_along: PackedFloat32Array) -> void:
	var last := path.positions.size() - 1
	var center := path.positions[last]
	var right := _frame(path, last)
	var forward := Vector3(right.z, 0.0, -right.x)
	var depth := path.widths[last] * 0.45
	const STEPS := 5
	for step in range(1, STEPS + 1):
		var a := float(step) / STEPS * PI * 0.5
		var scale := maxf(cos(a), 0.02)
		var c := center + forward * sin(a) * depth
		rings_floor.append(_floor_ring(c, right, path.widths[last] * 0.5 * scale))
		rings_arch.append(_arch_ring(c, right, path.widths[last] * 0.5 * scale, path.heights[last] * lerpf(scale, 1.0, 0.3)))
	for step in STEPS:
		uv_along.append(path.cumulative[last] + (step + 1) * depth / STEPS)


## `depth` (one value per ring, 0 at the openings, 1 deep inside) goes to the
## vertex color: ambient occlusion in red, depth in green, both read by the cave
## shader.
func _add_surface(mesh: ArrayMesh, rings: Array[PackedVector3Array], cumulative: PackedFloat32Array, depth: PackedFloat32Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var width := rings[0].size()
	for k in rings.size():
		var ring := rings[k]
		var arc := 0.0
		for j in width:
			if j > 0:
				arc += ring[j].distance_to(ring[j - 1])
			var ring_id := mini(k, cumulative.size() - 1)
			var t := depth[ring_id]
			st.set_color(Color(lerpf(1.0, DEEP_OCCLUSION, t), t, 0.0))
			st.set_uv(Vector2(arc / UV_TILE, cumulative[ring_id] / UV_TILE))
			st.add_vertex(ring[j])
	for k in rings.size() - 1:
		for j in width - 1:
			var a := k * width + j
			var b := a + 1
			var c := a + width
			var d := c + 1
			# Wound so the generated normals face the inside of the tunnel: rings run
			# left to right (floor) or right to left over the top (arch), both work.
			st.add_index(a); st.add_index(c); st.add_index(b)
			st.add_index(b); st.add_index(c); st.add_index(d)
	st.generate_normals()
	st.generate_tangents()
	st.commit(mesh)
