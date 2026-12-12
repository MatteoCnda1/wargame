class_name CaveEntrance
extends RefCounted
## One opening of a cave with a CaveStyle: where it is, the irregular outline of
## the opening, and where the terrain wall (the "face") passes in front of it.
##
## Frame: `mouth` is the middle of the floor at the opening, `out` points out of
## the tunnel (horizontal), `right` is the lateral axis the tunnel rings use. A
## point of the opening plane is (x, y): x along `right`, y above the floor. The
## face is the terrain surface: the opening is where the tunnel cross section
## cuts through it, so for every (x, y) there is a distance `u` along `out`
## (negative inside the hill) at which the terrain reaches that height.

## Rings of the opening outline (the tunnel arch uses the same count).
const ARCH_SEGMENTS := 28
## How far the face is searched for, along the axis, and the step.
const FACE_FROM := -16.0
const FACE_TO := 3.0
const FACE_STEP := 0.25

var style: CaveStyle
var end := 0
var cave_index := 0
var mouth := Vector3.ZERO
var out := Vector3.FORWARD
var right := Vector3.RIGHT
var half_width := 3.0
var height := 4.5
## Outline of the opening, from the right end of the floor over the top to the
## left end (ARCH_SEGMENTS + 1 points of (x, y)).
var profile := PackedVector2Array()
## Map (x, z) -> terrain height, valid once the terrain is final.
var ground := Callable()
## Set by the terrain builder: how far in from the opening the wall reaches
## (horizontal).
var face_depth := 0.0
## How far the opening is set back into the hill from the point where the
## tunnel path meets the hillside (meters along the path), the path sample at
## the opening, and the point where the path meets the hillside.
var recess := 0.0
var sample := 0
var daylight := Vector3.ZERO

var _noise := FastNoiseLite.new()


## `recess` is the distance, along the path, from its end to the plane of the
## opening: the tunnel mesh starts there, the trench leads to it.
func _init(path: CavePath, end_index: int, cave_style: CaveStyle, seed: int, ground_height: Callable, set_back := 0.0) -> void:
	style = cave_style
	end = end_index
	ground = ground_height
	recess = set_back
	daylight = path.mouth(end)
	sample = path.recessed_index(end, recess)
	mouth = path.positions[sample]
	var o := path.outward_at(sample, end)
	out = Vector3(o.x, 0.0, o.y)
	right = CaveEntrance.right_of(path, sample)
	half_width = path.widths[sample] * 0.5
	height = path.heights[sample]
	_noise.seed = seed + end * 7919
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	for j in ARCH_SEGMENTS + 1:
		profile.append(arch_point(PI * float(j) / ARCH_SEGMENTS))


## Lateral axis of the tunnel rings at sample k (x east, z south: the right of
## (dx, dz) is (-dz, dx)).
static func right_of(path: CavePath, k: int) -> Vector3:
	var a := path.positions[maxi(k - 1, 0)]
	var b := path.positions[mini(k + 1, path.positions.size() - 1)]
	var forward := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	return Vector3(-forward.z, 0.0, forward.x)


#region Outline

## Point (x, y) of the opening outline at angle theta (0 = right end of the
## floor, PI = left end). A flatter or squarer arch than the tunnel's, one side
## higher than the other, and an uneven lintel.
func arch_point(theta: float) -> Vector2:
	var c := cos(theta)
	var s := sin(theta)
	var power := style.arch_power
	var x := signf(c) * pow(absf(c), 2.0 / power) * half_width
	var y := pow(s, 2.0 / power) * height
	y *= 1.0 + style.tilt * c
	# Smooth noise along the arch, none where the walls meet the floor.
	var edge := smoothstep(0.0, 0.3, s)
	var n := _noise.get_noise_1d(theta * style.roughness_frequency)
	var m := _noise.get_noise_1d(theta * style.roughness_frequency + 100.0)
	y += n * style.roughness * height * 1.4 * edge * s
	x += m * style.roughness * half_width * 0.9 * edge * c
	return Vector2(x, maxf(y, 0.0))


func top_height() -> float:
	var top := 0.0
	for p in profile:
		top = maxf(top, p.y)
	return top


## Height of the opening at lateral x: the highest y inside the outline, 0 when
## x lies outside it.
func top_at(x: float) -> float:
	var y := top_height()
	while y > 0.0:
		if contains(x, y):
			return y
		y -= 0.05
	return 0.0


## Lateral position of the outline on one `side` (-1 left, +1 right) at height
## y: how far the opening reaches on that side (0 when it does not reach y).
func edge_at(side: float, y: float) -> float:
	var x := 0.0
	var found := 0.0
	while x <= half_width * 1.4:
		if contains(side * x, y):
			found = x
		x += 0.05
	return found


