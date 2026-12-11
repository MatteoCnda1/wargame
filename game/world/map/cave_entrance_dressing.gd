class_name CaveEntranceDressing
extends RefCounted
## What surrounds a styled opening: the rock frame (jambs, overhang and rocks at
## the foot), ferns, roots, and, for a timbered style, the old shoring. Built
## once from a CaveEntrance; build_map.gd turns the results into nodes.

## Scanned rock faces: large, angular, layered.
const FACE_ROCKS: Array[String] = [
	"res://assets/models/rocks/face_01_0.res",
	"res://assets/models/rocks/face_02_0.res",
]
const FERNS: Array[String] = [
	"res://assets/models/vegetation/ferns/fern_02_0_lod0.res",
	"res://assets/models/vegetation/ferns/fern_02_1_lod0.res",
	"res://assets/models/vegetation/ferns/fern_02_2_lod0.res",
	"res://assets/models/vegetation/ferns/fern_02_3_lod0.res",
]

var entrance: CaveEntrance
## Rocks of the frame (CaveDressing.Piece: mesh and transform).
var rocks: Array[CaveDressing.Piece] = []
## Fern mesh path -> transforms.
var ferns: Dictionary[String, Array] = {}
## Hanging roots as one mesh, null when there are none.
var roots: ArrayMesh
var timber: CaveTimber

var _rng := RandomNumberGenerator.new()


func _init(e: CaveEntrance, seed: int) -> void:
	entrance = e
	_rng.seed = seed + e.end * 104729


func build() -> void:
	_build_rocks()
	_build_ferns()
	_build_roots()
	if entrance.style.kind == CaveStyle.Kind.TIMBERED:
		timber = CaveTimber.new(entrance, _rng.randi())


#region Rocks

func _build_rocks() -> void:
	var e := entrance
	var style := e.style
	var hw := e.half_width
	# Overhang: a large slab above the opening, its front standing out of the
	# wall, its back buried in it.
	var top := e.top_height()
	rocks.append(_slab(0, _rng.randf_range(-0.5, 0.5), 0.0, top + 0.15, 1.45 * style.lintel_size, style.overhang_depth))
	# Jambs on both sides: tall rocks standing on the floor against the wall.
	# Their inner faces keep clear of the opening.
	for sign: float in [-1.0, 1.0]:
		var inner := sign * hw * (1.0 - style.jamb_inset)
		rocks.append(_slab(_rng.randi_range(0, 1), inner, sign, -0.3, _rng.randf_range(1.05, 1.3) * style.jamb_size, 1.0))
	# Slabs around the outline hide the edge of the rock skin and break the
	# regular arch. Each one is centered a little outside the outline.
	for step in 6:
		var j := int(round(lerpf(3.0, CaveEntrance.ARCH_SEGMENTS - 3.0, (step + _rng.randf_range(0.2, 0.8)) / 6.0)))
		var at := e.profile[j] + e.outline_normal(j) * _rng.randf_range(1.3, 2.2)
		var scale := _rng.randf_range(0.8, 1.2) * style.jamb_size
		var variety := _rng.randi_range(0, 1)
		var half_height := (load(FACE_ROCKS[variety]) as Mesh).get_aabb().size.y * scale * 0.5
		# Not into the opening: keep the base above the outline top at that x.
		var base := maxf(at.y - half_height, -0.3)
		if absf(at.x) < hw * 0.9:
			base = maxf(base, e.top_at(at.x) + 0.1)
		rocks.append(_slab(variety, at.x, 0.0, base, scale, _rng.randf_range(0.3, 0.9)))
	# Smaller angular rocks at the foot of the corridor flanks.
	for sign: float in [-1.0, 1.0]:
		for k in 2:
			rocks.append(_foot_rock(sign * (hw + _rng.randf_range(0.9, 1.7)), 1.2 + k * 2.4 + _rng.randf_range(-0.4, 0.4), _rng.randf_range(0.45, 0.7)))


