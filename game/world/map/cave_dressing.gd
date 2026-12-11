class_name CaveDressing
extends RefCounted
## Sets boulders on the ground around each cave opening, three on each side.
## They hide the edge of the tunnel lip and the cut in the terrain, and keep the
## opening itself clear.

## Large boulders (sides) and smaller ones (top, filling).
const LARGE_ROCKS: Array[String] = [
	"res://assets/models/rocks/moss_set_01_0.res",
	"res://assets/models/rocks/moss_set_01_1.res",
	"res://assets/models/rocks/moss_set_01_3.res",
	"res://assets/models/rocks/moss_set_01_4.res",
	"res://assets/models/rocks/moss_set_01_5.res",
]
const SMALL_ROCKS: Array[String] = [
	"res://assets/models/rocks/moss_set_01_2.res",
	"res://assets/models/rocks/moss_set_02_0.res",
	"res://assets/models/rocks/moss_set_02_3.res",
	"res://assets/models/rocks/moss_set_02_4.res",
	"res://assets/models/rocks/moss_set_02_6.res",
]
## Space kept free on each side of the opening, in meters.
const CLEARANCE := 0.2

## One placed rock: its mesh and transform (uniform scale).
class Piece:
	var mesh_path := ""
	var transform := Transform3D.IDENTITY


var _rng := RandomNumberGenerator.new()


func _init(seed: int) -> void:
	_rng.seed = seed


## Pieces for every opening of `path`. `ground` maps a world (x, z) to the
## terrain height.
func dress(path: CavePath, ground: Callable) -> Array[Piece]:
	var pieces: Array[Piece] = []
	var ends: Array[int] = [0]
	if path.open_end:
		ends.append(1)
	for end in ends:
		var size := path.at(0.0 if end == 0 else path.length)
		var mouth := path.mouth(end)
		var out2 := path.outward(end)
		var out := Vector3(out2.x, 0.0, out2.y)
		var side := Vector3.UP.cross(out)
		var width := size.y
		for sign: float in [-1.0, 1.0]:
			var lateral := side * sign
			# A large boulder at the foot of the opening, a second one set into
			# the slope, a smaller one further out to the side.
			pieces.append(_beside(LARGE_ROCKS, mouth, lateral, out, width, 0.4, _rng.randf_range(1.9, 2.4), ground))
			pieces.append(_beside(LARGE_ROCKS, mouth, lateral, out, width + 1.5, -1.0, _rng.randf_range(1.6, 2.0), ground))
			pieces.append(_beside(SMALL_ROCKS, mouth, lateral, out, width + 3.5, 1.8, _rng.randf_range(1.4, 1.9), ground))
	return pieces


## A rock on the ground beside the opening: its inner side `width` / 2 from the
## tunnel axis, `forward` meters out of the cave.
func _beside(rocks: Array[String], mouth: Vector3, lateral: Vector3, out: Vector3, width: float,
		forward: float, scale: float, ground: Callable) -> Piece:
	var piece := Piece.new()
	piece.mesh_path = rocks[_rng.randi_range(0, rocks.size() - 1)]
	var mesh := load(piece.mesh_path) as Mesh
	var yaw := _rng.randf_range(0.0, TAU)
	var half := _half_extent(mesh, yaw, lateral) * scale
	var at := mouth + lateral * (width * 0.5 + CLEARANCE + half) + out * forward
	# Lowest ground under the rock, then sunk by a quarter of its height.
	var floor_y: float = ground.call(Vector2(at.x, at.z))
	for k in 4:
		var probe := at + Basis(Vector3.UP, k * PI * 0.5) * (lateral * half * 0.7)
		floor_y = minf(floor_y, ground.call(Vector2(probe.x, probe.z)))
	at.y = floor_y - mesh.get_aabb().size.y * scale * 0.25
	piece.transform = _seated(mesh, at, scale, yaw)
	return piece


## Transform putting the center of the mesh base at `at`.
static func _seated(mesh: Mesh, at: Vector3, scale: float, yaw: float) -> Transform3D:
	var aabb := mesh.get_aabb()
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale)
	var pivot := Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
	return Transform3D(basis, at - basis * pivot)


## Half size of the mesh along `direction` once turned by `yaw` (unscaled).
static func _half_extent(mesh: Mesh, yaw: float, direction: Vector3) -> float:
	var half := mesh.get_aabb().size * 0.5
	var basis := Basis(Vector3.UP, yaw)
	return absf(basis.x.dot(direction)) * half.x + absf(basis.z.dot(direction)) * half.z
