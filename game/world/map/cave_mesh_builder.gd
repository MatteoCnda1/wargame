class_name CaveMeshBuilder
extends RefCounted
## Builds the inside of a cave tunnel: a flat noisy floor and a rough arch, swept
## along a CavePath. Surface 0 is the floor, surface 1 the walls and ceiling.
## Normals point inside the tunnel; materials render both faces so the parts that
## stick out of the hillside look like rock from outside.

const ARCH_SEGMENTS := CaveEntrance.ARCH_SEGMENTS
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
## How far the inner edge of the rock skin overlaps the rim of the tunnel
## (meters), and the stand-off it takes there.
const SKIN_OVERLAP := 0.06
## Number of cells across the threshold floor laid in front of a styled opening.
const THRESHOLD_COLUMNS := 8

var _noise := FastNoiseLite.new()


func _init(seed: int) -> void:
	_noise.seed = seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 3
	_noise.frequency = 0.18


func build(path: CavePath, entrances: Array[CaveEntrance] = []) -> ArrayMesh:
	var rings_floor: Array[PackedVector3Array] = []
	var rings_arch: Array[PackedVector3Array] = []
	var uv_along := PackedFloat32Array()
	var count := path.positions.size()
	var e0: CaveEntrance = entrances[0] if entrances.size() > 0 else null
	var e1: CaveEntrance = entrances[1] if entrances.size() > 1 and path.open_end else null
	# A styled opening is set back into the hill: the tunnel starts at its
	# plane, the trench in front of it is terrain.
	var first := e0.sample if e0 != null else 0
	var last := e1.sample if e1 != null else count - 1
	var along_first := path.cumulative[first]
	var along_last := path.cumulative[last]
	if e0 == null:
		_add_lip(path, 0, rings_floor, rings_arch, uv_along)
	for k in range(first, last + 1):
		var frame := _frame(path, k)
		var along := path.cumulative[k]
		# Plain mouths flare out; styled ones take their shape from the entrance.
		var flare_start := 1.0 if e0 != null else lerpf(MOUTH_FLARE, 1.0, smoothstep(0.0, FLARE_LENGTH, along))
		var flare_end := 1.0
		if path.open_end and e1 == null:
			flare_end = lerpf(MOUTH_FLARE, 1.0, smoothstep(0.0, FLARE_LENGTH, path.length - along))
		var flare := maxf(flare_start, flare_end)
		var w := path.widths[k] * 0.5 * flare
		var h := path.heights[k] * flare
		var floor_ring := PackedVector3Array()
		var arch_ring := PackedVector3Array()
		var entrance: CaveEntrance = null
		var from_mouth := 0.0
		if e0 != null and along - along_first <= e0.face_depth + e0.style.clamp_margin + e0.style.blend_length:
			entrance = e0
			from_mouth = along - along_first
		elif e1 != null and along_last - along <= e1.face_depth + e1.style.clamp_margin + e1.style.blend_length:
			entrance = e1
			from_mouth = along_last - along
		if entrance == null:
			arch_ring = _arch_ring(path.positions[k], frame, w, h)
			floor_ring = _floor_ring(path.positions[k], arch_ring)
		else:
			var blend := 1.0 - smoothstep(0.0, entrance.style.blend_length, from_mouth)
			arch_ring = _arch_ring(path.positions[k], frame, w, h, entrance, blend)
			# Whatever sticks out of the terrain wall goes back inside it: the
			# tunnel ends exactly at the opening.
			# The ring at the opening lies exactly on the wall (where the rock
			# skin starts); the others are only kept from sticking out of it.
			arch_ring = _inside_face(arch_ring, entrance, from_mouth < 0.01)
			floor_ring = _floor_ring(path.positions[k], arch_ring, smoothstep(0.5, 4.0, from_mouth))
		rings_floor.append(floor_ring)
		rings_arch.append(arch_ring)
		uv_along.append(along)
	if path.open_end:
		if e1 == null:
			_add_lip(path, 1, rings_floor, rings_arch, uv_along)
	else:
		_add_end_cap(path, rings_floor, rings_arch, uv_along)

	var depth := PackedFloat32Array()
	for along in uv_along:
		var from_mouth := minf(along - along_first, along_last - along) if path.open_end else along - along_first
		depth.append(smoothstep(OCCLUSION_START, OCCLUSION_END, maxf(from_mouth, 0.0)))
	var mesh := ArrayMesh.new()
	_add_surface(mesh, rings_floor, uv_along, depth)
	_add_surface(mesh, rings_arch, uv_along, depth)
	return mesh


