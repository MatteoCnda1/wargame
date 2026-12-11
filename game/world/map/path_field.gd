class_name PathField
extends RefCounted
## Distance field around a smoothed polyline, rasterized on the map grid (1 px = 1 m).
## For every pixel within `reach` of the curve it stores the distance to the curve,
## the signed lateral offset (positive on the right side, x east / z south) and the
## distance along the curve. Other pixels keep INF as distance.

var size: int
var origin: Vector2
var curve := PackedVector2Array()
## Distance along the curve at each curve point.
var cumulative := PackedFloat32Array()
var length := 0.0
var distance := PackedFloat32Array()
var lateral := PackedFloat32Array()
var along := PackedFloat32Array()


func _init(points: PackedVector2Array, grid_size: int, grid_origin: Vector2, reach: float, step: float = 2.0) -> void:
	size = grid_size
	origin = grid_origin
	curve = catmull_rom(points, step)
	cumulative.resize(curve.size())
	for i in range(1, curve.size()):
		cumulative[i] = cumulative[i - 1] + curve[i].distance_to(curve[i - 1])
	length = cumulative[cumulative.size() - 1] if curve.size() > 0 else 0.0
	distance.resize(size * size)
	distance.fill(INF)
	lateral.resize(size * size)
	along.resize(size * size)
	_rasterize(reach)


## Position and right-hand normal at a distance along the curve.
func sample(at: float) -> Array[Vector2]:
	var i := _segment_at(at)
	var a := curve[i]
	var b := curve[i + 1]
	var seg := b - a
	var t := clampf((at - cumulative[i]) / maxf(seg.length(), 0.0001), 0.0, 1.0)
	var dir := seg.normalized()
	return [a.lerp(b, t), Vector2(-dir.y, dir.x)]


## Distance along the curve of the point closest to `p` (brute force, for setup only).
func project(p: Vector2) -> float:
	var best := INF
	var best_along := 0.0
	for i in curve.size() - 1:
		var a := curve[i]
		var seg := curve[i + 1] - a
		var t := clampf((p - a).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
		var d := p.distance_squared_to(a + seg * t)
		if d < best:
			best = d
			best_along = cumulative[i] + t * seg.length()
	return best_along


func index_of(world: Vector2) -> int:
	var ix := int(world.x - origin.x)
	var iz := int(world.y - origin.y)
	if ix < 0 or iz < 0 or ix >= size or iz >= size:
		return -1
	return iz * size + ix


func _segment_at(at: float) -> int:
	var lo := 0
	var hi := curve.size() - 2
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if cumulative[mid] <= at:
			lo = mid
		else:
			hi = mid - 1
	return lo


func _rasterize(reach: float) -> void:
	for i in curve.size() - 1:
		var a := curve[i]
		var b := curve[i + 1]
		var seg := b - a
		var seg_len := seg.length()
		if seg_len < 0.0001:
			continue
		var dir := seg / seg_len
		var normal := Vector2(-dir.y, dir.x)
		var base_along := cumulative[i]
		var first := i == 0
		var last := i == curve.size() - 2
		var x0 := maxi(int(floorf(minf(a.x, b.x) - reach - origin.x)), 0)
		var x1 := mini(int(ceilf(maxf(a.x, b.x) + reach - origin.x)), size - 1)
		var z0 := maxi(int(floorf(minf(a.y, b.y) - reach - origin.y)), 0)
		var z1 := mini(int(ceilf(maxf(a.y, b.y) + reach - origin.y)), size - 1)
		for iz in range(z0, z1 + 1):
			var pz := origin.y + iz
			var row := iz * size
			for ix in range(x0, x1 + 1):
				var px := origin.x + ix
				var rx := px - a.x
				var rz := pz - a.y
				var t := rx * dir.x + rz * dir.y
				# Beyond the ends, extend the end segments straight so the field
				# keeps a clean lateral offset instead of a round cap.
				if t < 0.0 and not first:
					t = 0.0
				elif t > seg_len and not last:
					t = seg_len
				var qx := rx - dir.x * t
				var qz := rz - dir.y * t
				var lat := qx * normal.x + qz * normal.y
				var d := absf(lat)
				if t < 0.0:
					d = sqrt(lat * lat + t * t)
				elif t > seg_len:
					d = sqrt(lat * lat + (t - seg_len) * (t - seg_len))
				else:
					d = sqrt(qx * qx + qz * qz)
				if d > reach:
					continue
				var idx := row + ix
				if d < distance[idx]:
					distance[idx] = d
					lateral[idx] = lat
					along[idx] = base_along + t


## Uniform Catmull-Rom through `points`, resampled roughly every `step` meters.
static func catmull_rom(points: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := points.size()
	if count < 2:
		return points.duplicate()
	for i in count - 1:
		var p0 := points[maxi(i - 1, 0)]
		var p1 := points[i]
		var p2 := points[i + 1]
		var p3 := points[mini(i + 2, count - 1)]
		var steps := maxi(int(ceilf(p1.distance_to(p2) / step)), 1)
		for s in steps:
			var t := float(s) / steps
			var t2 := t * t
			var t3 := t2 * t
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	out.append(points[count - 1])
	return out
