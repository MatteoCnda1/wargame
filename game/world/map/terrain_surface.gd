class_name TerrainSurface
extends RefCounted
## The ground of a Terrain3D, read from its height data, for the queries a camera or a cursor makes many times a
## frame (docs/TECH.md 5.7).
##
## Why not the physics engine, and why not `Terrain3DData.get_surface_height`: the collision of the terrain
## (and its mesh) is a grid of triangles whose diagonal always runs from (x, z) to (x + 1, z + 1) (vertex spacing 1).
## `get_surface_height` interpolates bilinearly, which on a steep cell is up to 17 cm away from that surface
## (measured on battle_01: median 0.5 mm, 99th percentile 3.3 cm, worst 17 cm), and `get_height` is the nearest pixel.
## `height_at` here is the triangle the physics engine uses: it agrees with a physics ray to 0.06 mm. The ray
## cast (`raycast`) crosses the grid cell by cell near the ground (a 2D walk, each cell tested against its two
## triangles) and jumps over the empty air far from it, using a bound on the slope of the terrain (`slope_limit`,
## which must stay above the steepest triangle of the map: a test of the tactical view checks it on battle_01).
## It is exact to a fraction of a millimetre, so a click lands where the ground is, however steep or grazing.

## Where a ray met the ground.
class Hit extends RefCounted:
	var point: Vector3 = Vector3.ZERO
	var normal: Vector3 = Vector3.UP
	## Metres along the ray.
	var distance: float = 0.0


## Height of the ground at (x, z), the triangle of the terrain collision. NAN outside the terrain and over a hole.
static func height_at(terrain: Terrain3D, x: float, z: float) -> float:
	var data := terrain.data
	var spacing := terrain.vertex_spacing
	var gx := x / spacing
	var gz := z / spacing
	var x0 := floorf(gx)
	var z0 := floorf(gz)
	var fx := gx - x0
	var fz := gz - z0
	var wx := x0 * spacing
	var wz := z0 * spacing
	var h00: float = data.get_height(Vector3(wx, 0.0, wz))
	var h10: float = data.get_height(Vector3(wx + spacing, 0.0, wz))
	var h01: float = data.get_height(Vector3(wx, 0.0, wz + spacing))
	var h11: float = data.get_height(Vector3(wx + spacing, 0.0, wz + spacing))
	if is_nan(h00) or is_nan(h10) or is_nan(h01) or is_nan(h11):
		return NAN
	if fx >= fz:
		return h00 + fx * (h10 - h00) + fz * (h11 - h10)
	return h00 + fz * (h01 - h00) + fx * (h11 - h01)


## The highest ground within `radius` of (x, z) (the point and four points on the circle): what a camera that must clear
## a ridge asks. NAN only when every sample is outside the terrain.
static func highest_around(terrain: Terrain3D, x: float, z: float, radius: float) -> float:
	var best := height_at(terrain, x, z)
	if radius <= 0.0:
		return best
	for k: int in 8:
		var angle := float(k) * TAU / 8.0
		var h := height_at(terrain, x + cos(angle) * radius, z + sin(angle) * radius)
		if not is_nan(h) and (is_nan(best) or h > best):
			best = h
	return best


## Unit normal of the triangle under (x, z); straight up outside the terrain.
static func normal_at(terrain: Terrain3D, x: float, z: float) -> Vector3:
	var spacing := terrain.vertex_spacing
	var gx := x / spacing
	var gz := z / spacing
	var x0 := floorf(gx)
	var z0 := floorf(gz)
	var wx := x0 * spacing
	var wz := z0 * spacing
	var data := terrain.data
	var h00: float = data.get_height(Vector3(wx, 0.0, wz))
	var h10: float = data.get_height(Vector3(wx + spacing, 0.0, wz))
	var h01: float = data.get_height(Vector3(wx, 0.0, wz + spacing))
	var h11: float = data.get_height(Vector3(wx + spacing, 0.0, wz + spacing))
	if is_nan(h00) or is_nan(h10) or is_nan(h01) or is_nan(h11):
		return Vector3.UP
	var a := Vector3(wx, h00, wz)
	var b := Vector3(wx + spacing, h10, wz)
	var c := Vector3(wx, h01, wz + spacing)
	var d := Vector3(wx + spacing, h11, wz + spacing)
	var normal: Vector3
	if gx - x0 >= gz - z0:
		normal = (d - a).cross(b - a) # triangle a, b, d
	else:
		normal = (c - a).cross(d - a) # triangle a, d, c
	normal = normal.normalized()
	return normal if normal.y > 0.0 else -normal


## Horizontal extent of the regions the terrain has (x, z in metres). A terrain with no region gives an empty rectangle.
static func bounds(terrain: Terrain3D) -> Rect2:
	var locations: Array[Vector2i] = terrain.data.get_region_locations()
	if locations.is_empty():
		return Rect2()
	var low := Vector2i(locations[0])
	var high := Vector2i(locations[0])
	for location: Vector2i in locations:
		low = Vector2i(mini(low.x, location.x), mini(low.y, location.y))
		high = Vector2i(maxi(high.x, location.x), maxi(high.y, location.y))
	var size := float(terrain.region_size) * terrain.vertex_spacing
	return Rect2(Vector2(low) * size, Vector2(high - low + Vector2i.ONE) * size)