## `snap`: every point goes onto the wall, not only the ones outside it.
func _inside_face(ring: PackedVector3Array, entrance: CaveEntrance, snap := false) -> PackedVector3Array:
	var moved := PackedVector3Array()
	for p in ring:
		moved.append(entrance.snap_to_face(p) if snap else entrance.clamp_to_face(p))
	return moved


## Right vector (horizontal) at sample k, from the neighbouring samples.
func _frame(path: CavePath, k: int) -> Vector3:
	var a := path.positions[maxi(k - 1, 0)]
	var b := path.positions[mini(k + 1, path.positions.size() - 1)]
	var forward := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	# x east, z south: the right of (dx, dz) is (-dz, dx).
	return Vector3(-forward.z, 0.0, forward.x)


## The floor ring runs between the two feet of the arch ring (left to right),
## so that the floor and the walls always meet, whatever shape the arch takes.
## `bumps` scales the small bumps of the floor (0 near a styled opening, where
## the floor meets the level ground).
func _floor_ring(center: Vector3, arch_ring: PackedVector3Array, bumps := 1.0) -> PackedVector3Array:
	var ring := PackedVector3Array()
	var left := arch_ring[arch_ring.size() - 1]
	var right := arch_ring[0]
	var half_w := maxf(left.distance_to(right) * 0.5, 0.01)
	for j in FLOOR_SEGMENTS + 1:
		var t := float(j) / FLOOR_SEGMENTS
		var p := left.lerp(right, t)
		# Small bumps, none at the edges so the floor meets the walls.
		var edge := 1.0 - absf(t * 2.0 - 1.0)
		p.y += _noise.get_noise_3dv(p * 2.0) * 0.12 * smoothstep(0.0, 0.3, edge) * bumps
		ring.append(p)
	return ring


## With an `entrance`, the ring takes the irregular outline of the opening by
## `blend` (1 at the opening, 0 inside the tunnel).
func _arch_ring(center: Vector3, right: Vector3, half_w: float, height: float, entrance: CaveEntrance = null, blend := 0.0) -> PackedVector3Array:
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
		if entrance != null and blend > 0.0:
			var q := entrance.profile[j]
			p = p.lerp(center + right * q.x + Vector3.UP * q.y, blend)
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
		var arch := _arch_ring(center, right, path.widths[k] * 0.5 * flare, path.heights[k] * flare)
		lip_arch.append(arch)
		lip_floor.append(_floor_ring(center, arch))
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
		var arch := _arch_ring(c, right, path.widths[last] * 0.5 * scale, path.heights[last] * lerpf(scale, 1.0, 0.3))
		rings_arch.append(arch)
		rings_floor.append(_floor_ring(c, arch))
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


