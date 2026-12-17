class_name AmbienceField
extends RefCounted
## What the ambience needs to know about a map, sampled where the listener is: how thick the forest is (under it and
## from afar), how exposed to the wind the ground is, how far the river is, whether the listener is in a cave.
## Built once from the map's data (the layout, the saved trunks) and the terrain's height, then asked cheaply.
## Presentation only: it reads the map and never writes to it.

var settings: AmbienceSettings
var river: RiverCourse
var caves: Array[MapCave] = []
## Height of the ground at (x, z), or a flat 0 when there is no terrain.
var height_fn: Callable = func(_p: Vector2) -> float: return 0.0

var _origin := Vector2.ZERO
var _cells: int = 0
var _count := PackedFloat32Array()
## Forest density 0..1 per cell: under the trees (small blur) and canopy seen from afar (large blur).
var _under := PackedFloat32Array()
var _far := PackedFloat32Array()


## `trunks`/`heights` are those of a TreeColliderSet; `half_size` is half the side of the (square, centred) map.
func _init(ambience: AmbienceSettings, layout: MapLayout, tree_set: TreeColliderSet) -> void:
	settings = ambience
	if layout != null:
		river = RiverCourse.new(layout.river)
		caves = layout.caves.duplicate()
		var half := layout.half_size()
		_origin = Vector2(-half, -half)
		_cells = maxi(ceili(layout.size / settings.cell_size), 1)
	else:
		_cells = 1
	_count.resize(_cells * _cells)
	_count.fill(0.0)
	if tree_set != null:
		_count_trees(tree_set)
	_under = _blur(_count, settings.forest_blur)
	_far = _blur(_count, settings.canopy_blur)


func _count_trees(tree_set: TreeColliderSet) -> void:
	var full := maxf(settings.trees_per_cell_full, 0.01)
	var heights := tree_set.heights
	var trunks := tree_set.trunks
	for k in trunks.size():
		if heights[k] < settings.canopy_min_height:
			continue
		var t := trunks[k]
		var ix := int(floorf((t.x - _origin.x) / settings.cell_size))
		var iz := int(floorf((t.z - _origin.y) / settings.cell_size))
		if ix < 0 or iz < 0 or ix >= _cells or iz >= _cells:
			continue
		_count[iz * _cells + ix] += 1.0 / full


## Box blur (two passes of a separable box, close to a Gaussian) of a cell grid by `radius` metres, clamped to 0..1.
func _blur(source: PackedFloat32Array, radius: float) -> PackedFloat32Array:
	var r := maxi(int(round(radius / settings.cell_size)), 0)
	var grid := source.duplicate()
	for pass_index in 2:
		grid = _box(grid, r, true)
		grid = _box(grid, r, false)
	for i in grid.size():
		grid[i] = clampf(grid[i], 0.0, 1.0)
	return grid


