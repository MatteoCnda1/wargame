class_name CaveTimber
extends RefCounted
## The old shoring of a timbered opening: two posts, a lintel and a brace, set
## just inside the opening, none of them quite straight. `mesh` is one surface;
## `posts` are the boxes (transform, size) that collide with soldiers. The
## lintel is above head height and has no collision.

var mesh: ArrayMesh
## Each entry: {"transform": Transform3D, "size": Vector3} in world space.
var posts: Array[Dictionary] = []
## Where the frame stands, for the tests: lateral position of the posts and
## the height under the lintel.
var post_x := 0.0
var clear_height := 0.0


func _init(e: CaveEntrance, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var style := e.style
	var size := style.timber_post
	post_x = e.half_width * 0.9
	var side_top := minf(e.top_at(post_x), e.top_at(-post_x))
	var lintel_y := clampf(side_top - 0.45, 2.8, e.height * 0.9)
	clear_height = lintel_y - size * 0.5
	# The frame stands where the wall reaches the lintel, a little behind it.
	var u := e.face_u(0.0, lintel_y + 0.4) - 0.35
	var soup := CaveProps.Soup.new()
	var lean := deg_to_rad(style.timber_lean)
	for sign: float in [-1.0, 1.0]:
		var roll := rng.randf_range(-lean, lean)
		var pitch := rng.randf_range(-lean * 0.5, lean * 0.5)
		var x := sign * post_x + rng.randf_range(-0.12, 0.12)
		var bottom := _at(e, x, -0.35, u)
		var top := _at(e, x + tan(roll) * lintel_y, lintel_y + 0.3, u + tan(pitch) * lintel_y)
		CaveProps.add_beam(soup, bottom, top, size, rng)
		var centre := (bottom + top) * 0.5
		var length := bottom.distance_to(top)
		var basis := Basis.looking_at(top - bottom, Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5)
		posts.append({"transform": Transform3D(basis, centre), "size": Vector3(size, length, size)})
	# Lintel: wider than the opening so that its ends sink into the walls, and
	# canted a few degrees.
	var cant := rng.randf_range(-1.0, 1.0) * lean * 1.4
	var half := post_x + 0.9
	CaveProps.add_beam(soup, _at(e, -half, lintel_y - sin(cant) * half, u), _at(e, half, lintel_y + sin(cant) * half, u), size * 1.15, rng)
	# Brace from one post up to the lintel.
	var braced := 1.0 if rng.randf() < 0.5 else -1.0
	CaveProps.add_beam(soup, _at(e, braced * (post_x - 0.1), lintel_y - 1.25, u + 0.05), _at(e, braced * (post_x - 1.25), lintel_y - 0.1, u + 0.05), size * 0.7, rng)
	mesh = soup.to_mesh()


## World position of the point (x, y) of the opening plane, `u` out from it.
static func _at(e: CaveEntrance, x: float, y: float, u: float) -> Vector3:
	return e.mouth + e.right * x + e.out * u + Vector3.UP * y