## First ground met by a ray, or null. Exact: the ray is walked cell by cell through the grid of the terrain and tested against
## the two triangles of each cell (the plane of a triangle and a straight ray meet at one point, which a few flops give), so
## it finds a thin ridge, a lip of cliff or a grazing hit as the physics engine does. Far from the ground that walk would be
## wasteful: while the gap to the ground divided by the fastest the gap can close (`slope_limit`, the steepest slope of the
## terrain, battle_01 has 5.84) is more than a metre, the ray jumps that far, which cannot cross the ground. A hole counts as air
## (a ray goes through a cave mouth), and so does a ray that starts above the terrain and never comes down within
## `max_distance`. A ray that starts under the ground hits at its start.
static func raycast(terrain: Terrain3D, origin: Vector3, direction: Vector3, max_distance: float = 2500.0,
		slope_limit: float = 6.5, max_step: float = 25.0) -> Hit:
	if direction.length_squared() < 1e-12:
		return null
	var dir := direction.normalized()
	var horizontal := Vector2(dir.x, dir.z).length()
	# The most the gap to the ground can shrink per metre travelled: a ray that cannot get closer never hits.
	var closing := slope_limit * horizontal - dir.y
	var top: float = terrain.data.get_height_range().y + 2.0
	var t := 0.0
	# Only the part of the ray over the terrain's own box can meet the ground: clip it to the box, so that a ray that leaves the
	# map (a camera near the edge looking out) or never comes in is not walked at all, and one that comes in starts at the edge.
	var box := bounds(terrain)
	var enter := 0.0
	var leave := max_distance
	for axis: int in 2:
		var o := origin.x if axis == 0 else origin.z
		var d := dir.x if axis == 0 else dir.z
		var low := box.position.x if axis == 0 else box.position.y
		var high := box.end.x if axis == 0 else box.end.y
		if absf(d) < 1e-12:
			if o < low or o > high:
				return null
			continue
		var t_low := (low - o) / d
		var t_high := (high - o) / d
		enter = maxf(enter, minf(t_low, t_high))
		leave = minf(leave, maxf(t_low, t_high))
	if enter > leave:
		return null
	t = enter
	max_distance = leave + 0.01
	if origin.y + dir.y * t > top:
		if dir.y >= 0.0:
			return null
		t = maxf(t, (origin.y - top) / -dir.y - 1.0) # the part of the ray above every hill cannot hit anything
	var iterations := 0
	while t <= max_distance and iterations < 6000:
		iterations += 1
		var p := origin + dir * t
		var h := height_at(terrain, p.x, p.z)
		if is_nan(h):
			t += 4.0 # outside the terrain or in a hole: no ground to measure the gap with
			continue
		var gap := p.y - h
		if gap <= 0.0:
			if t <= 0.0:
				return _make_hit(terrain, origin, dir, 0.0)
			# Came out of a hole: walk the cells again from the last point that was in the air.
			var found := _walk_cells(terrain, origin, dir, maxf(t - 4.0, 0.0), t + 1.0)
			return _make_hit(terrain, origin, dir, found if found >= 0.0 else t)
		if closing <= 0.0 or (p.y > top and dir.y >= 0.0):
			return null
		var safe := gap / closing
		if safe >= 1.0:
			t += minf(safe, max_step)
			continue
		# Near the ground: the exact walk, for as long as the ray stays near it.
		var hit_t := _walk_cells(terrain, origin, dir, t, max_distance)
		if hit_t >= 0.0:
			return _make_hit(terrain, origin, dir, hit_t)
		if _walk_resume < 0.0:
			return null
		t = _walk_resume
	return null


## Where the walk of the cells stopped without a hit because the ray is high above the ground again: the far march goes on from
## there. -1: the walk went to the end of the ray.
static var _walk_resume: float = -1.0


