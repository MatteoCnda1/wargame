class_name CaveEntranceDressing
extends RefCounted
## What surrounds a styled opening: closed rocks heaped around it (lintel,
## jambs, outline), flat plates of scanned rock on the wall, bushes and fallen
## branches hiding the trench, roots creeping over the wall, and, for a timbered
## style, the old shoring. Built once from a CaveEntrance; build_map.gd turns
## the results into nodes.

## Scanned rock faces: large, angular, layered, thin shells (only used as
## plates laid on the wall, never to build the shape of the opening).
const FACE_PLATES: Array[String] = [
	"res://assets/models/rocks/face_01_0.res",
	"res://assets/models/rocks/face_02_0.res",
]
## Closed rocks, large and small, as the boulders of the plain cave mouths.
const BIG_ROCKS: Array[String] = CaveDressing.LARGE_ROCKS
const SMALL_ROCKS: Array[String] = CaveDressing.SMALL_ROCKS
## Bushes (a coarser level of detail than the model's first: they are seen
## in groups) and fallen branches.
const BUSHES: Array[String] = [
	"res://assets/models/vegetation/shrubs/shrub_02_0_lod1.res",
	"res://assets/models/vegetation/shrubs/shrub_02_1_lod1.res",
	"res://assets/models/vegetation/shrubs/shrub_02_2_lod1.res",
	"res://assets/models/vegetation/shrubs/shrub_02_3_lod1.res",
]
const BRANCHES: Array[String] = [
	"res://assets/models/vegetation/branches/dry_branches_medium_01_0_lod0.res",
	"res://assets/models/vegetation/branches/dry_branches_medium_01_1_lod0.res",
	"res://assets/models/vegetation/branches/dry_branches_medium_01_2_lod0.res",
]
## Space kept between the opening and the rocks around it, in meters.
const ROCK_CLEARANCE := 0.35
## Attempts to place a rock that stays clear of the opening.
const ROCK_ATTEMPTS := 12

var entrance: CaveEntrance
## Rocks of the frame (CaveDressing.Piece: mesh and transform).
var rocks: Array[CaveDressing.Piece] = []
## Bush and branch mesh path -> transforms.
var bushes: Dictionary[String, Array] = {}
var branches: Dictionary[String, Array] = {}
## Roots as one mesh, null when there are none.
var roots: ArrayMesh
var timber: CaveTimber

var _rng := RandomNumberGenerator.new()
var _hulls: Dictionary[String, PackedVector3Array] = {}


func _init(e: CaveEntrance, seed: int) -> void:
	entrance = e
	_rng.seed = seed + e.end * 104729


func build() -> void:
	_build_rocks()
	_build_plants()
	_build_roots()
	if entrance.style.kind == CaveStyle.Kind.TIMBERED:
		timber = CaveTimber.new(entrance, _rng.randi())


#region Rocks

func _build_rocks() -> void:
	var e := entrance
	var style := e.style
	var hw := e.max_half_width()
	var top := e.top_height()
	# Lintel: a heap of boulders over the top of the opening, half buried in
	# the wall.
	for k in 2:
		var x := _rng.randf_range(-0.45, 0.45) * hw + (k - 0.5) * hw * 0.5
		var scale := _rng.randf_range(1.5, 1.9) * style.lintel_size
		_place_rock(BIG_ROCKS, x, e.top_at(x) + 0.15, scale, 0.45, false)
	# Jambs: a boulder standing on the floor against the wall on each side.
	for sign: float in [-1.0, 1.0]:
		var scale := _rng.randf_range(1.2, 1.5) * style.jamb_size
		_place_rock(BIG_ROCKS, sign * (e.edge_at(sign, 0.6) + 0.35), -0.35, scale, 0.5, true, sign)
	# Rocks around the outline break its regular arch and hide the edge of the
	# rock skin.
	for step in style.outline_rocks:
		var j := int(round(lerpf(3.0, CaveEntrance.ARCH_SEGMENTS - 3.0, (step + _rng.randf_range(0.2, 0.8)) / maxf(style.outline_rocks, 1))))
		var scale := _rng.randf_range(0.8, 1.3) * style.jamb_size
		var pool := SMALL_ROCKS if _rng.randf() < 0.5 else BIG_ROCKS
		_place_rock(pool, e.profile[j].x, maxf(e.profile[j].y, 0.0), scale, 0.45, false, 0.0, j)
	# Smaller rocks at the foot of the trench walls.
	for sign: float in [-1.0, 1.0]:
		for k in 2:
			_foot_rock(sign * (hw + 1.0 + _rng.randf_range(0.0, 0.4)), 1.5 + k * maxf(e.recess * 0.35, 1.8) + _rng.randf_range(-0.4, 0.4), _rng.randf_range(0.6, 0.95))
	# Plates of scanned rock on the wall, away from the opening.
	for k in style.wall_plates:
		_plate(top)


