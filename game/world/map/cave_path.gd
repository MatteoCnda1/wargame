class_name CavePath
extends RefCounted
## A MapCave resolved in world space: floor centerline resampled every meter, with
## the tunnel width and height at each sample. Distances are horizontal, so they
## match the `along` values of the 2D PathField built from the same samples.

var positions := PackedVector3Array()
var widths := PackedFloat32Array()
var heights := PackedFloat32Array()
var cumulative := PackedFloat32Array()
var length := 0.0
var open_end := true
var field: PathField


func _init(cave: MapCave, ground_y: float, grid_size: int, grid_origin: Vector2, reach: float) -> void:
	var count := cave.points.size()
	assert(count >= 2 and cave.widths.size() == count and cave.heights.size() == count)
	open_end = cave.open_end
	var ctrl := PackedVector3Array()
	for p in cave.points:
		ctrl.append(Vector3(p.x, ground_y + p.y, p.z))
	for i in count - 1:
		var p0 := ctrl[maxi(i - 1, 0)]
		var p1 := ctrl[i]
		var p2 := ctrl[i + 1]
		var p3 := ctrl[mini(i + 2, count - 1)]
		var steps := maxi(int(ceilf(Vector2(p1.x, p1.z).distance_to(Vector2(p2.x, p2.z)))), 1)
		for s in steps:
			var t := float(s) / steps
			_append(_catmull(p0, p1, p2, p3, t), cave.widths[i], cave.widths[i + 1], cave.heights[i], cave.heights[i + 1], t)
	_append(ctrl[count - 1], cave.widths[count - 1], cave.widths[count - 1], cave.heights[count - 1], cave.heights[count - 1], 0.0)
	var flat := PackedVector2Array()
	for p in positions:
		flat.append(Vector2(p.x, p.z))
	cumulative.resize(positions.size())
	for i in range(1, positions.size()):
		cumulative[i] = cumulative[i - 1] + flat[i].distance_to(flat[i - 1])
	length = cumulative[cumulative.size() - 1]
	field = PathField.new(flat, grid_size, grid_origin, reach, 1.0)


## Floor height, width and height of the tunnel at a horizontal distance along it.
func at(along: float) -> Vector3:
	var a := clampf(along, 0.0, length)
	var lo := 0
	var hi := cumulative.size() - 2
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if cumulative[mid] <= a:
			lo = mid
		else:
			hi = mid - 1
	var seg := maxf(cumulative[lo + 1] - cumulative[lo], 0.0001)
	var t := clampf((a - cumulative[lo]) / seg, 0.0, 1.0)
	return Vector3(
		lerpf(positions[lo].y, positions[lo + 1].y, t),
		lerpf(widths[lo], widths[lo + 1], t),
		lerpf(heights[lo], heights[lo + 1], t))


## Horizontal distance to the nearest opening.
func from_mouth(along: float) -> float:
	return minf(along, length - along) if open_end else along


## Horizontal direction pointing out of the tunnel at the start (0) or end (1).
func outward(end: int) -> Vector2:
	return outward_at(0 if end == 0 else positions.size() - 1, end)


## Same, at sample `k`: from the sample three meters further in to `k`.
func outward_at(k: int, end: int) -> Vector2:
	var n := positions.size()
	var a := positions[k]
	var b := positions[mini(k + 3, n - 1)] if end == 0 else positions[maxi(k - 3, 0)]
	return Vector2(a.x - b.x, a.z - b.z).normalized()


func mouth(end: int) -> Vector3:
	return positions[0] if end == 0 else positions[positions.size() - 1]


## Index of the sample closest to a horizontal distance along the tunnel.
func index_at(along: float) -> int:
	var a := clampf(along, 0.0, length)
	var lo := 0
	var hi := cumulative.size() - 1
	while lo < hi:
		var mid := (lo + hi) >> 1
		if cumulative[mid] < a:
			lo = mid + 1
		else:
			hi = mid
	if lo > 0 and absf(cumulative[lo - 1] - a) < absf(cumulative[lo] - a):
		return lo - 1
	return lo


## Sample of the opening `end` once the opening is set back by `recess` meters
## into the hill.
func recessed_index(end: int, recess: float) -> int:
	return index_at(recess) if end == 0 else index_at(length - recess)


## Floor height `steps` samples out of sample `k`, toward the opening `end`
## (clamped to the ends of the path).
func floor_toward(k: int, end: int, steps: int) -> float:
	var i := clampi(k - steps if end == 0 else k + steps, 0, positions.size() - 1)
	return positions[i].y


func _append(p: Vector3, w0: float, w1: float, h0: float, h1: float, t: float) -> void:
	var s := smoothstep(0.0, 1.0, t)
	positions.append(p)
	widths.append(lerpf(w0, w1, s))
	heights.append(lerpf(h0, h1, s))


static func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
