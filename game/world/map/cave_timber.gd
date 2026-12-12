class_name CaveTimber
extends RefCounted
## The old shoring of a timbered opening: two posts, a lintel and a brace, set
## just inside the opening, none of them quite straight. `mesh` is one surface;
## `posts` are the boxes (transform, size) that collide with soldiers. The
## lintel is above head height and has no collision.

## A post as a collision box, in world space.
class Post:
	var transform := Transform3D.IDENTITY
	var size := Vector3.ONE


var mesh: ArrayMesh
var posts: Array[Post] = []
## Where the frame stands, for the tests: lateral position of the posts and
## the height under the lintel.
var post_x := 0.0
var clear_height := 0.0


func _init(e: CaveEntrance, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var style := e.style
	var size := style.timber_post
	# Each post stands against the wall of its side, `timber_gap` from it, at
	# the height of the opening where the posts stand.
	var edge_l := e.edge_at(-1.0, 1.5)
	var edge_r := e.edge_at(1.0, 1.5)
	post_x = minf(edge_l, edge_r) - style.timber_gap - size * 0.5
	var side_top := minf(e.top_at(edge_r - 0.4), e.top_at(-edge_l + 0.4))
	var lintel_y := clampf(side_top - 0.45, 2.8, e.height * 0.9)
	clear_height = lintel_y - size * 0.5
	# The frame stands where the wall reaches the lintel, a little behind it.
	var u := e.face_u(0.0, lintel_y + 0.4) - 0.35
	var soup := CaveProps.Soup.new()
	var lean := deg_to_rad(style.timber_lean)
	for sign: float in [-1.0, 1.0]:
		var roll := rng.randf_range(-lean, lean)
		var pitch := rng.randf_range(-lean * 0.5, lean * 0.5)
		var side_edge := edge_r if sign > 0.0 else edge_l
		var x := sign * (side_edge - style.timber_gap - size * 0.5) + rng.randf_range(-0.06, 0.06)
		var bottom := _at(e, x, -0.35, u)
		var top := _at(e, x + tan(roll) * lintel_y, lintel_y + 0.3, u + tan(pitch) * lintel_y)
		CaveProps.add_beam(soup, bottom, top, size, rng)
		var centre := (bottom + top) * 0.5
		var length := bottom.distance_to(top)
		var basis := Basis.looking_at(top - bottom, Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5)
		var post := Post.new()
		post.transform = Transform3D(basis, centre)
		post.size = Vector3(size, length, size)
		posts.append(post)
	# Lintel: wider than the opening so that its ends sink into the walls, and
	# canted a few degrees.
	var cant := rng.randf_range(-1.0, 1.0) * lean * 1.4
	var half := maxf(edge_l, edge_r) + 0.9
	CaveProps.add_beam(soup, _at(e, -half, lintel_y - sin(cant) * half, u), _at(e, half, lintel_y + sin(cant) * half, u), size * 1.15, rng)
	# Brace from one post up to the lintel.
	var braced := 1.0 if rng.randf() < 0.5 else -1.0
	var brace_x := (edge_r if braced > 0.0 else edge_l) - style.timber_gap - size * 0.5
	CaveProps.add_beam(soup, _at(e, braced * (brace_x - 0.1), lintel_y - 1.25, u + 0.05), _at(e, braced * (brace_x - 1.25), lintel_y - 0.1, u + 0.05), size * 0.7, rng)
	mesh = soup.to_mesh()


## World position of the point (x, y) of the opening plane, `u` out from it.
static func _at(e: CaveEntrance, x: float, y: float, u: float) -> Vector3:
	return e.mouth + e.right * x + e.out * u + Vector3.UP * y