## The rock skin of a styled opening, laid over the terrain wall. The terrain
## has holes at 1 m resolution, so it is cut with a margin around the opening:
## surface 0 is a ring of rock from the opening outwards, close to the wall and
## sinking into it at its outer edge; surface 1 is a patch of floor in front of
## the opening. Normals point out of the wall.
func build_portal(e: CaveEntrance) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var width := CaveEntrance.ARCH_SEGMENTS + 1
	var rings: Array[PackedVector3Array] = []
	var crag := FastNoiseLite.new()
	crag.seed = _noise.seed + 3
	crag.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	crag.fractal_type = FastNoiseLite.FRACTAL_FBM
	crag.fractal_octaves = 3
	crag.frequency = 0.45
	var rings_share := e.style.skin_rings
	var lift := e.style.skin_lift
	assert(rings_share.size() == lift.size() and rings_share.size() >= 2)
	for r in rings_share.size():
		var ring := PackedVector3Array()
		for j in width:
			var xy := e.profile[j] + e.outline_normal(j) * e.skin_width(j) * rings_share[r]
			# The inner edge overlaps the rim of the tunnel a little, so that no
			# hairline crack shows between the two meshes.
			if r == 0:
				xy -= e.outline_normal(j) * SKIN_OVERLAP
			xy.y = maxf(xy.y, 0.0)
			var p := e.on_face(xy.x, xy.y)
			var normal := e.ground_normal(p)
			# On the floor line the skin lies flat on the ground.
			var above := smoothstep(0.0, 1.2, xy.y)
			var stand_off := lerpf(0.03, lift[r], above) + (0.02 if r == 0 else 0.0)
			var bulge := maxf(crag.get_noise_3dv(p) + 0.15, 0.0) * e.style.skin_crag * smoothstep(0.1, 0.5, rings_share[r]) * above
			ring.append(p + normal * (stand_off + bulge))
		rings.append(ring)
	# Wound so the generated normals point out of the wall: check one quad.
	var j_mid := width / 2
	var edge_a := rings[0][j_mid + 1] - rings[0][j_mid]
	var edge_b := rings[1][j_mid] - rings[0][j_mid]
	var flip := edge_a.cross(edge_b).dot(e.out + Vector3.UP) < 0.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings.size():
		var shade := lerpf(0.55, 1.0, smoothstep(0.0, 0.5, rings_share[r]))
		for j in width:
			st.set_color(Color(shade, 0.0, 0.0))
			st.set_uv(Vector2.ZERO)
			st.add_vertex(rings[r][j])
	for r in rings.size() - 1:
		for j in width - 1:
			var a := r * width + j
			var b := a + 1
			var c := a + width
			var d := c + 1
			if flip:
				st.add_index(a); st.add_index(b); st.add_index(c)
				st.add_index(b); st.add_index(d); st.add_index(c)
			else:
				st.add_index(a); st.add_index(c); st.add_index(b)
				st.add_index(b); st.add_index(c); st.add_index(d)
	st.generate_normals()
	st.generate_tangents()
	st.commit(mesh)
	_add_apron(mesh, e)
	return mesh


## Threshold floor, with collision and navigation: from under the wall (inside
## the hill, so that it overlaps the tunnel floor whatever the terrain cut
## leaves there) out into the trench, where it sinks under the ground. The
## terrain cells the shader drops around the opening would otherwise leave a
## strip with nothing to walk on between the trench and the tunnel.
func _add_apron(mesh: ArrayMesh, e: CaveEntrance) -> void:
	var style := e.style
	var rows: Array[float] = [-style.threshold_in, -1.0, 0.0, 0.8, 1.6, style.threshold_out]
	var lifts: Array[float] = [-0.05, 0.0, 0.03, 0.03, 0.0, -0.3]
	# Winding such that the normals point up (the same rule as the skin).
	var up_first := e.right.cross(e.out).y > 0.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rows.size():
		for c in THRESHOLD_COLUMNS + 1:
			var t := float(c) / THRESHOLD_COLUMNS
			# Under the wall no wider than the tunnel, out in the trench the
			# full width.
			var half := lerpf(e.half_width + 0.2, e.max_half_width() + style.threshold_side, smoothstep(-1.0, 0.8, rows[r]))
			var x := lerpf(-half, half, t)
			var p := e.mouth + e.out * rows[r] + e.right * x
			# The edges sink a little: the floor meets the ground below it.
			p.y = e.mouth.y + lifts[r] - 0.12 * pow(absf(t * 2.0 - 1.0), 4.0)
			st.set_color(Color(0.8, 0.0, 0.0))
			st.set_uv(Vector2.ZERO)
			st.add_vertex(p)
	for r in rows.size() - 1:
		for c in THRESHOLD_COLUMNS:
			var a := r * (THRESHOLD_COLUMNS + 1) + c
			var b := a + 1
			var cc := a + THRESHOLD_COLUMNS + 1
			var d := cc + 1
			if up_first:
				st.add_index(a); st.add_index(cc); st.add_index(b)
				st.add_index(b); st.add_index(cc); st.add_index(d)
			else:
				st.add_index(a); st.add_index(b); st.add_index(cc)
				st.add_index(b); st.add_index(d); st.add_index(cc)
	st.generate_normals()
	st.generate_tangents()
	st.commit(mesh)