func _box(src: PackedFloat32Array, r: int, horizontal: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(src.size())
	var width := float(2 * r + 1)
	for iz in _cells:
		for ix in _cells:
			var sum := 0.0
			for k in range(-r, r + 1):
				var x := clampi(ix + k, 0, _cells - 1) if horizontal else ix
				var z := iz if horizontal else clampi(iz + k, 0, _cells - 1)
				sum += src[z * _cells + x]
			out[iz * _cells + ix] = sum / width
	return out


func _sample(grid: PackedFloat32Array, p: Vector2) -> float:
	var fx := (p.x - _origin.x) / settings.cell_size - 0.5
	var fz := (p.y - _origin.y) / settings.cell_size - 0.5
	var x0 := floori(fx)
	var z0 := floori(fz)
	var tx := fx - x0
	var tz := fz - z0
	var a := _cell(grid, x0, z0)
	var b := _cell(grid, x0 + 1, z0)
	var c := _cell(grid, x0, z0 + 1)
	var d := _cell(grid, x0 + 1, z0 + 1)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


func _cell(grid: PackedFloat32Array, ix: int, iz: int) -> float:
	if ix < 0 or iz < 0 or ix >= _cells or iz >= _cells:
		return 0.0
	return grid[iz * _cells + ix]


## 0..1: how thick the forest is around a position (what it is to stand there).
func forest_density(p: Vector2) -> float:
	return _sample(_under, p)


## 0..1: how much canopy there is within a wide radius (what is heard from the forest's edge).
func canopy_presence(p: Vector2) -> float:
	return _sample(_far, p)


## The dense forest around a position: the weighted centre of its cells and the distance to the closest one.
class ForestAround extends RefCounted:
	## Sum of the density of the cells found: 0 when there is none.
	var weight: float = 0.0
	var centre := Vector2.ZERO
	var nearest: float = INF


## The cells of dense forest within `radius` of a position (see ForestAround).
func forest_around(p: Vector2, radius: float) -> ForestAround:
	var r := ceili(radius / settings.cell_size)
	var cx := int(floorf((p.x - _origin.x) / settings.cell_size))
	var cz := int(floorf((p.y - _origin.y) / settings.cell_size))
	var weight := 0.0
	var sum := Vector2.ZERO
	var nearest := INF
	for iz in range(cz - r, cz + r + 1):
		for ix in range(cx - r, cx + r + 1):
			var w := _cell(_under, ix, iz)
			if w < settings.canopy_cell_min_density:
				continue
			var c := _origin + (Vector2(ix, iz) + Vector2(0.5, 0.5)) * settings.cell_size
			var d := c.distance_to(p)
			if d > radius:
				continue
			weight += w
			sum += c * w
			nearest = minf(nearest, d)
	var out := ForestAround.new()
	out.weight = weight
	out.centre = sum / weight if weight > 0.0 else p
	out.nearest = nearest
	return out


## -1 (a hollow) .. 1 (a summit): the height of the ground at `p` against the mean of a ring around it, over exposure_range.
func exposure(p: Vector2) -> float:
	var ring := 0.0
	var n := 8
	for k in n:
		var a := TAU * float(k) / float(n)
		ring += float(height_fn.call(p + Vector2(cos(a), sin(a)) * settings.exposure_radius))
	ring /= float(n)
	return clampf((float(height_fn.call(p)) - ring) / maxf(settings.exposure_range, 0.01), -1.0, 1.0)


## -1..1: the slope of the ground along the wind (`direction`, the way it blows) at `p`: +1 where the ground rises into the
## wind (the face a wind hits), -1 where it falls away (the lee of a height), 0 on the flat.
func windward(p: Vector2, direction: Vector2) -> float:
	if direction.length_squared() < 0.0001:
		return 0.0
	var d := direction.normalized() * settings.wind_slope_distance
	var rise := float(height_fn.call(p + d)) - float(height_fn.call(p - d))
	return clampf(rise / (2.0 * settings.wind_slope_distance) / maxf(settings.wind_slope_ref, 0.001), -1.0, 1.0)


## 1 when the listener is inside a cave tunnel (under its roof), 0 in the open, with a soft edge of a few metres.
## The distance is taken to the segments of the tunnel's centre line, with the width interpolated along each (the control
## points are 18 to 25 m apart, for a tunnel 5 to 7 m wide).
func enclosure(position: Vector3) -> float:
	if caves.is_empty():
		return 0.0
	var p := Vector2(position.x, position.z)
	var ground := float(height_fn.call(p))
	if position.y > ground - settings.enclosure_depth:
		return 0.0
	var best := 0.0
	for cave in caves:
		for i in cave.points.size() - 1:
			var a := Vector2(cave.points[i].x, cave.points[i].z)
			var b := Vector2(cave.points[i + 1].x, cave.points[i + 1].z)
			var ab := b - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			var wa := cave.widths[i] if i < cave.widths.size() else settings.cave_default_width
			var wb := cave.widths[i + 1] if i + 1 < cave.widths.size() else settings.cave_default_width
			var half := lerpf(wa, wb, t) * 0.5 + settings.enclosure_margin
			var distance := p.distance_to(a + ab * t)
			best = maxf(best, 1.0 - smoothstep(half * settings.enclosure_edge.x, half * settings.enclosure_edge.y, distance))
	return best
