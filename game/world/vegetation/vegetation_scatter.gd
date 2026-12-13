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
var warnings := PackedStringArray()
## Per rule name: instances the density asked for (before the spacing checks) and
## instances placed. Comparing the two shows how much the spacing removes.
var expected: Dictionary[String, float] = {}
var placed: Dictionary[String, int] = {}

var _rng := RandomNumberGenerator.new()
## Patch noise of the rule being scattered (see ScatterRule.patch_frequency).
var _patches := FastNoiseLite.new()
var _cluster := FastNoiseLite.new()
var _tuft := FastNoiseLite.new()
## Occupancy grid: per cell, (x, z, spacing) of the instances placed in it.
var _occupied: Dictionary[Vector2i, PackedVector3Array] = {}
var _max_spacing := 0.0


func _init(terrain_builder: TerrainBuilder) -> void:
	builder = terrain_builder
	_cluster.seed = builder.layout.seed + 4242
	_cluster.frequency = 0.012
	_cluster.fractal_octaves = 3
	_tuft.seed = builder.layout.seed + 5353
	_tuft.frequency = 0.1
	_tuft.fractal_octaves = 2


func scatter(rules: Array[ScatterRule]) -> void:
	for rule in rules:
		_max_spacing = maxf(_max_spacing, rule.spacing)
	for r in rules.size():
		var rule := rules[r]
		if rule.scenes.is_empty():
			continue
		_rng.seed = builder.layout.seed * 7919 + r * 104729
		_patches.seed = builder.layout.seed * 3571 + r * 8191
		_patches.frequency = maxf(rule.patch_frequency, 0.001)
		_patches.fractal_octaves = 2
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
	# Rounded up so that the last row and column reach the map edge; candidates
	# past it are rejected below.
	var cells := ceili(builder.layout.size / step)
	var cell_area := step * step
	var saturated := false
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
			# The terrain spans its pixels, from -half to half - 1 m.
			if maxf(p.x, p.y) > half - 1.0:
				continue
			var density := _density(rule, p)
			var chance := density * cell_area / HECTARE
			if chance > 1.0 and not saturated:
				# One candidate per cell: the density cannot go higher.
				saturated = true
				warnings.append("%s: %.0f per hectare asked, at most %.0f with a spacing of %.1f m" % [
					rule.rule_name, density, HECTARE / cell_area, step])
			if density <= 0.0:
				continue
			expected[rule.rule_name] = expected.get(rule.rule_name, 0.0) + minf(chance, 1.0)
			if roll >= chance:
				continue
			if not _is_free(p, rule.spacing):
				continue
			var footprint := 0.0
			if rule.footprint_scale > 0.0:
				footprint = meta[variant].x * scale * rule.footprint_scale + 0.3
			var y := _footprint_floor(builder.height_at, p, footprint) - rule.sink
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale)
			var batch := variant_batches[variant]
			batch.transforms.append(Transform3D(basis, Vector3(p.x, y, p.y)))
			batch.colors.append(tint)
			batch.footprints.append(footprint)
			batch.collider_ids.append(-1)
			_occupy(p, rule.spacing)
			placed[rule.rule_name] = placed.get(rule.rule_name, 0) + 1
			if rule.collision and meta[variant].x > 0.0:
				batch.collider_ids[-1] = colliders.size()
				colliders.add(Vector3(p.x, y, p.y), meta[variant].x * scale * rule.collision_radius_scale, meta[variant].y * scale, rule.collision_min_height)


