class_name VegetationScatter
extends RefCounted
## Places the instances of each ScatterRule over a built terrain: jittered grid
## candidates kept with the probability given by the rule density, filtered by
## altitude, slope, roads, river and caves, and spaced from everything already
## placed. Deterministic for a given layout seed.

## Result for one scene variant of one rule.
class Batch:
	var rule: ScatterRule
	var scene: PackedScene
	var transforms: Array[Transform3D] = []
	## Per-instance tint (multiplies the vertex color of the foliage).
	var colors := PackedColorArray()
	## Per instance: radius checked around the base for the ground height, and
	## index in `colliders` (-1 without collision).
	var footprints := PackedFloat32Array()
	var collider_ids := PackedInt32Array()


const HECTARE := 10000.0
## Occupancy grid cell, in meters.
const CELL := 4.0

var builder: TerrainBuilder
var batches: Array[Batch] = []
var colliders := TreeColliderSet.new()

var _rng := RandomNumberGenerator.new()
var _cluster := FastNoiseLite.new()
var _occupied := {}
var _max_spacing := 0.0


func _init(terrain_builder: TerrainBuilder) -> void:
	builder = terrain_builder
	_cluster.seed = builder.layout.seed + 4242
	_cluster.frequency = 0.012
	_cluster.fractal_octaves = 3


func scatter(rules: Array[ScatterRule]) -> void:
	for rule in rules:
		_max_spacing = maxf(_max_spacing, rule.spacing)
	for r in rules.size():
		var rule := rules[r]
		if rule.scenes.is_empty():
			continue
		_rng.seed = builder.layout.seed * 7919 + r * 104729
		var variant_batches: Array[Batch] = []
		var meta: Array[Vector2] = []
		for scene in rule.scenes:
			var batch := Batch.new()
			batch.rule = rule
			batch.scene = scene
			variant_batches.append(batch)
			batches.append(batch)
			meta.append(_scene_meta(scene))
		_scatter_rule(rule, variant_batches, meta)


func instance_count() -> int:
	var total := 0
	for batch in batches:
		total += batch.transforms.size()
	return total


func _scatter_rule(rule: ScatterRule, variant_batches: Array[Batch], meta: Array[Vector2]) -> void:
	var half := builder.layout.half_size()
	var step := rule.spacing
	var cells := int(builder.layout.size / step)
	var cell_area := step * step
	for cz in cells:
		for cx in cells:
			var p := Vector2(-half + (cx + _rng.randf()) * step, -half + (cz + _rng.randf()) * step)
			# Draw the random numbers before any rejection so that changing a
			# filter does not reshuffle the whole map.
			var roll := _rng.randf()
			var variant := _rng.randi_range(0, variant_batches.size() - 1)
			var yaw := _rng.randf_range(0.0, TAU)
			var scale := _rng.randf_range(rule.scale_min, rule.scale_max)
			var tint := Color(_rng.randf_range(0.88, 1.06), _rng.randf_range(0.92, 1.04), _rng.randf_range(0.9, 1.0))
			var density := _density(rule, p)
			if density <= 0.0 or roll >= density * cell_area / HECTARE:
				continue
			if not _is_free(p, rule.spacing):
				continue
			var footprint := meta[variant].x * scale + 0.3
			var y := _footprint_floor(builder.height_at, p, footprint) - rule.sink
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale)
			var batch := variant_batches[variant]
			batch.transforms.append(Transform3D(basis, Vector3(p.x, y, p.y)))
			batch.colors.append(tint)
			batch.footprints.append(footprint)
			batch.collider_ids.append(-1)
			_occupy(p, rule.spacing)
			if rule.collision and meta[variant].x > 0.0:
				batch.collider_ids[-1] = colliders.size()
				colliders.add(Vector3(p.x, y, p.y), meta[variant].x * scale * rule.collision_radius_scale, meta[variant].y * scale)


