class_name TerrainErosion
extends RefCounted
## Particle hydraulic erosion on a square height grid (see ErosionSettings).
## TerrainBuilder runs it on a downsampled copy of the map, then adds the change
## in height back at full resolution and keeps the masks for texturing.
## Deterministic for a given seed.

var settings: ErosionSettings
## Side of the grid in cells.
var size: int
## Heights in meters, changed in place by run().
var heights := PackedFloat32Array()
## Erosion multiplier per cell (0 protects the cell, 1 is full erosion).
var strength := PackedFloat32Array()
## Water that ran through each cell, summed over all droplets.
var flow := PackedFloat32Array()

## Brush as offsets from the center cell, with weights summing to 1. Cells
## closer to the edge than `_reach` use a clipped copy (_erode_near_edge).
var _brush := PackedInt32Array()
var _brush_dx := PackedInt32Array()
var _brush_dy := PackedInt32Array()
var _brush_weights := PackedFloat32Array()
var _reach := 0


func _init(erosion: ErosionSettings, grid_size: int, grid_heights: PackedFloat32Array) -> void:
	settings = erosion
	size = grid_size
	heights = grid_heights
	strength.resize(size * size)
	strength.fill(1.0)
	flow.resize(size * size)
	flow.fill(0.0)


func run(seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	_build_brushes()
	var unit := settings.height_unit
	# Work in height units; scaled back at the end.
	var h := heights
	for i in h.size():
		h[i] /= unit
	var count := int(size * size * settings.droplets_per_cell)
	var limit := float(size - 1)
	var inertia := settings.inertia
	var lifetime := settings.max_lifetime
	var capacity := settings.capacity
	var min_capacity := settings.min_capacity
	var erode_speed := settings.erode_speed
	var deposit_speed := settings.deposit_speed
	var keep_water := 1.0 - settings.evaporation
	var gravity := settings.gravity
	for d in count:
		var x := rng.randf() * limit
		var y := rng.randf() * limit
		var dir_x := 0.0
		var dir_y := 0.0
		var speed := 1.0
		var water := 1.0
		var sediment := 0.0
		for step in lifetime:
			var cx := int(x)
			var cy := int(y)
			var cell := cy * size + cx
			var fx := x - cx
			var fy := y - cy
			# Height and gradient from the four corners of the cell.
			var h00 := h[cell]
			var h10 := h[cell + 1]
			var h01 := h[cell + size]
			var h11 := h[cell + size + 1]
			var grad_x := (h10 - h00) * (1.0 - fy) + (h11 - h01) * fy
			var grad_y := (h01 - h00) * (1.0 - fx) + (h11 - h10) * fx
			var height := h00 * (1.0 - fx) * (1.0 - fy) + h10 * fx * (1.0 - fy) + h01 * (1.0 - fx) * fy + h11 * fx * fy
			dir_x = dir_x * inertia - grad_x * (1.0 - inertia)
			dir_y = dir_y * inertia - grad_y * (1.0 - inertia)
			var length := sqrt(dir_x * dir_x + dir_y * dir_y)
			if length < 1e-9:
				break
			dir_x /= length
			dir_y /= length
			x += dir_x
			y += dir_y
			if x < 0.0 or y < 0.0 or x >= limit or y >= limit:
				break
			flow[cell] += water
			var nx := int(x)
			var ny := int(y)
			var ncell := ny * size + nx
			var gx := x - nx
			var gy := y - ny
			var new_height := h[ncell] * (1.0 - gx) * (1.0 - gy) + h[ncell + 1] * gx * (1.0 - gy) \
					+ h[ncell + size] * (1.0 - gx) * gy + h[ncell + size + 1] * gx * gy
			var drop := new_height - height
			var carry := maxf(-drop * speed * water * capacity, min_capacity)
			if sediment > carry or drop > 0.0:
				# Uphill: fill the pit behind, at most up to the new height.
				# Downhill and full: drop part of the load.
				var amount := minf(drop, sediment) if drop > 0.0 else (sediment - carry) * deposit_speed
				sediment -= amount
				h[cell] += amount * (1.0 - fx) * (1.0 - fy)
				h[cell + 1] += amount * fx * (1.0 - fy)
				h[cell + size] += amount * (1.0 - fx) * fy
				h[cell + size + 1] += amount * fx * fy
			else:
				# Never dig deeper than the drop: that would leave a pit.
				var amount := minf((carry - sediment) * erode_speed, -drop) * strength[cell]
				if cx >= _reach and cy >= _reach and cx < size - _reach and cy < size - _reach:
					for k in _brush.size():
						h[cell + _brush[k]] -= amount * _brush_weights[k]
				else:
					_erode_near_edge(h, cx, cy, amount)
				sediment += amount
			speed = sqrt(maxf(speed * speed - drop * gravity, 0.0))
			water *= keep_water
	for i in h.size():
		h[i] *= unit
	heights = h


## Cells within the brush radius, with weights falling off linearly with
## distance and summing to 1.
func _build_brushes() -> void:
	var radius := settings.brush_radius
	_reach = int(ceilf(radius))
	var total := 0.0
	for oy in range(-_reach, _reach + 1):
		for ox in range(-_reach, _reach + 1):
			var dist := sqrt(float(ox * ox + oy * oy))
			if dist >= radius:
				continue
			_brush.append(oy * size + ox)
			_brush_dx.append(ox)
			_brush_dy.append(oy)
			_brush_weights.append(1.0 - dist / radius)
			total += 1.0 - dist / radius
	for k in _brush_weights.size():
		_brush_weights[k] /= total


## The brush clipped to the grid, weights normalized again.
func _erode_near_edge(h: PackedFloat32Array, cx: int, cy: int, amount: float) -> void:
	var total := 0.0
	for k in _brush.size():
		var x := cx + _brush_dx[k]
		var y := cy + _brush_dy[k]
		if x >= 0 and y >= 0 and x < size and y < size:
			total += _brush_weights[k]
	for k in _brush.size():
		var x := cx + _brush_dx[k]
		var y := cy + _brush_dy[k]
		if x >= 0 and y >= 0 and x < size and y < size:
			h[y * size + x] -= amount * _brush_weights[k] / total