## Places a closed rock against the wall of the opening, around the point
## (x, y) of the opening plane, half buried in the wall, and keeps it only if
## it leaves the opening clear. `side` (-1 or +1) pushes it away from the
## opening until it does, `outline_index` (>= 0) pushes it away along the
## normal of the outline.
func _place_rock(pool: Array[String], x: float, y: float, scale: float, buried: float, on_floor: bool, side := 0.0, outline_index := -1) -> void:
	var e := entrance
	for attempt in ROCK_ATTEMPTS:
		var mesh_path := pool[_rng.randi_range(0, pool.size() - 1)]
		var mesh := load(mesh_path) as Mesh
		var aabb := mesh.get_aabb()
		var yaw := _rng.randf_range(0.0, TAU)
		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, _rng.randf_range(-0.08, 0.08)) * Basis.from_scale(Vector3.ONE * scale)
		var size := aabb.size * scale
		var radius := maxf(size.x, size.z) * 0.5
		var px := x
		var py := y
		if outline_index >= 0:
			var n := e.outline_normal(outline_index)
			var push := radius * 0.55 + 0.1 + attempt * 0.25
			px += n.x * push
			py += n.y * push
		elif side != 0.0:
			px += side * (radius * 0.6 + attempt * 0.2)
		if not on_floor and outline_index < 0:
			py += attempt * 0.12
		# Resting on `py` (its lowest point), or centered on it for the rocks
		# around the outline.
		var center_y := py if outline_index >= 0 else maxf(py, -0.35) + size.y * 0.5
		var u := e.face_u(px, clampf(center_y, 0.0, e.top_height() + e.style.skin_top)) + radius * (1.0 - 2.0 * buried)
		var center := e.mouth + e.right * px + e.out * u + Vector3.UP * center_y
		var piece := CaveDressing.Piece.new()
		piece.mesh_path = mesh_path
		piece.transform = Transform3D(basis, center - basis * aabb.get_center())
		if _clear(piece):
			rocks.append(piece)
			return


## A small rock on the ground at the foot of a trench wall: lateral x, `u`
## meters out of the opening, sunk a quarter of its height.
func _foot_rock(x: float, u: float, scale: float) -> void:
	var e := entrance
	var mesh_path := SMALL_ROCKS[_rng.randi_range(0, SMALL_ROCKS.size() - 1)]
	var mesh := load(mesh_path) as Mesh
	var aabb := mesh.get_aabb()
	var basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3.ONE * scale)
	var at := e.mouth + e.right * x + e.out * u
	at.y = e.mouth.y + e.height_rel(u, x) - aabb.size.y * scale * 0.25
	var piece := CaveDressing.Piece.new()
	piece.mesh_path = mesh_path
	var pivot := Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
	piece.transform = Transform3D(basis, at - basis * pivot)
	if _clear(piece):
		rocks.append(piece)


## A plate of scanned rock laid flat on the wall: its back buried in it, leaning
## back like the wall, far enough from the outline to leave the opening clear.
func _plate(top: float) -> void:
	var e := entrance
	for attempt in ROCK_ATTEMPTS:
		var mesh_path := FACE_PLATES[_rng.randi_range(0, FACE_PLATES.size() - 1)]
		var mesh := load(mesh_path) as Mesh
		var aabb := mesh.get_aabb()
		var scale := _rng.randf_range(0.5, 0.8)
		var size := aabb.size * scale
		var x := _rng.randf_range(-1.0, 1.0) * (e.max_half_width() + 3.5)
		var y := _rng.randf_range(1.0, top + e.style.skin_top)
		var reach := maxf(size.x, size.y) * 0.5 + 0.8
		if e.contains(x, y) or e.distance_to_outline(x, y) < reach:
			continue
		# The scan leans back toward -Z: turned to face out, with the wall's
		# own lean added.
		var lean := atan(1.0 / e.style.wall_steepness)
		var yaw := atan2(e.out.x, e.out.z) + _rng.randf_range(-0.25, 0.25)
		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -lean * 0.6) * Basis.from_scale(Vector3.ONE * scale)
		var u := e.face_u(x, y) + 0.15 - size.z * 0.35
		var at := e.mouth + e.right * x + e.out * u + Vector3.UP * (y - size.y * 0.5)
		var piece := CaveDressing.Piece.new()
		piece.mesh_path = mesh_path
		var pivot := Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
		piece.transform = Transform3D(basis, at - basis * pivot)
		rocks.append(piece)
		return