## Instances per hectare wanted at `p`, 0 where the rule cannot place anything.
func _density(rule: ScatterRule, p: Vector2) -> float:
	var i := builder.index_of(p)
	if i < 0 or builder.holes[i] != 0:
		return 0.0
	var half := builder.layout.half_size()
	var edge := half - maxf(absf(p.x), absf(p.y))
	if rule.playable_only and edge < builder.layout.nav_margin:
		return 0.0
	var h := builder.heights[i]
	var altitude := smoothstep(rule.altitude_min - rule.altitude_fade, rule.altitude_min, h) \
		* (1.0 - smoothstep(rule.altitude_max, rule.altitude_max + rule.altitude_fade, h))
	var slope := builder.slope_at(i)
	if altitude <= 0.0 or slope > rule.slope_max or slope < rule.slope_min:
		return 0.0
	if _blocked(rule, i, p):
		return 0.0
	var forest := builder.forest_mask(p)
	var forest_weight := forest
	if rule.forest_edge_only:
		forest_weight = 4.0 * forest * (1.0 - forest)
	var cluster := 1.0
	if rule.clustering > 0.0:
		var noise := (_patches if rule.patch_frequency > 0.0 else _cluster).get_noise_2dv(p) * 0.5 + 0.5
		# Keeps the mean density about the same while gathering instances.
		if rule.patch_frequency > 0.0:
			cluster = lerpf(1.0, 3.0 * smoothstep(rule.patch_threshold, rule.patch_threshold + 0.2, noise), rule.clustering)
		else:
			cluster = lerpf(1.0, 2.5 * smoothstep(0.45, 0.75, noise), rule.clustering)
	var forest_cluster := 1.0
	if rule.forest_clustering > 0.0:
		var tuft_noise := _tuft.get_noise_2dv(p) * 0.5 + 0.5
		forest_cluster = lerpf(1.0, 2.5 * smoothstep(0.45, 0.75, tuft_noise), rule.forest_clustering)
	var density := rule.forest_density * forest_weight * forest_cluster + rule.open_density * (1.0 - forest) * cluster
	if rule.border_density > 0.0:
		var margin := builder.layout.nav_margin
		density = maxf(density, rule.border_density * (1.0 - smoothstep(margin * 0.5, margin, edge)) * cluster)
	return density * altitude


## Roads, river and caves keep their surroundings clear.
func _blocked(rule: ScatterRule, i: int, p: Vector2) -> bool:
	var layout := builder.layout
	for r in layout.roads.size():
		if builder.road_fields[r].distance[i] < layout.roads[r].width * 0.5 + rule.road_clearance:
			return true
	if layout.river != null:
		var river_distance := builder.river_field.distance[i]
		if rule.near_water:
			# Distance from the water edge: negative inside the water.
			var from_edge := river_distance - layout.river.width * 0.5
			if from_edge < -rule.water_inside or from_edge > rule.water_outside:
				return true
		elif river_distance < layout.river.width + rule.water_clearance:
			return true
		if rule.ford_clearance > 0.0:
			for ford in layout.river.fords:
				if p.distance_to(ford.position) < ford.length * 0.5 + rule.ford_clearance:
					return true
	elif rule.near_water:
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
			for other in _occupied[key]:
				if p.distance_to(Vector2(other.x, other.y)) < (spacing + other.z) * 0.5:
					return false
	return true


func _occupy(p: Vector2, spacing: float) -> void:
	var key := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
	var cell: PackedVector3Array = _occupied.get(key, PackedVector3Array())
	cell.append(Vector3(p.x, p.y, spacing))
	_occupied[key] = cell


## Lowest ground around the base, so that no side of the trunk floats on a slope.
## `height` is TerrainBuilder.height_at: bilinear, within 0.09 m of the terrain
## collision, and clamped to the map so never NaN. Terrain3D's data.get_height()
## is not a substitute: it reads the pixel without interpolation (up to 2.5 m
## off on slopes) and returns NaN outside the regions.
static func _footprint_floor(height: Callable, p: Vector2, radius: float) -> float:
	var y: float = height.call(p)
	for k in 6:
		var a := TAU * k / 6.0
		y = minf(y, height.call(p + Vector2(cos(a), sin(a)) * radius))
	return y


## (trunk radius, bole height) stored on the scene root by the tree generator.
## Other scenes (rocks): the radius of a cylinder inside the LOD0 mesh bounding
## box, and its top. The LOD node's own transform is left out: Terrain3D's
## instancer ignores it and draws the mesh at the instance origin.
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
	if radius > 0.0:
		return Vector2(radius, bole)
	var root := scene.instantiate()
	var lod0 := root.get_child(0) as MeshInstance3D if root.get_child_count() > 0 else null
	var meta := Vector2.ZERO
	if lod0 != null and lod0.mesh != null:
		var box := lod0.mesh.get_aabb()
		meta = Vector2(minf(box.size.x, box.size.z) * 0.5 * 0.85, box.end.y)
	root.free()
	return meta