## Half width of the opening at height y (0 when the outline does not reach it).
func half_at(y: float) -> float:
	var x := half_width * 1.2
	while x > 0.0:
		if contains(x, y) and contains(-x, y):
			return x
		x -= 0.05
	return 0.0


func max_half_width() -> float:
	var w := 0.0
	for p in profile:
		w = maxf(w, absf(p.x))
	return w


## True when (x, y) is inside the outline (the floor line closes it).
func contains(x: float, y: float) -> bool:
	if y < 0.0:
		return false
	var inside := false
	var n := profile.size()
	var j := n - 1
	for i in n:
		var a := profile[i]
		var b := profile[j]
		if (a.y > y) != (b.y > y) and x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x:
			inside = not inside
		j = i
	return inside


## Width of the rock skin around the opening at outline point j.
func skin_width(j: int) -> float:
	var base := lerpf(style.skin_side, style.skin_top, sin(PI * float(j) / ARCH_SEGMENTS))
	return base * (1.0 + style.skin_irregularity * _noise.get_noise_1d(float(j) * 0.55 + 300.0))


## Outline normal at point j, pointing out of the opening, in the (x, y) plane.
func outline_normal(j: int) -> Vector2:
	var a := profile[maxi(j - 1, 0)]
	var b := profile[mini(j + 1, profile.size() - 1)]
	var t := (b - a).normalized()
	# The outline runs from right to left over the top: counter-clockwise, so the
	# outside is on the right of the direction of travel.
	var normal := Vector2(t.y, -t.x)
	# At the floor the normal must point sideways, not down.
	return normal.normalized()


## Distance from (x, y) to the outline of the opening.
func distance_to_outline(x: float, y: float) -> float:
	var best := INF
	for j in profile.size() - 1:
		best = minf(best, _distance_to_segment(Vector2(x, y), profile[j], profile[j + 1]))
	return best


## True when (x, y) is inside the opening or inside the rock skin around it.
func covered(x: float, y: float) -> bool:
	if contains(x, y):
		return true
	var best := INF
	var width := 0.0
	var n := profile.size()
	for j in n:
		var a := profile[j]
		var b := profile[mini(j + 1, n - 1)]
		var d := _distance_to_segment(Vector2(x, y), a, b)
		if d < best:
			best = d
			width = skin_width(j)
	# The floor line is the lower edge of the skin: nothing below it.
	return y >= -0.1 and best <= width


static func _distance_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)

#endregion


#region Face

## Terrain height above the floor at (u, x) in the frame of the opening.
func height_rel(u: float, x: float) -> float:
	var p := mouth + out * u + right * x
	return float(ground.call(Vector2(p.x, p.z))) - mouth.y


## Distance along `out` at which the terrain wall passes at lateral x and height
## y above the floor: the first place, walking out of the hill, where the
## ground is at or below that height.
func face_u(x: float, y: float) -> float:
	var target := y + 0.05
	var prev_u := FACE_FROM
	var prev_h := height_rel(FACE_FROM, x)
	var steps := int((FACE_TO - FACE_FROM) / FACE_STEP)
	for k in range(1, steps + 1):
		var u := FACE_FROM + k * FACE_STEP
		var h := height_rel(u, x)
		if h <= target:
			var t := (prev_h - target) / maxf(prev_h - h, 0.0001)
			return lerpf(prev_u, u, clampf(t, 0.0, 1.0))
		prev_u = u
		prev_h = h
	return FACE_TO


## World position of the point (x, y) of the opening plane, on the face.
func on_face(x: float, y: float) -> Vector3:
	var u := face_u(x, y)
	return mouth + out * u + right * x + Vector3.UP * y


## Surface normal of the terrain at a world position (pointing up and out).
func ground_normal(p: Vector3) -> Vector3:
	var e := 0.5
	var dx := float(ground.call(Vector2(p.x + e, p.z))) - float(ground.call(Vector2(p.x - e, p.z)))
	var dz := float(ground.call(Vector2(p.x, p.z + e))) - float(ground.call(Vector2(p.x, p.z - e)))
	return Vector3(-dx, 2.0 * e, -dz).normalized()


## `p` pushed back into the hill, along the axis, if it is outside the face.
func clamp_to_face(p: Vector3) -> Vector3:
	var rel := p - mouth
	var x := rel.dot(right)
	var u := rel.dot(out)
	var limit := face_u(x, maxf(rel.y, 0.0))
	if u > limit:
		return p - out * (u - limit)
	return p

## `p` moved along the axis onto the face, whether it is inside or outside it.
func snap_to_face(p: Vector3) -> Vector3:
	var rel := p - mouth
	var limit := face_u(rel.dot(right), maxf(rel.y, 0.0))
	return p + out * (limit - rel.dot(out))

#endregion
