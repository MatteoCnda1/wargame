class_name TerrainBuilder
extends RefCounted
## Turns a MapLayout into Terrain3D height, control and color images (1 px = 1 m).
## Pure CPU work: it runs headless in tools/build_map.gd.

## Terrain3D texture ids, in the order of tools/pack_terrain_textures.gd.
enum Tex { GRASS, ROCK, DIRT, MUD, RIVERBED, FOREST_FLOOR, WORN_GRASS, SCREE, ROCKY_GRASS, MOSSY_ROCK }

## Terrain kept above a tunnel ceiling, near the openings and further inside.
const MOUTH_COVER := 1.2
const MIN_COVER := 2.0
const MOUTH_ZONE := 8.0
## Depth from each opening where the terrain is always cut out (the terrain
## rises from the approach to the cover there and would close the opening).
const MOUTH_HOLE_DEPTH := 1.5
## Slopes (degrees) from which the ground around a cut for a cave opening is
## painted as rock, and where it is fully rock.
## Height above the floor under which the rock skin of an opening does not
## reach (it starts at the foot of the wall): the threshold floor covers there.
const SKIN_FLOOR_LINE := 0.25
const CAVE_ROCK_SLOPE_FROM := 12.0
const CAVE_ROCK_SLOPE_FULL := 26.0

var layout: MapLayout
## Ground painting settings (the layout's, or the defaults).
var ground: GroundStyle
var n: int
var origin: Vector2
var heights := PackedFloat32Array()
var holes := PackedByteArray()
var river_field: PathField
var ridge_fields: Array[PathField] = []
var road_fields: Array[PathField] = []
var caves: Array[CavePath] = []
## Openings of the caves that have a CaveStyle.
var entrances: Array[CaveEntrance] = []
## Damp ground in front of the styled openings, 0..1 per pixel. Empty without
## styled caves.
var cave_wet := PackedFloat32Array()
## Where the trenches of the styled openings cut into the hill, softened over
## `CaveStyle.rock_paint_radius` meters: painted as rock. Empty without styled
## caves.
var cave_rock := PackedFloat32Array()
## The heights just before the caves were shaped, to measure the earthwork.
var natural_heights := PackedFloat32Array()
## Distance along the river of each ford.
var ford_along := PackedFloat32Array()
## Change in height left by the erosion (meters, negative where soil was
## carried away), and water that ran over each pixel (0..1). Empty without
## erosion.
var erosion_delta := PackedFloat32Array()
var erosion_flow := PackedFloat32Array()
## How damp the ground is along the river and around the fords, 0..1 per pixel.
## `churn` is the part of it that comes from the fords (trampled banks), the
## rest comes from the water alone. Empty without a river; built on first use
## (see damp_at).
var damp := PackedFloat32Array()
var churn := PackedFloat32Array()
var warnings := PackedStringArray()
## Problems that make the result unusable (build_map.gd stops on them).
var errors := PackedStringArray()

var _macro := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _warp := FastNoiseLite.new()
var _rock := FastNoiseLite.new()
var _tint_large := FastNoiseLite.new()
var _tint_fine := FastNoiseLite.new()


func _init(map_layout: MapLayout) -> void:
	layout = map_layout
	ground = layout.ground if layout.ground != null else GroundStyle.new()
	n = layout.size
	origin = Vector2(-layout.half_size(), -layout.half_size())


func build() -> void:
	_setup_noise()
	_build_fields()
	_base_heights()
	_add_ridges()
	_erode()
	_carve_river()
	_flatten_roads()
	_shape_caves()
	_check_heights()


## Every height must be finite: a NaN would reach the heightmap, the collision
## and every object placed on the ground.
func _check_heights() -> void:
	var bad := 0
	for h in heights:
		if not is_finite(h):
			bad += 1
	if bad > 0:
		errors.append("%d heights are not finite (NaN or infinite): check the layout shapes" % bad)


#region Queries

func index_of(world: Vector2) -> int:
	var ix := int(roundf(world.x - origin.x))
	var iz := int(roundf(world.y - origin.y))
	if ix < 0 or iz < 0 or ix >= n or iz >= n:
		return -1
	return iz * n + ix


