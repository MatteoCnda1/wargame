class_name RiverCourse
extends RefCounted
## The real course of a map's river as the sound system needs it: the same smoothed centre line as the terrain and the
## water mesh (PathField.catmull_rom), and the depth along it (the fords are shallow: that is where the water runs white).
## Built from the MapRiver of the layout, no physics and no rendering.

## Step (m) of the centre line, the same as the terrain builder's.
const STEP: float = 3.0

var river: MapRiver
var curve: PackedVector2Array
var cumulative: PackedFloat32Array
var length: float = 0.0
## Distance along the river of the middle of each ford.
var ford_along: PackedFloat32Array = PackedFloat32Array()


func _init(map_river: MapRiver) -> void:
	river = map_river
	if river == null or river.points.size() < 2:
		curve = PackedVector2Array()
		cumulative = PackedFloat32Array()
		return
	# A 1 x 1 field only builds the curve, with the code that built the terrain and the water.
	var field := PathField.new(river.points, 1, Vector2.ZERO, 0.0, STEP)
	curve = field.curve
	cumulative = field.cumulative
	length = field.length
	for ford in river.fords:
		ford_along.append(field.project(ford.position))


func is_valid() -> bool:
	return curve.size() >= 2


## Depth (m) of the water at a distance along the river: the river's depth, less in a ford (TerrainBuilder._river_depth).
func depth_at(along: float) -> float:
	var depth := river.depth
	for k in ford_along.size():
		var ford := river.fords[k]
		var t := 1.0 - smoothstep(ford.length * 0.5, ford.length * 0.5 + 10.0, absf(along - ford_along[k]))
		depth = lerpf(depth, ford.depth, t)
	return depth


## 0 (deep, calm flow) to 1 (shallow, white water) from the depth.
func turbulence_at(along: float, rapids_depth: float, calm_depth: float) -> float:
	var depth := depth_at(along)
	return 1.0 - clampf((depth - rapids_depth) / maxf(0.01, calm_depth - rapids_depth), 0.0, 1.0)


## Where a position (x, z) falls on the centre line: the distance along it, the nearest point and how far it is.
class Nearest extends RefCounted:
	var along: float = 0.0
	var point := Vector2.ZERO
	var distance: float = INF


## Nearest point of the centre line to a position (x, z).
func nearest(p: Vector2) -> Nearest:
	var best := INF
	var best_along := 0.0
	var best_point := Vector2.ZERO
	for i in curve.size() - 1:
		var a := curve[i]
		var seg := curve[i + 1] - a
		var t := clampf((p - a).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
		var q := a + seg * t
		var d := p.distance_squared_to(q)
		if d < best:
			best = d
			best_along = cumulative[i] + t * seg.length()
			best_point = q
	var out := Nearest.new()
	out.along = best_along
	out.point = best_point
	out.distance = sqrt(best)
	return out


## Point of the centre line at a distance along it (clamped to the ends).
func point_at(along: float) -> Vector2:
	if curve.size() < 2:
		return Vector2.ZERO
	along = clampf(along, 0.0, length)
	var lo := 0
	var hi := curve.size() - 2
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if cumulative[mid] <= along:
			lo = mid
		else:
			hi = mid - 1
	var a := curve[lo]
	var b := curve[lo + 1]
	var seg_len := maxf(cumulative[lo + 1] - cumulative[lo], 0.0001)
	return a.lerp(b, clampf((along - cumulative[lo]) / seg_len, 0.0, 1.0))