## Sets the instances on the final ground surface. `height` maps a world (x, z)
## to the ground height; TerrainBuilder.height_at interpolates bilinearly, the
## terrain mesh does not, which differs by up to meters on rugged ground.
func settle(height: Callable) -> void:
	for batch in batches:
		var sink := batch.rule.sink
		for k in batch.transforms.size():
			var t := batch.transforms[k]
			var p := Vector2(t.origin.x, t.origin.z)
			var floor_y := _footprint_floor(height, p, batch.footprints[k])
			# No terrain under any probe: keep the builder height.
			if is_finite(floor_y):
				t.origin.y = floor_y - sink
			batch.transforms[k] = t
			var c := batch.collider_ids[k]
			if c >= 0:
				var trunk := colliders.trunks[c]
				trunk.y = t.origin.y
				colliders.trunks[c] = trunk


## Instances per hectare wanted at `p`, 0 where the rule cannot place anything.
func _density(rule: ScatterRule, p: Vector2) -> float:
	var i := builder.index_of(p)
	if i < 0 or builder.holes[i] != 0:
		return 0.0
	var h := builder.heights[i]
	var altitude := smoothstep(rule.altitude_min - rule.altitude_fade, rule.altitude_min, h) \
		* (1.0 - smoothstep(rule.altitude_max, rule.altitude_max + rule.altitude_fade, h))
	if altitude <= 0.0 or builder.slope_at(i) > rule.slope_max:
		return 0.0
	if _blocked(rule, i):
		return 0.0
	var forest := builder.forest_mask(p)
	var cluster := 1.0
	if rule.clustering > 0.0:
		var noise := _cluster.get_noise_2dv(p) * 0.5 + 0.5
		# Keeps the mean density about the same while gathering instances.
		cluster = lerpf(1.0, 2.5 * smoothstep(0.45, 0.75, noise), rule.clustering)
	var density := rule.forest_density * forest + rule.open_density * (1.0 - forest) * cluster
	if rule.border_density > 0.0:
		var half := builder.layout.half_size()
		var edge := half - maxf(absf(p.x), absf(p.y))
		var margin := builder.layout.nav_margin
		density = maxf(density, rule.border_density * (1.0 - smoothstep(margin * 0.5, margin, edge)) * cluster)
	return density * altitude


## Roads, river and caves keep their surroundings clear.
func _blocked(rule: ScatterRule, i: int) -> bool:
	var layout := builder.layout
	for r in layout.roads.size():
		if builder.road_fields[r].distance[i] < layout.roads[r].width * 0.5 + rule.road_clearance:
			return true
	if layout.river != null and builder.river_field.distance[i] < layout.river.width + rule.water_clearance:
		return true
	for cave in builder.caves:
		if cave.field.distance[i] < rule.cave_clearance:
			return true
	return false


func _is_free(p: Vector2, spacing: float) -> bool:
	var reach := int(ceilf(_max_spacing / CELL))
	var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var key := c + Vector2i(dx, dz)
			if not _occupied.has(key):
				continue
			for other: Vector3 in _occupied[key]:
				if p.distance_to(Vector2(other.x, other.y)) < (spacing + other.z) * 0.5:
					return false
	return true


func _occupy(p: Vector2, spacing: float) -> void:
	var key := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	if not _occupied.has(key):
		_occupied[key] = []
	_occupied[key].append(Vector3(p.x, p.y, spacing))


## Lowest ground around the base, so that no side of the trunk floats on a slope.
## Probes off the terrain (map edge, holes) return NaN and are skipped; NaN when
## every probe misses. A NaN trunk must never reach the physics server: one body
## with NaN bounds hides its neighbours from Jolt's ray casts.
static func _footprint_floor(height: Callable, p: Vector2, radius: float) -> float:
	var y := INF
	for k in 7:
		var probe := p
		if k > 0:
			var a := TAU * (k - 1) / 6.0
			probe += Vector2(cos(a), sin(a)) * radius
		var h: float = height.call(probe)
		if is_finite(h):
			y = minf(y, h)
	return y if is_finite(y) else NAN


## (trunk radius, bole height) stored on the scene root by the generator.
static func _scene_meta(scene: PackedScene) -> Vector2:
	var state := scene.get_state()
	var radius := 0.0
	var bole := 0.0
	for k in state.get_node_property_count(0):
		match state.get_node_property_name(0, k):
			&"metadata/trunk_radius":
				radius = state.get_node_property_value(0, k)
			&"metadata/bole_height":
				bole = state.get_node_property_value(0, k)
	return Vector2(radius, bole)