## Bilinear height at a world position (x, z).
func height_at(world: Vector2) -> float:
	var fx := clampf(world.x - origin.x, 0.0, n - 1.001)
	var fz := clampf(world.y - origin.y, 0.0, n - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * n + ix
	var top := lerpf(heights[i], heights[i + 1], tx)
	var bottom := lerpf(heights[i + n], heights[i + n + 1], tx)
	return lerpf(top, bottom, tz)


## Slope in degrees at a pixel, from central differences.
func slope_at(i: int) -> float:
	var ix := i % n
	var iz := i / n
	var gx := (heights[iz * n + mini(ix + 1, n - 1)] - heights[iz * n + maxi(ix - 1, 0)]) * 0.5
	var gz := (heights[mini(iz + 1, n - 1) * n + ix] - heights[maxi(iz - 1, 0) * n + ix]) * 0.5
	return rad_to_deg(atan(sqrt(gx * gx + gz * gz)))


## Soft mask (0..1) of a zone with a noisy outline.
func zone_mask(zone: MapZone, p: Vector2) -> float:
	var d := p.distance_to(zone.center)
	if d > zone.radius * (1.0 + zone.irregularity):
		return 0.0
	var r := zone.radius * (1.0 + zone.irregularity * _warp.get_noise_2d(p.x + zone.center.y * 3.1, p.y - zone.center.x * 2.3))
	return 1.0 - smoothstep(r - zone.falloff, r, d)


func forest_mask(p: Vector2) -> float:
	var m := 0.0
	for zone in layout.forests:
		m = maxf(m, zone_mask(zone, p))
	return m


## 0..1, how much the ground at a pixel faces the north (-z).
func _north_facing(i: int) -> float:
	var iz := i / n
	if iz == 0 or iz == n - 1:
		return 0.0
	var dz := (heights[i + n] - heights[i - n]) * 0.5
	return smoothstep(0.0, 0.6, dz)


## Water depth at a pixel (0 when dry or outside the river).
func water_depth(i: int) -> float:
	if layout.river == null:
		return 0.0
	return maxf(layout.river.water_level - heights[i], 0.0) if river_field.distance[i] < layout.river.width else 0.0


## 1 on the road surface, fading to 0 on its shoulders.
func road_mask(i: int) -> float:
	var m := 0.0
	for r in layout.roads.size():
		var d := road_fields[r].distance[i]
		if d != INF:
			var half_w := layout.roads[r].width * 0.5
			m = maxf(m, 1.0 - smoothstep(half_w - 0.5, half_w + 1.5, d))
	return m

## Band along the road edges where the grass is trampled.
func _road_shoulder(i: int) -> float:
	var m := 0.0
	for r in layout.roads.size():
		var d := road_fields[r].distance[i]
		if d != INF:
			var half_w := layout.roads[r].width * 0.5
			m = maxf(m, 1.0 - smoothstep(half_w + 1.0, half_w + 4.5, d))
	return m


## Dampness (0..1) of the ground at a pixel: soil next to the water and on the
## banks of the fords. Built for the whole map on first use.
func damp_at(i: int) -> float:
	if damp.is_empty():
		_build_damp()
	return maxf(damp[i], churn[i])


## Share of the mud texture the damp ground gets at a pixel.
func damp_mud_at(i: int) -> float:
	if damp.is_empty():
		_build_damp()
	return maxf(damp[i] * ground.damp_mud, churn[i] * ground.ford_mud)


## Low ground within `damp_reach` meters of the water edge (frayed by noise),
## plus the churned banks around each ford. High ground stays dry: the damp
## fades between `damp_height_from` and `damp_height_to` above the water.
func _build_damp() -> void:
	damp.resize(n * n)
	damp.fill(0.0)
	churn.resize(n * n)
	churn.fill(0.0)
	if layout.river == null:
		return
	var river := layout.river
	var half_w := river.width * 0.5
	var fords: Array[Vector2] = []
	for ford in river.fords:
		fords.append(ford.position)
	for i in n * n:
		var d := river_field.distance[i]
		if d == INF:
			continue
		var wx := origin.x + i % n
		var wz := origin.y + i / n
		var above := heights[i] - river.water_level
		var low := 1.0 - smoothstep(ground.damp_height_from, ground.damp_height_to, above)
		var reach := maxf(ground.damp_reach + _warp.get_noise_2d(wx * 0.9 + 77.0, wz * 0.9) * ground.damp_fray, 1.0)
		damp[i] = (1.0 - smoothstep(half_w, half_w + reach, d)) * low
		# Banks of the fords: livestock and boots churn them into mud.
		for f in fords:
			var df := Vector2(wx, wz).distance_to(f)
			if df < ground.ford_reach:
				var near := (1.0 - smoothstep(ground.ford_reach * 0.45, ground.ford_reach, df)) * (1.0 - smoothstep(half_w + 14.0, half_w + 26.0, d)) * low
				churn[i] = maxf(churn[i], near)

#endregion


#region Heights

func _setup_noise() -> void:
	var noises: Array[FastNoiseLite] = [_macro, _detail, _warp, _rock]
	for k in noises.size():
		noises[k].seed = layout.seed * 131 + k
		noises[k].noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noises[k].fractal_type = FastNoiseLite.FRACTAL_FBM
	_macro.frequency = layout.macro_frequency
	_macro.fractal_octaves = 4
	_detail.frequency = layout.detail_frequency
	_detail.fractal_octaves = 3
	_warp.frequency = 0.008
	_warp.fractal_octaves = 2
	_rock.frequency = 0.035
	_rock.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_rock.fractal_octaves = 4
	# Colour noises (after the others: their seeds do not move the relief).
	_tint_large.seed = layout.seed * 131 + 4
	_tint_large.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_tint_large.fractal_type = FastNoiseLite.FRACTAL_FBM
	_tint_large.fractal_octaves = 3
	_tint_large.frequency = ground.color_frequency_large
	_tint_fine.seed = layout.seed * 131 + 5
	_tint_fine.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_tint_fine.fractal_type = FastNoiseLite.FRACTAL_FBM
	_tint_fine.fractal_octaves = 2
	_tint_fine.frequency = ground.color_frequency_fine


func _build_fields() -> void:
	holes.resize(n * n)
	holes.fill(0)
	for ridge in layout.ridges:
		ridge_fields.append(PathField.new(ridge.points, n, origin, maxf(ridge.left_width, ridge.right_width) * 1.2, 4.0))
	if layout.river != null:
		var river := layout.river
		river_field = PathField.new(river.points, n, origin, river.width * 0.5 + river.valley_width * 1.4 + 4.0, 3.0)
		for ford in river.fords:
			ford_along.append(river_field.project(ford.position))
	for road in layout.roads:
		road_fields.append(PathField.new(road.points, n, origin, road.width * 0.5 + 6.0, 2.0))


func _base_heights() -> void:
	heights.resize(n * n)
	var half := layout.half_size()
	var bw := layout.border_width
	for iz in n:
		var wz := origin.y + iz
		for ix in n:
			var wx := origin.x + ix
			var p := Vector2(wx, wz)
			var flat := 0.0
			for zone in layout.plains:
				flat = maxf(flat, zone_mask(zone, p))
			var h := layout.base_height
			h += _macro.get_noise_2d(wx, wz) * layout.macro_amplitude * lerpf(1.0, layout.plain_flatness, flat)
			h += _detail.get_noise_2d(wx, wz) * layout.detail_amplitude * lerpf(1.0, 0.6, flat)
			for hill in layout.hills:
				h += _hill_height(hill, p)
			var edge := minf(minf(wx + half, half - wx), minf(wz + half, half - wz))
			if edge < bw * 1.4:
				var e := edge + _warp.get_noise_2d(wx * 0.7, wz * 0.7) * bw * 0.5
				var t := 1.0 - clampf(e / bw, 0.0, 1.0)
				h += layout.border_height * t * t * (3.0 - 2.0 * t) * clampf(0.85 + 1.6 * _warp.get_noise_2d(wz * 0.5 - 300.0, wx * 0.5), 0.35, 1.6)
			heights[iz * n + ix] = h


func _hill_height(hill: MapHill, p: Vector2) -> float:
	var d := p.distance_to(hill.center)
	if d >= hill.radius * (1.0 + hill.irregularity):
		return 0.0
	var r := hill.radius * (1.0 + hill.irregularity * _warp.get_noise_2d(p.x + hill.center.y * 1.7, p.y + hill.center.x * 1.3))
	var u := 1.0 - d / r
	if u <= 0.0:
		return 0.0
	return hill.height * smoothstep(0.0, 1.0 - hill.plateau, u)


func _add_ridges() -> void:
	const CLIFF_U := 0.86
	for r in layout.ridges.size():
		var ridge := layout.ridges[r]
		var f := ridge_fields[r]
		for i in n * n:
			if f.distance[i] == INF:
				continue
			var wx := origin.x + i % n
			var wz := origin.y + i / n
			var lat := f.lateral[i]
			var e := minf(f.along[i], f.length - f.along[i])
			var taper := smoothstep(0.0, ridge.end_taper, e)
			if taper <= 0.0:
				continue
			var w := (ridge.right_width if lat >= 0.0 else ridge.left_width)
			# A side of zero width has no slope (and 0 / 0 below would be NaN).
			if w <= 0.0:
				continue
			w *= (1.0 + 0.15 * _warp.get_noise_2d(wx * 1.3, wz * 1.3)) * lerpf(0.5, 1.0, taper)
			var u := absf(lat) / w
			if u >= 1.0:
				continue
			var shape: float
			if lat >= 0.0 and ridge.right_cliff > 0.0:
				if u < CLIFF_U:
					shape = lerpf(ridge.right_cliff, 1.0, 1.0 - smoothstep(0.0, CLIFF_U, u))
				else:
					shape = ridge.right_cliff * (1.0 - smoothstep(CLIFF_U, 1.0, u))
			else:
				shape = smoothstep(0.0, 1.0, 1.0 - u)
			var rugged := _rock.get_noise_2d(wx, wz) * ridge.rock_noise * clampf(shape * (1.0 - shape) * 4.0, 0.0, 1.0)
			var crest := ridge.height * (1.0 + ridge.height_variation * _warp.get_noise_1d(f.along[i] * 0.6 + r * 977.0) * 1.2)
			heights[i] += (crest * shape + rugged) * taper


## Runs TerrainErosion on a downsampled copy of the relief and adds the change
## in height back, interpolated, so that the 1 m details of the noise stay.
func _erode() -> void:
	var settings := layout.erosion
	if settings == null:
		return
	var cell := settings.cell_size
	if cell < 1 or n % cell != 0:
		errors.append("erosion cell_size %d must divide the map size %d" % [cell, n])
		return
	var m := n / cell
	var grid := PackedFloat32Array()
	grid.resize(m * m)
	var inv := 1.0 / (cell * cell)
	for gy in m:
		for gx in m:
			var sum := 0.0
			for oy in cell:
				var row := (gy * cell + oy) * n + gx * cell
				for ox in cell:
					sum += heights[row + ox]
			grid[gy * m + gx] = sum * inv
	var before := grid.duplicate()
	var erosion := TerrainErosion.new(settings, m, grid)
	for gy in m:
		for gx in m:
			var p := origin + (Vector2(gx, gy) + Vector2(0.5, 0.5)) * cell
			var flat := 0.0
			for zone in layout.plains:
				flat = maxf(flat, zone_mask(zone, p))
			erosion.strength[gy * m + gx] = lerpf(1.0, settings.plain_strength, flat)
	erosion.run(layout.seed * 7919 + 17)
	var delta := PackedFloat32Array()
	delta.resize(m * m)
	var max_flow := 0.0
	for k in m * m:
		delta[k] = erosion.heights[k] - before[k]
		max_flow = maxf(max_flow, erosion.flow[k])
	# Flow spans orders of magnitude (a slope vs. a gully that drains a hill):
	# log scale.
	var flow := PackedFloat32Array()
	flow.resize(m * m)
	var log_max := log(1.0 + max_flow)
	for k in m * m:
		flow[k] = log(1.0 + erosion.flow[k]) / log_max if log_max > 0.0 else 0.0
	erosion_delta.resize(n * n)
	erosion_flow.resize(n * n)
	for iz in n:
		var gyf := clampf((iz + 0.5) / cell - 0.5, 0.0, m - 1.001)
		var gy := int(gyf)
		var ty := gyf - gy
		for ix in n:
			var gxf := clampf((ix + 0.5) / cell - 0.5, 0.0, m - 1.001)
			var gx := int(gxf)
			var tx := gxf - gx
			var k := gy * m + gx
			var i := iz * n + ix
			var dh := lerpf(lerpf(delta[k], delta[k + 1], tx), lerpf(delta[k + m], delta[k + m + 1], tx), ty)
			erosion_delta[i] = dh
			erosion_flow[i] = lerpf(lerpf(flow[k], flow[k + 1], tx), lerpf(flow[k + m], flow[k + m + 1], tx), ty)
			heights[i] += dh


func _carve_river() -> void:
	var river := layout.river
	if river == null:
		return
	var f := river_field
	var water := river.water_level
	var floor_h := water + river.bank_height
	for i in n * n:
		var d := f.distance[i]
		if d == INF:
			continue
		var wx := origin.x + i % n
		var wz := origin.y + i / n
		var half_w := river.width * 0.5 * (1.0 + 0.12 * _warp.get_noise_2d(wx * 3.0, wz * 3.0))
		var valley := river.valley_width * (1.0 + 0.35 * _warp.get_noise_2d(wx * 2.0, wz * 2.0))
		var v := 1.0 - smoothstep(half_w + 3.0, half_w + 3.0 + valley, d)
		var h := lerpf(heights[i], floor_h, v)
		if d < half_w + 3.0:
			var bed := water - _river_depth(f.along[i])
			var profile: float
			if d <= half_w:
				profile = lerpf(bed, water - 0.15, smoothstep(half_w * 0.3, half_w, d))
			else:
				profile = lerpf(water - 0.15, floor_h, smoothstep(half_w, half_w + 3.0, d))
			h = minf(h, profile)
		heights[i] = h


func _river_depth(along: float) -> float:
	var depth := layout.river.depth
	for k in ford_along.size():
		var ford := layout.river.fords[k]
		var t := 1.0 - smoothstep(ford.length * 0.5, ford.length * 0.5 + 10.0, absf(along - ford_along[k]))
		depth = lerpf(depth, ford.depth, t)
	return depth


func _flatten_roads() -> void:
	for r in layout.roads.size():
		var road := layout.roads[r]
		var f := road_fields[r]
		var count := f.curve.size()
		var raw := PackedFloat32Array()
		raw.resize(count)
		for k in count:
			raw[k] = height_at(f.curve[k])
		# The curve is sampled every 2 m: the smoothing window is in meters.
		var half_window := maxi(int(road.smoothing * 0.25), 1)
		var profile := PackedFloat32Array()
		profile.resize(count)
		for k in count:
			var sum := 0.0
			var c := 0
			for j in range(maxi(k - half_window, 0), mini(k + half_window, count - 1) + 1):
				sum += raw[j]
				c += 1
			profile[k] = sum / c
		var half_w := road.width * 0.5
		for i in n * n:
			var d := f.distance[i]
			if d == INF:
				continue
			var w := (1.0 - smoothstep(half_w, half_w + 5.0, d)) * (1.0 - _river_channel_mask(i))
			if w <= 0.0:
				continue
			heights[i] = lerpf(heights[i], _interp(profile, f.cumulative, f.along[i]), w * 0.9)


func _river_channel_mask(i: int) -> float:
	if layout.river == null:
		return 0.0
	var half_w := layout.river.width * 0.5
	return 1.0 - smoothstep(half_w + 3.0, half_w + 10.0, river_field.distance[i])


static func _interp(values: PackedFloat32Array, cumulative: PackedFloat32Array, at: float) -> float:
	var last := cumulative.size() - 1
	if at <= 0.0:
		return values[0]
	if at >= cumulative[last]:
		return values[last]
	var lo := 0
	var hi := last - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if cumulative[mid] <= at:
			lo = mid
		else:
			hi = mid - 1
	var t := (at - cumulative[lo]) / maxf(cumulative[lo + 1] - cumulative[lo], 0.0001)
	return lerpf(values[lo], values[lo + 1], t)

#endregion


#region Caves

func _shape_caves() -> void:
	natural_heights = heights.duplicate()
	for c in layout.caves.size():
		var cave := layout.caves[c]
		var max_w := 0.0
		for w in cave.widths:
			max_w = maxf(max_w, w)
		var ground := height_at(Vector2(cave.points[0].x, cave.points[0].z))
		var path := CavePath.new(cave, ground, n, origin, max_w * 0.5 + 8.0)
		caves.append(path)
		# Per end, how far from the end of the path the wall of a styled
		# opening reaches (the tunnel cover is not enforced there).
		var face_depth: Array[float] = [0.0, 0.0]
		for end in (2 if cave.open_end else 1):
			if cave.style == null:
				_dig_approach(path, end, cave.approach_length)
				continue
			var entrance_seed := layout.seed + c * 131
			var recess := _find_recess(path, end, cave.style, entrance_seed, "cave %d end %d" % [c, end])
			var entrance := CaveEntrance.new(path, end, cave.style, entrance_seed, height_at, recess)
			entrance.cave_index = c
			entrances.append(entrance)
			_carve_entrance(path, entrance, cave.approach_length)
			face_depth[end] = recess + entrance.face_depth
		_cover_tunnel(path, face_depth)
		_punch_holes(path, face_depth)
		for entrance in entrances:
			if entrance.cave_index == c:
				_punch_entrance(entrance)


## How far into the hill the opening of a styled cave must be set back: the
## smallest distance at which the natural ground stands `wall_margin` above
## the top of the opening, over its whole width and the rock skin beside it,
## so that the opening is a hole in a rock wall of the hill, not in a mound.
func _find_recess(path: CavePath, end: int, style: CaveStyle, entrance_seed: int, label: String) -> float:
	var last := minf(style.recess_max, path.length * 0.4)
	var recess := style.recess_min
	var worst := 0.0
	while recess <= last:
		var probe := CaveEntrance.new(path, end, style, entrance_seed, height_at, recess)
		var needed := probe.top_height() + style.wall_margin
		# Where the top of the opening meets the wall that will be cut.
		var u := -probe.top_height() / style.wall_steepness
		var reach := probe.max_half_width() + style.skin_side
		worst = INF
		var v := -reach
		while v <= reach:
			var p := probe.mouth + probe.out * u + probe.right * v
			worst = minf(worst, height_at(Vector2(p.x, p.z)) - probe.mouth.y)
			v += 1.0
		if worst >= needed:
			return recess
		recess += 0.5
	warnings.append("%s: the hill is too low for the opening, the wall stands %.1f m above it at %.1f m" % [label, worst, last])
	return last


## Shapes the ground in front of an opening: a trench where the slope is above
## the cave floor, a fill where it is below, so that the ground meets the floor
## at the mouth and leaves it along a gentle ramp.
func _dig_approach(path: CavePath, end: int, approach: float) -> void:
	var mouth := path.mouth(end)
	var out := path.outward(end)
	var side_dir := Vector2(-out.y, out.x)
	var half_w := (path.widths[0] if end == 0 else path.widths[path.widths.size() - 1]) * 0.5
	var center := Vector2(mouth.x, mouth.z)
	var ext := approach + half_w + 6.0
	for iz in range(maxi(int(center.y - origin.y - ext), 0), mini(int(center.y - origin.y + ext), n - 1) + 1):
		for ix in range(maxi(int(center.x - origin.x - ext), 0), mini(int(center.x - origin.x + ext), n - 1) + 1):
			var rel := Vector2(origin.x + ix, origin.y + iz) - center
			var a := rel.dot(out)
			if a < -0.5 or a > approach:
				continue
			var w := (1.0 - smoothstep(half_w + 0.5, half_w + 3.5, absf(rel.dot(side_dir)))) \
				* (1.0 - smoothstep(approach * 0.6, approach, a))
			if w <= 0.0:
				continue
			var i := iz * n + ix
			var along := maxf(a, 0.0)
			# Allowed band: at most 12 % up and 35 % down from the floor level.
			var shaped := clampf(heights[i], mouth.y - along * 0.35, mouth.y + along * 0.12)
			heights[i] = lerpf(heights[i], shaped, w)


## Raises the terrain where it would be too thin above the tunnel.
func _cover_tunnel(path: CavePath, face_depth: Array[float] = [0.0, 0.0]) -> void:
	var f := path.field
	var thin := 0
	# The rounded back wall of a dead-end cave goes past the end of its path
	# (CaveMeshBuilder: 0.45 x the last width): cover it too.
	var end_cap := 0.0 if path.open_end else path.widths[path.widths.size() - 1] * 0.5
	for i in n * n:
		if f.distance[i] == INF:
			continue
		var along := f.along[i]
		if along < 0.0 or along > path.length + end_cap:
			continue
		# The wall in front of a styled opening is higher than any cover.
		if along < face_depth[0] or (path.open_end and path.length - along < face_depth[1]):
			continue
		var s := path.at(along)
		var m := 1.0 - smoothstep(s.y * 0.5 + 1.0, s.y * 0.5 + 6.0, absf(f.lateral[i]))
		if m <= 0.0:
			continue
		var from_mouth := path.from_mouth(along)
		var required := s.x + s.z + lerpf(MOUTH_COVER, MIN_COVER, smoothstep(0.0, MOUTH_ZONE, from_mouth))
		if heights[i] < required:
			if from_mouth > MOUTH_ZONE and m >= 1.0:
				thin += 1
			heights[i] = lerpf(heights[i], required, m)
	if thin > 0:
		warnings.append("cave: terrain raised over %d m² where the tunnel was too shallow" % thin)


func _punch_holes(path: CavePath, face_depth: Array[float] = [0.0, 0.0]) -> void:
	var f := path.field
	for i in n * n:
		if f.distance[i] == INF:
			continue
		var along := f.along[i]
		if along < 0.0 or along > path.length:
			continue
		# Styled openings cut their own holes (_punch_entrance).
		if along < face_depth[0] or (path.open_end and path.length - along < face_depth[1]):
			continue
		var s := path.at(along)
		if absf(f.lateral[i]) > s.y * 0.5 - 0.3:
			continue
		# The cut at the openings also removes the cover just above the arch:
		# the collar of the cave mesh hides that gap.
		if path.from_mouth(along) <= MOUTH_HOLE_DEPTH or heights[i] < s.x + s.z + 0.5:
			holes[i] = 1

## Cuts the hillside in front of a styled opening, and only cuts it: a trench
## with a level floor between steep side walls, closed by a wall at whose foot
## the tunnel opens (CaveEntrance.face_u finds where). Past the point where the
## path meets the hillside the floor follows the natural ground, so nothing is
## built up there either.
func _carve_entrance(path: CavePath, e: CaveEntrance, approach: float) -> void:
	var style := e.style
	var out2 := Vector2(e.out.x, e.out.z)
	var right2 := Vector2(e.right.x, e.right.z)
	var center := Vector2(e.mouth.x, e.mouth.z)
	var corridor_half := e.max_half_width() + style.corridor_margin
	var core_half := e.max_half_width() + style.floor_fill_margin
	var reach := e.recess + approach
	var reach_in := 28.0
	var reach_side := corridor_half + 16.0
	# Floor level by meter out of the opening: the tunnel floor up to the
	# hillside, then the natural ground lowered (cut only) so that it never
	# rises and never drops faster than `trench_slope` (a bump or a step of the
	# natural ground would cut the navigation mesh in front of the opening).
	var steps := int(reach) + 1
	var floor_profile := PackedFloat32Array()
	var level := e.mouth.y
	for k in steps:
		if float(k) <= e.recess:
			level = path.floor_toward(e.sample, e.end, k)
		else:
			level = minf(level, height_at(center + out2 * k))
		floor_profile.append(level)
	for k in range(steps - 2, int(e.recess), -1):
		floor_profile[k] = minf(floor_profile[k], floor_profile[k + 1] + style.trench_slope)
	if cave_wet.is_empty():
		cave_wet.resize(n * n)
		cave_wet.fill(0.0)
		cave_rock.resize(n * n)
		cave_rock.fill(0.0)
	var crag := FastNoiseLite.new()
	crag.seed = layout.seed * 31 + e.cave_index * 7 + e.end
	crag.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	crag.fractal_type = FastNoiseLite.FRACTAL_FBM
	crag.fractal_octaves = 3
	crag.frequency = style.crag_scale
	var radius := ceilf(maxf(maxf(reach, reach_in), reach_side)) + 2.0
	var ix0 := maxi(int(center.x - origin.x - radius), 0)
	var ix1 := mini(int(center.x - origin.x + radius), n - 1)
	var iz0 := maxi(int(center.y - origin.y - radius), 0)
	var iz1 := mini(int(center.y - origin.y + radius), n - 1)
	var cut_mark := PackedFloat32Array()
	cut_mark.resize(n * n)
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var world := Vector2(origin.x + ix, origin.y + iz)
			var rel := world - center
			var u := rel.dot(out2)
			var av := absf(rel.dot(right2))
			if u > reach or u < -reach_in or av > reach_side:
				continue
			var i := iz * n + ix
			var along_floor := clampf(u, 0.0, float(steps - 1))
			var k0 := mini(int(along_floor), steps - 1)
			var k1 := mini(k0 + 1, steps - 1)
			var floor_h := lerpf(floor_profile[k0], floor_profile[k1], along_floor - k0)
			var rise := maxf(style.wall_steepness * maxf(-u, 0.0), style.flank_steepness * maxf(av - corridor_half, 0.0))
			# Crags on the rock, none at the foot (the floor stays level).
			rise += crag.get_noise_2dv(world) * style.crag_amplitude * smoothstep(0.4, 3.0, rise) * 2.0
			var target := floor_h + maxf(rise, 0.0)
			var original := heights[i]
			# The side walls end where the trench meets the hillside.
			var w_cut := 1.0 - smoothstep(e.recess - 2.0, e.recess + 4.0, u)
			# ... except along the axis, where the floor goes on to the end.
			var lane := (1.0 - smoothstep(corridor_half, corridor_half + 3.0, av)) * (1.0 - smoothstep(reach - 6.0, reach, u))
			w_cut = maxf(w_cut, lane)
			var cut_h := lerpf(original, minf(original, target), w_cut)
			# The floor in front of the opening is kept level, filled if need be.
			var core := (1.0 - smoothstep(core_half, core_half + 1.5, av)) * smoothstep(-0.5, 0.5, u) * (1.0 - smoothstep(e.recess - 3.0, e.recess - 0.5, u))
			heights[i] = lerpf(cut_h, target, core)
			if original - heights[i] > 0.4:
				cut_mark[i] = 1.0
			var corridor := 1.0 - smoothstep(corridor_half - 0.4, corridor_half + 0.9, av)
			if corridor > 0.0 and u > -2.0:
				var dist := Vector2(maxf(u, 0.0), av * 0.5).length()
				cave_wet[i] = maxf(cave_wet[i], corridor * (1.0 - smoothstep(style.wet_radius * 0.3, style.wet_radius, dist)))
	_blur_into(cut_mark, cave_rock, ix0, iz0, ix1, iz1, maxi(int(style.rock_paint_radius * 0.5), 1))
	# Where the wall of the trench meets the hill: the skin reaches this high.
	var deepest := 0.0
	var reach_up := e.top_height() + style.skin_top
	var x := -e.max_half_width()
	while x <= e.max_half_width():
		deepest = maxf(deepest, -e.face_u(x, reach_up))
		x += 1.0
	e.face_depth = deepest + 1.0


## Softens `mark` (0/1 per pixel) by two box blurs of `radius` pixels over a
## rectangle and keeps the largest value in `into`.
func _blur_into(mark: PackedFloat32Array, into: PackedFloat32Array, ix0: int, iz0: int, ix1: int, iz1: int, radius: int) -> void:
	var width := ix1 - ix0 + 1
	var height := iz1 - iz0 + 1
	var current := PackedFloat32Array()
	current.resize(width * height)
	for z in height:
		for x in width:
			current[z * width + x] = mark[(iz0 + z) * n + ix0 + x]
	for pass_index in 2:
		for horizontal: bool in [true, false]:
			var next := PackedFloat32Array()
			next.resize(width * height)
			for z in height:
				for x in width:
					var sum := 0.0
					for d in range(-radius, radius + 1):
						var xx := x + (d if horizontal else 0)
						var zz := z + (0 if horizontal else d)
						if xx >= 0 and xx < width and zz >= 0 and zz < height:
							sum += current[zz * width + xx]
					next[z * width + x] = sum / float(radius * 2 + 1)
			current = next
	for z in height:
		for x in width:
			var i := (iz0 + z) * n + ix0 + x
			# The blur spreads a thin edge thinly: lift it so that the painted
			# band is solid near the cut and fades over the radius.
			into[i] = maxf(into[i], clampf(current[z * width + x] * 2.2, 0.0, 1.0))


## Earthwork of an opening in a window of 70 m along its axis by 60 m across,
## centered on the point where the tunnel path meets the hillside: cubic
## meters of ground added and removed (1 m cells), and the largest rise.
func earthwork(e: CaveEntrance, along := 70.0, across := 60.0) -> Dictionary:
	var out2 := Vector2(e.out.x, e.out.z)
	var right2 := Vector2(e.right.x, e.right.z)
	var center := Vector2(e.daylight.x, e.daylight.z)
	var r := ceilf(Vector2(along, across).length() * 0.5)
	var fill := 0.0
	var cut := 0.0
	var max_rise := 0.0
	for iz in range(maxi(int(center.y - origin.y - r), 0), mini(int(center.y - origin.y + r), n - 1) + 1):
		for ix in range(maxi(int(center.x - origin.x - r), 0), mini(int(center.x - origin.x + r), n - 1) + 1):
			var rel := Vector2(origin.x + ix, origin.y + iz) - center
			if absf(rel.dot(out2)) > along * 0.5 or absf(rel.dot(right2)) > across * 0.5:
				continue
			var i := iz * n + ix
			var d := heights[i] - natural_heights[i]
			if d > 0.0:
				fill += d
				max_rise = maxf(max_rise, d)
			else:
				cut -= d
	return {"fill": fill, "cut": cut, "max_rise": max_rise}


## Holes where the terrain wall lies inside the outline of an opening: the
## vertices inside it, then one more corner for each cell the outline crosses
## without a hole at any corner. The shader drops a vertex of a hole together
## with the cells around it; the rock skin of the cave mesh
## (CaveMeshBuilder.build_portal) covers all of that.
func _punch_entrance(e: CaveEntrance) -> void:
	var center := Vector2(e.mouth.x, e.mouth.z)
	var out2 := Vector2(e.out.x, e.out.z)
	var right2 := Vector2(e.right.x, e.right.z)
	var radius := ceilf(maxf(e.face_depth, e.max_half_width())) + 4.0
	var ix0 := maxi(int(center.x - origin.x - radius), 0)
	var ix1 := mini(int(center.x - origin.x + radius), n - 2)
	var iz0 := maxi(int(center.y - origin.y - radius), 0)
	var iz1 := mini(int(center.y - origin.y + radius), n - 2)
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var rel := Vector2(origin.x + ix, origin.y + iz) - center
			var y := heights[iz * n + ix] - e.mouth.y
			if y > 0.12 and rel.dot(out2) <= 1.5 and rel.dot(out2) >= -(e.face_depth + 3.0) and e.contains(rel.dot(right2), y):
				holes[iz * n + ix] = 1
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var corners: Array[int] = [iz * n + ix, iz * n + ix + 1, (iz + 1) * n + ix, (iz + 1) * n + ix + 1]
			if holes[corners[0]] + holes[corners[1]] + holes[corners[2]] + holes[corners[3]] > 0:
				continue
			var crossed := false
			for k in 9:
				var p := Vector2(origin.x + ix + (k % 3) * 0.5, origin.y + iz + (k / 3) * 0.5)
				var rel := p - center
				var u := rel.dot(out2)
				if u > 1.5 or u < -(e.face_depth + 3.0):
					continue
				var y := height_at(p) - e.mouth.y
				if y > 0.12 and e.contains(rel.dot(right2), y):
					crossed = true
					break
			if not crossed:
				continue
			# The corner closest to the outline.
			var best := corners[0]
			var best_distance := INF
			for c in corners:
				var rel := Vector2(origin.x + c % n, origin.y + c / n) - center
				var d := e.distance_to_outline(rel.dot(right2), heights[c] - e.mouth.y)
				if d < best_distance:
					best_distance = d
					best = c
			holes[best] = 1


## Points of the cells the shader drops around the holes of an opening that
## nothing covers: neither the opening, nor the rock skin (close to the wall,
## which is where it lies), nor the threshold floor. Each is (x, y, u) in the
## frame of the opening: places where the terrain would show a gap. Empty when
## everything is covered. Samples a 5 x 5 grid in each dropped cell.
func uncovered_points(e: CaveEntrance) -> PackedVector3Array:
	var center := Vector2(e.mouth.x, e.mouth.z)
	var out2 := Vector2(e.out.x, e.out.z)
	var right2 := Vector2(e.right.x, e.right.z)
	var radius := ceilf(maxf(e.face_depth, e.max_half_width())) + 8
	var gaps := PackedVector3Array()
	var ix0 := maxi(int(center.x - origin.x - radius), 1)
	var ix1 := mini(int(center.x - origin.x + radius), n - 3)
	var iz0 := maxi(int(center.y - origin.y - radius), 1)
	var iz1 := mini(int(center.y - origin.y + radius), n - 3)
	var cells := {}
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			if holes[iz * n + ix] == 0:
				continue
			# The dropped cells: those with a hole at one corner.
			for dz: int in [-1, 0]:
				for dx: int in [-1, 0]:
					cells[Vector2i(ix + dx, iz + dz)] = true
	for cell: Vector2i in cells:
		for k in 25:
			var world := Vector2(origin.x + cell.x + (k % 5) * 0.25, origin.y + cell.y + (k / 5) * 0.25)
			var rel := world - center
			var u := rel.dot(out2)
			var x := rel.dot(right2)
			var y := height_at(world) - e.mouth.y
			if not _covered_in_3d(e, x, y, u):
				gaps.append(Vector3(x, y, u))
	return gaps


func _covered_in_3d(e: CaveEntrance, x: float, y: float, u: float) -> bool:
	var style := e.style
	# The threshold floor: the ground level around the foot of the wall.
	if y < 0.5 and u >= -style.threshold_in and u <= style.threshold_out:
		var half := lerpf(e.half_width + 0.2, e.max_half_width() + style.threshold_side, smoothstep(-1.0, 0.8, u))
		if absf(x) <= half:
			return true
	# The rock skin lies on the wall, above the floor line: within its reach,
	# close to the wall's depth.
	if y > SKIN_FLOOR_LINE and e.covered(x, y) and absf(u - e.face_u(x, y)) < 0.8:
		return true
	return false

#endregion


#region Images

## Ground where no GPU grass may grow, 255 per pixel (0 elsewhere): the road surface
## and its edge, the ford (and the water around it) and the approach to the caves.
## Meters from the road edge, around each ford, and from a cave's floor line:
const CLEARING_ROAD_MARGIN := 0.6
const CLEARING_FORD_MARGIN := 3.0
const CLEARING_CAVE_REACH := 7.0


## Area covered by the images (control, color, clearing): origin and size in meters.
func image_rect() -> Rect2:
	return Rect2(origin, Vector2(n, n))


func make_clearing_image() -> Image:
	var bytes := PackedByteArray()
	bytes.resize(n * n)
	var half_w := layout.river.width * 0.5 if layout.river != null else 0.0
	for i in n * n:
		if is_cleared(i, half_w):
			bytes[i] = 255
	return Image.create_from_data(n, n, false, Image.FORMAT_R8, bytes)


## Whether grass is kept off the pixel `i` (see make_clearing_image).
func is_cleared(i: int, half_river_width: float) -> bool:
	for r in layout.roads.size():
		if road_fields[r].distance[i] < layout.roads[r].width * 0.5 + CLEARING_ROAD_MARGIN:
			return true
	for cave in caves:
		if cave.field.distance[i] < CLEARING_CAVE_REACH:
			return true
	if layout.river != null and river_field.distance[i] < half_river_width + 10.0:
		var here := Vector2(origin.x + i % n, origin.y + i / n)
		for ford in layout.river.fords:
			if here.distance_to(ford.position) < ford.length * 0.5 + CLEARING_FORD_MARGIN:
				return true
	return false


func make_height_image() -> Image:
	return Image.create_from_data(n, n, false, Image.FORMAT_RF, heights.to_byte_array())


## Control map: two textures per pixel with a blend, plus hole and navigation bits.
func make_control_image() -> Image:
	var max_wade := layout.movement.max_wade_depth
	var bytes := PackedByteArray()
	bytes.resize(n * n * 4)
	var tex_count := Tex.size()
	var weights := PackedFloat32Array()
	weights.resize(tex_count)
	var half := layout.half_size()
	var river_half := layout.river.width * 0.5 if layout.river != null else 0.0
	for i in n * n:
		var wx := origin.x + i % n
		var wz := origin.y + i / n
		var p := Vector2(wx, wz)
		var jitter := _detail.get_noise_2d(wx * 4.0, wz * 4.0)
		weights.fill(0.0)
		var slope := slope_at(i) + jitter * 6.0
		var rock := smoothstep(layout.rock_slope_start, layout.rock_slope_full, slope)
		if not cave_rock.is_empty() and cave_rock[i] > 0.0:
			# The walls cut for the cave openings: rock from the cut outwards,
			# on the slopes only (the trench floor stays ground).
			rock = maxf(rock, cave_rock[i] * smoothstep(CAVE_ROCK_SLOPE_FROM, CAVE_ROCK_SLOPE_FULL, slope))
		# Moss in patches, more on the faces turned to the north (-z), out of the sun.
		var moss := clampf(_warp.get_noise_2d(wx * 2.2 + 300.0, wz * 2.2) * 1.6 + 0.35 + _north_facing(i) * 0.5, 0.0, 1.0)
		weights[Tex.ROCK] = rock * (1.0 - moss)
		weights[Tex.MOSSY_ROCK] = rock * moss
		# Stones show through the grass on steep slopes and where the erosion
		# carried the soil away; gully beds and the thick deposits at the foot
		# of the slopes are scree.
		var stony := smoothstep(layout.stony_slope_start, layout.rock_slope_start, slope)
		if not erosion_delta.is_empty():
			# Only on slopes: on flat ground the deposits are fine soil and the
			# grass covers them.
			var sloped := smoothstep(layout.scree_slope_start, layout.scree_slope_start + 8.0, slope)
			var breakup := clampf(0.55 + _detail.get_noise_2d(wx * 9.0, wz * 9.0) * 1.2, 0.0, 1.0)
			var cut := -erosion_delta[i]
			stony = maxf(stony, smoothstep(0.5, 2.5, cut) * sloped * breakup)
			var gully := smoothstep(layout.gully_flow, layout.gully_flow + 0.25, erosion_flow[i]) * smoothstep(0.4, 1.5, cut)
			var talus := smoothstep(layout.scree_deposit, layout.scree_deposit * 2.5, erosion_delta[i])
			weights[Tex.SCREE] = maxf(gully, talus) * sloped * breakup * (1.0 - rock)
		weights[Tex.ROCKY_GRASS] = stony * (1.0 - rock)
		weights[Tex.DIRT] = road_mask(i)
		weights[Tex.FOREST_FLOOR] = forest_mask(p)
		# Worn grass: road shoulders and scattered patches in the open.
		var f := ground.worn_patch_frequency
		var patches := smoothstep(0.15, 0.6, _warp.get_noise_2d(wx * f - 900.0, wz * f) + jitter * 0.15)
		weights[Tex.WORN_GRASS] = maxf(maxf(_road_shoulder(i), patches * ground.worn_patch_strength), weights[Tex.WORN_GRASS]) * (1.0 - weights[Tex.FOREST_FLOOR])
		if layout.river != null and river_field.distance[i] != INF:
			var d := river_field.distance[i]
			weights[Tex.RIVERBED] = 1.0 - smoothstep(river_half - 1.5, river_half + 0.5, d)
			weights[Tex.MUD] = (1.0 - smoothstep(river_half + 1.0, river_half + 5.0 + jitter * 3.0, d)) * (1.0 - weights[Tex.RIVERBED])
			# Damp soil further out: patches of mud among the grass, more around
			# the fords. The road keeps its own surface.
			var damp_weight := damp_mud_at(i) * clampf(0.75 + jitter * 0.9, 0.0, 1.0) * (1.0 - road_mask(i))
			weights[Tex.MUD] = maxf(weights[Tex.MUD], damp_weight * (1.0 - weights[Tex.RIVERBED]))
		if not cave_wet.is_empty() and cave_wet[i] > 0.0:
			# Damp, dark ground in front of the cave openings.
			weights[Tex.MUD] = maxf(weights[Tex.MUD], cave_wet[i] * (1.0 - weights[Tex.ROCK] - weights[Tex.MOSSY_ROCK]))
		var other := 0.0
		for k in range(1, tex_count):
			other = maxf(other, weights[k])
		weights[Tex.GRASS] = clampf(1.0 - other, 0.0, 1.0)

		var first := 0
		var second := 0
		for k in range(1, tex_count):
			if weights[k] > weights[first]:
				first = k
		var best := -1.0
		for k in tex_count:
			if k != first and weights[k] > best:
				best = weights[k]
				second = k
		var total := weights[first] + weights[second]
		var blend := 0
		if total > 0.0 and weights[second] > 0.01:
			blend = int(roundf(255.0 * weights[second] / total))
		else:
			second = first

		var edge := minf(minf(wx + half, half - wx), minf(wz + half, half - wz))
		var nav := edge > layout.nav_margin and holes[i] == 0 and water_depth(i) < max_wade
		var value := (first << 27) | (second << 22) | (blend << 14)
		if holes[i] != 0:
			value |= 1 << 2
		if nav:
			value |= 1 << 1
		bytes.encode_u32(i * 4, value)
	return Image.create_from_data(n, n, false, Image.FORMAT_RF, bytes)


## Color map: RGB tints the albedo (dry patches, wet banks), A is the roughness
## modifier (0.5 neutral, lower is wetter).
func make_color_image() -> Image:
	var bytes := PackedByteArray()
	bytes.resize(n * n * 4)
	for i in n * n:
		var wx := origin.x + i % n
		var wz := origin.y + i / n
		var rough := 0.5
		# Large-scale variation: dry, thin ground and lush ground, at two scales.
		var large := _tint_large.get_noise_2d(wx, wz)
		var forest := forest_mask(Vector2(wx, wz))
		var wet := 0.0
		if layout.river != null and river_field.distance[i] != INF:
			wet = damp_at(i)
		# The dry tint stays off the forest floor and the wet soil: there it
		# only turned the ground to rust.
		var dry := clampf(large * 1.6, 0.0, 1.0) * (1.0 - forest) * (1.0 - wet)
		var lush := clampf(-large * 1.6, 0.0, 1.0)
		var tint := Color(1.0, 1.0, 1.0).lerp(ground.dry_tint, dry * ground.dry_strength)
		tint = tint.lerp(ground.lush_tint, lush * ground.lush_strength)
		var fine := 1.0 + _tint_fine.get_noise_2d(wx, wz) * ground.fine_variation
		tint = Color(tint.r * fine, tint.g * fine, tint.b * fine)
		# Shade under the canopy.
		tint = tint.lerp(Color(0.62, 0.64, 0.58), forest * 0.8)
		# Erosion: richer where soil settled, thinner and paler where it was
		# carried away.
		if not erosion_delta.is_empty():
			var settled := smoothstep(ground.deposit_from, ground.deposit_to, erosion_delta[i])
			var removed := smoothstep(ground.carve_from, ground.carve_to, -erosion_delta[i])
			tint = tint.lerp(ground.deposit_tint, settled * ground.deposit_strength)
			tint = tint.lerp(ground.carve_tint, removed * ground.carve_strength)
		# Gullies on the slopes stay damp: a little darker and less rough. Not
		# in the flat hollows, where a smooth patch only mirrors the blue sky.
		if not erosion_flow.is_empty():
			var gully := smoothstep(layout.gully_flow - 0.1, layout.gully_flow + 0.25, erosion_flow[i]) \
				* smoothstep(layout.scree_slope_start * 0.5, layout.scree_slope_start, slope_at(i))
			tint = tint.lerp(Color(0.82, 0.82, 0.78), gully * 0.4)
			rough = lerpf(rough, 0.45, gully)
		if wet > 0.0:
			# Dark, wet soil along the water and around the fords.
			tint = tint.lerp(tint * ground.damp_tint, wet * ground.damp_tint_strength)
			rough = lerpf(rough, ground.damp_roughness, wet)
		bytes[i * 4] = int(clampf(tint.r, 0.0, 1.0) * 255.0)
		bytes[i * 4 + 1] = int(clampf(tint.g, 0.0, 1.0) * 255.0)
		bytes[i * 4 + 2] = int(clampf(tint.b, 0.0, 1.0) * 255.0)
		bytes[i * 4 + 3] = int(rough * 255.0)
	return Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, bytes)

#endregion