## Walks the cells the ray crosses from `t_start`, testing the two triangles of each. Returns the distance of the first hit, or -1
## (with `_walk_resume` set when the ray left the ground behind, -1 when it went to `t_end`).
static func _walk_cells(terrain: Terrain3D, origin: Vector3, dir: Vector3, t_start: float, t_end: float) -> float:
	_walk_resume = -1.0
	var spacing := terrain.vertex_spacing
	var data := terrain.data
	var inv := 1.0 / spacing
	var start := origin + dir * t_start
	var cx := int(floorf(start.x * inv))
	var cz := int(floorf(start.z * inv))
	var step_x := 0
	var step_z := 0
	var next_x := INF
	var next_z := INF
	var delta_x := INF
	var delta_z := INF
	if dir.x > 1e-12:
		step_x = 1
		next_x = t_start + (float(cx + 1) * spacing - start.x) / dir.x
		delta_x = spacing / dir.x
	elif dir.x < -1e-12:
		step_x = -1
		next_x = t_start + (float(cx) * spacing - start.x) / dir.x
		delta_x = -spacing / dir.x
	if dir.z > 1e-12:
		step_z = 1
		next_z = t_start + (float(cz + 1) * spacing - start.z) / dir.z
		delta_z = spacing / dir.z
	elif dir.z < -1e-12:
		step_z = -1
		next_z = t_start + (float(cz) * spacing - start.z) / dir.z
		delta_z = -spacing / dir.z
	var t_in := t_start
	var cells := 0
	while t_in < t_end and cells < 5000:
		cells += 1
		var t_out := minf(minf(next_x, next_z), t_end)
		var x0 := float(cx) * spacing
		var z0 := float(cz) * spacing
		var h00: float = data.get_height(Vector3(x0, 0.0, z0))
		var h10: float = data.get_height(Vector3(x0 + spacing, 0.0, z0))
		var h01: float = data.get_height(Vector3(x0, 0.0, z0 + spacing))
		var h11: float = data.get_height(Vector3(x0 + spacing, 0.0, z0 + spacing))
		var solid := not (is_nan(h00) or is_nan(h10) or is_nan(h01) or is_nan(h11)) # a hole in a corner: the cell is air
		var y_in := origin.y + dir.y * t_in
		var y_out := origin.y + dir.y * t_out
		var low := INF
		if solid:
			low = minf(minf(h00, h10), minf(h01, h11))
			if minf(y_in, y_out) <= maxf(maxf(h00, h10), maxf(h01, h11)):
				# The ray in the coordinates of the cell (u, v in 0..1), at both ends of this stretch.
				var u_in := (origin.x + dir.x * t_in - x0) * inv
				var v_in := (origin.z + dir.z * t_in - z0) * inv
				var u_out := (origin.x + dir.x * t_out - x0) * inv
				var v_out := (origin.z + dir.z * t_out - z0) * inv
				var s_in := u_in - v_in
				var s_out := u_out - v_out
				if (s_in > 0.0 and s_out < 0.0) or (s_in < 0.0 and s_out > 0.0):
					# The diagonal u = v cuts the stretch in two: one triangle each.
					var t_mid := t_in + (t_out - t_in) * s_in / (s_in - s_out)
					var u_mid := (origin.x + dir.x * t_mid - x0) * inv
					var v_mid := (origin.z + dir.z * t_mid - z0) * inv
					var y_mid := origin.y + dir.y * t_mid
					var first := _stretch_hit(h00, h10, h01, h11, t_in, y_in, u_in, v_in, t_mid, y_mid, u_mid, v_mid)
					if first >= 0.0:
						return first
					var second := _stretch_hit(h00, h10, h01, h11, t_mid, y_mid, u_mid, v_mid, t_out, y_out, u_out, v_out)
					if second >= 0.0:
						return second
				else:
					var hit_t := _stretch_hit(h00, h10, h01, h11, t_in, y_in, u_in, v_in, t_out, y_out, u_out, v_out)
					if hit_t >= 0.0:
						return hit_t
		t_in = t_out
		if t_in >= t_end:
			break
		if next_x < next_z:
			cx += step_x
			next_x += delta_x
		elif next_z < next_x:
			cz += step_z
			next_z += delta_z
		else:
			cx += step_x
			cz += step_z
			next_x += delta_x
			next_z += delta_z
		# High above the ground again: the long jumps of the far march are safe (and cheaper than walking on).
		if cells % 8 == 0 and solid and y_out - low > 12.0:
			_walk_resume = t_in
			return -1.0
	return -1.0


## Hit of a straight stretch of ray (from (t_a, y_a, u_a, v_a) to (t_b, ...)) with the ONE triangle of a cell that the stretch lies
## in (u >= v: the triangle (0,0) (1,0) (1,1); else (0,0) (0,1) (1,1)). The gap to a plane is linear along the ray: the hit is where it
## reaches zero. -1 for none.
static func _stretch_hit(h00: float, h10: float, h01: float, h11: float, t_a: float, y_a: float, u_a: float, v_a: float,
		t_b: float, y_b: float, u_b: float, v_b: float) -> float:
	var below_diagonal := (u_a - v_a) + (u_b - v_b) >= 0.0
	var gap_a: float
	var gap_b: float
	if below_diagonal:
		gap_a = y_a - (h00 + u_a * (h10 - h00) + v_a * (h11 - h10))
		gap_b = y_b - (h00 + u_b * (h10 - h00) + v_b * (h11 - h10))
	else:
		gap_a = y_a - (h00 + v_a * (h01 - h00) + u_a * (h11 - h01))
		gap_b = y_b - (h00 + v_b * (h01 - h00) + u_b * (h11 - h01))
	if gap_a <= 0.0:
		return t_a
	if gap_b <= 0.0:
		return t_a + (t_b - t_a) * gap_a / (gap_a - gap_b)
	return -1.0


static func _make_hit(terrain: Terrain3D, origin: Vector3, dir: Vector3, t: float) -> Hit:
	var hit := Hit.new()
	hit.distance = t
	var p := origin + dir * t
	var h := height_at(terrain, p.x, p.z)
	hit.point = Vector3(p.x, h if not is_nan(h) else p.y, p.z)
	hit.normal = normal_at(terrain, p.x, p.z)
	return hit