## True when no point of the rock's convex hull lies in the opening (plus a
## clearance), in the plane of the opening, from a few meters out to the
## depth where the tunnel stops following the wall.
func _clear(piece: CaveDressing.Piece) -> bool:
	var e := entrance
	if not _hulls.has(piece.mesh_path):
		var hull := (load(piece.mesh_path) as Mesh).create_convex_shape(true, true) as ConvexPolygonShape3D
		_hulls[piece.mesh_path] = hull.points
	var top := e.top_height()
	for local in _hulls[piece.mesh_path]:
		var rel := piece.transform * local - e.mouth
		var u := rel.dot(e.out)
		if u < -8.0 or u > 5.0 or rel.y < -0.3 or rel.y > top + 0.5:
			continue
		var x := rel.dot(e.right)
		if e.contains(x, maxf(rel.y, 0.0)):
			return false
		if rel.y >= 0.0 and e.distance_to_outline(x, rel.y) < ROCK_CLEARANCE:
			return false
	return true

#endregion


#region Plants

## Bushes and fallen branches in the trench and along its edges, thicker near
## the point where it meets the hillside, leaving a lane open down the middle.
func _build_plants() -> void:
	var e := entrance
	var style := e.style
	var corridor_half := e.max_half_width() + style.corridor_margin
	for k in style.bushes:
		var side := 1.0 if k % 2 == 0 else -1.0
		# Half of them on the edges of the trench, half across its floor.
		var on_floor := k % 3 == 0
		var x := side * (_rng.randf_range(1.6, corridor_half) if on_floor else corridor_half + _rng.randf_range(-0.2, 2.6))
		var u := _rng.randf_range(0.5, maxf(e.recess, 3.0) + 4.0)
		var scale := _rng.randf_range(style.bush_scale_min, style.bush_scale_max)
		_add_plant(bushes, BUSHES, x, u, scale, 0.04)
	for k in style.branches:
		var x := _rng.randf_range(-1.0, 1.0) * (corridor_half + 1.0)
		var u := _rng.randf_range(1.0, maxf(e.recess, 3.0) + 2.0)
		_add_plant(branches, BRANCHES, x, u, _rng.randf_range(2.0, 3.4), 0.02)


func _add_plant(into: Dictionary[String, Array], pool: Array[String], x: float, u: float, scale: float, sink: float) -> void:
	var e := entrance
	var at := e.mouth + e.right * x + e.out * u
	at.y = e.mouth.y + e.height_rel(u, x) - sink
	var basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * scale)
	var mesh_path := pool[_rng.randi_range(0, pool.size() - 1)]
	if not into.has(mesh_path):
		into[mesh_path] = []
	into[mesh_path].append(Transform3D(basis, at))


## Roots creeping over the wall above the opening, down to its edge, bending to
## follow the rock, and a few short ones curling under the lintel.
func _build_roots() -> void:
	var e := entrance
	var style := e.style
	var soup := CaveProps.Soup.new()
	for k in style.roots:
		var x_end := _rng.randf_range(-0.85, 0.85) * e.half_width
		var y_end := e.top_at(x_end)
		if y_end < 1.0:
			continue
		var x_start := x_end + _rng.randf_range(-1.8, 1.8)
		var y_start := y_end + _rng.randf_range(1.8, 3.6)
		var bend := _rng.randf_range(0.5, 1.4) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var points := PackedVector3Array()
		var steps := 10
		for i in steps:
			var t := float(i) / (steps - 1)
			var xs := lerpf(x_start, x_end, t) + sin(t * PI) * bend
			var ys := lerpf(y_start, y_end - 0.05, t) + sin(t * 3.1 + k) * 0.12
			var p := e.on_face(xs, ys)
			points.append(p + e.ground_normal(p) * (0.07 + style.root_radius * 0.5))
		CaveProps.add_root(soup, points, style.root_radius * _rng.randf_range(0.6, 1.0))
	# Short roots under the lintel, bending back toward the wall.
	for k in maxi(style.roots / 2, 0):
		var x := _rng.randf_range(-0.8, 0.8) * e.half_width
		var top := e.top_at(x)
		if top < 1.0:
			continue
		var length := minf(style.root_length, 1.6) * _rng.randf_range(0.3, 0.8)
		var u0 := e.face_u(x, top) - 0.1
		var curl := _rng.randf_range(0.2, 0.6)
		var points := PackedVector3Array()
		var steps := 6
		for i in steps:
			var t := float(i) / (steps - 1)
			var p := e.mouth + e.right * (x + sin(t * 3.0 + k) * 0.08) + e.out * (u0 - curl * t * t)
			p.y = e.mouth.y + top + 0.04 - length * t
			points.append(p)
		CaveProps.add_root(soup, points, style.root_radius * _rng.randf_range(0.4, 0.7))
	if not soup.is_empty():
		roots = soup.to_mesh()

#endregion