## A face rock with its base at height y of the opening plane, standing out of
## the wall by `stand_out` meters. With `side` +1 or -1 its inner face is at
## lateral `x` and it extends away from the opening; with 0 `x` is its center.
## `scale` is its size relative to the original (about 5 m wide).
func _slab(variety: int, x: float, side: float, y: float, scale: float, stand_out: float) -> CaveDressing.Piece:
	var piece := CaveDressing.Piece.new()
	piece.mesh_path = FACE_ROCKS[variety]
	var mesh := load(piece.mesh_path) as Mesh
	var aabb := mesh.get_aabb()
	# The scans are thin shells: the visible front is on local +Z (leaning
	# back toward -Z). Point it out of the wall and bury the back in it.
	var yaw_face := atan2(entrance.out.x, entrance.out.z)
	var yaw_offset := _rng.randf_range(-0.3, 0.3)
	var yaw := yaw_face + yaw_offset
	var tilt := Basis(Vector3.RIGHT, _rng.randf_range(-0.06, 0.06)) * Basis(Vector3.FORWARD, _rng.randf_range(-0.06, 0.06))
	var basis := Basis(Vector3.UP, yaw) * tilt * Basis.from_scale(Vector3.ONE * scale)
	var half_x := (absf(cos(yaw_offset)) * aabb.size.x + absf(sin(yaw_offset)) * aabb.size.z) * scale * 0.5
	var center_x := x + side * half_x
	# The wall passes where it passes at mid height of the rock.
	var mid := maxf(y, 0.0) + aabb.size.y * scale * 0.5
	var u := entrance.face_u(center_x, mid) + stand_out - aabb.size.z * scale * 0.5
	var at := entrance.mouth + entrance.right * center_x + entrance.out * u + Vector3.UP * y
	var pivot := Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
	piece.transform = Transform3D(basis, at - basis * pivot)
	return piece


## A small face rock on the ground at lateral x, `u` meters out of the
## opening, sunk a little.
func _foot_rock(x: float, u: float, scale: float) -> CaveDressing.Piece:
	var piece := CaveDressing.Piece.new()
	piece.mesh_path = FACE_ROCKS[1]
	var mesh := load(piece.mesh_path) as Mesh
	var aabb := mesh.get_aabb()
	var basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)) * Basis(Vector3.RIGHT, _rng.randf_range(-0.2, 0.2)) * Basis.from_scale(Vector3.ONE * scale)
	var ground_y := entrance.mouth.y + entrance.height_rel(u, x)
	var at := entrance.mouth + entrance.right * x + entrance.out * u
	at.y = ground_y - aabb.size.y * scale * 0.3
	var pivot := Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
	piece.transform = Transform3D(basis, at - basis * pivot)
	return piece

#endregion


#region Plants

func _build_ferns() -> void:
	var e := entrance
	for k in e.style.ferns:
		var side := 1.0 if k % 2 == 0 else -1.0
		var x := side * (e.half_width * 0.75 + _rng.randf_range(0.2, e.style.corridor_margin + 1.4))
		var u := _rng.randf_range(-0.2, 7.0)
		var at := e.mouth + e.right * x + e.out * u
		at.y = e.mouth.y + e.height_rel(u, x) - 0.03
		var basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * _rng.randf_range(e.style.fern_scale_min, e.style.fern_scale_max))
		var mesh_path := FERNS[_rng.randi_range(0, FERNS.size() - 1)]
		if not ferns.has(mesh_path):
			ferns[mesh_path] = []
		ferns[mesh_path].append(Transform3D(basis, at))


## Roots hanging inside the opening from its top edge, and some running down
## the wall above it.
func _build_roots() -> void:
	var e := entrance
	var soup := CaveProps.Soup.new()
	var count := e.style.roots
	for k in count:
		var x := _rng.randf_range(-0.85, 0.85) * e.half_width
		var top := e.top_at(x)
		if top < 1.0:
			continue
		var length := e.style.root_length * _rng.randf_range(0.45, 1.0)
		var u := e.face_u(x, top) - 0.25
		var points := PackedVector3Array()
		var sway := Vector2(_rng.randf_range(-0.3, 0.3), _rng.randf_range(0.0, 0.4))
		var steps := 7
		for i in steps:
			var t := float(i) / (steps - 1)
			var p := e.mouth + e.right * (x + sway.x * t * t + sin(t * 5.0 + k) * 0.06) + e.out * (u + sway.y * t * t)
			p.y = e.mouth.y + top + 0.1 - length * t
			points.append(p)
		CaveProps.add_root(soup, points, e.style.root_radius * _rng.randf_range(0.5, 0.9))
	# Roots running down the wall, over the skin and into the opening.
	for k in maxi(count / 2, 0):
		var x := _rng.randf_range(-0.9, 0.9) * e.half_width
		var top := e.top_at(x)
		if top < 1.0:
			continue
		var y_start := top + _rng.randf_range(1.8, 3.2)
		var y_end := top - _rng.randf_range(0.3, 1.2)
		var points := PackedVector3Array()
		var steps := 9
		for i in steps:
			var t := float(i) / (steps - 1)
			var xs := x + sin(t * 4.0 + k * 1.7) * 0.25
			var ys := lerpf(y_start, y_end, t)
			var p := e.on_face(xs, ys)
			p += e.ground_normal(p) * 0.1
			points.append(p)
		CaveProps.add_root(soup, points, e.style.root_radius * _rng.randf_range(0.6, 1.0))
	if not soup.is_empty():
		roots = soup.to_mesh()

#endregion
