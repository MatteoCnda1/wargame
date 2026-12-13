extends TestSuite
## Phase 1b, bushes and stumps: a bush that reads as a bush (a wide, low, leafy
## shrub with many stems, not a thin sapling), and procedural stumps that stand up
## as stumps (cut top with growth rings, broken, rotten) instead of a rock mound.

const BUSH_SPECIES := "res://game/data/vegetation/bush.tres"
const RULE_DIR := "res://game/data/vegetation/scatter/"
const TREE_DIR := "res://assets/models/vegetation/trees/"
const STUMP_DIR := "res://assets/models/vegetation/stumps/"
const STUMP_SCENES: Array[String] = [
	"stump_cut_0", "stump_cut_1", "stump_broken_0", "stump_broken_1", "stump_rotten_0", "stump_rotten_1",
]

var _builder: TerrainBuilder
var _layout: MapLayout
var _scatter: VegetationScatter
var _rules: Array[ScatterRule] = []


func before_all() -> void:
	_layout = MapLayout.new()
	_layout.map_name = "test_bush"
	_layout.size = 256
	_layout.region_size = 64
	_layout.border_width = 20.0
	_layout.nav_margin = 10.0
	_layout.movement = load("res://game/data/navigation/infantry_movement.tres")
	var river := MapRiver.new()
	river.points = PackedVector2Array([Vector2(-20, -128), Vector2(0, 0), Vector2(-10, 128)])
	river.valley_width = 40.0
	river.water_level = 15.0
	_layout.river = river
	var road := MapPath.new()
	road.points = PackedVector2Array([Vector2(-128, 10), Vector2(128, -5)])
	_layout.roads = [road]
	var cave := MapCave.new()
	cave.points = PackedVector3Array([Vector3(-60, 0, -45), Vector3(-60, 1, -75)])
	cave.widths = PackedFloat32Array([5, 5])
	cave.heights = PackedFloat32Array([4, 4])
	cave.open_end = false
	_layout.caves = [cave]
	var forest := MapZone.new()
	forest.center = Vector2(-70, 70)
	forest.radius = 45.0
	var forest_east := MapZone.new()
	forest_east.center = Vector2(80, -70)
	forest_east.radius = 40.0
	_layout.forests = [forest, forest_east]
	_layout.ground = load("res://game/data/terrain/ground_temperate.tres")
	_builder = TerrainBuilder.new(_layout)
	_builder.build()
	for rule_name in ["bushes", "stumps"]:
		_rules.append(load(RULE_DIR + rule_name + ".tres") as ScatterRule)
	_scatter = VegetationScatter.new(_builder)
	_scatter.scatter(_rules)


func _mesh_triangles(mesh: Mesh) -> int:
	var count := 0
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		count += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 if arrays[Mesh.ARRAY_INDEX] != null and (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return count


func test_bush_is_a_low_wide_shrub() -> bool:
	var species := load(BUSH_SPECIES) as TreeSpecies
	check(species != null, "bush species loads")
	check(species.height_max <= 3.0 and species.height_min >= 0.8, "a bush is 1 to 3 m tall (%.1f..%.1f)" % [species.height_min, species.height_max])
	check(species.branch_count >= 12, "many stems from the base (%d)" % species.branch_count)
	check(species.crown_start <= 0.1, "the foliage starts near the ground")
	check(species.crown_width >= 0.5, "the crown is wide (%.2f of its height)" % species.crown_width)
	check(species.leaf_card_size < 1.2, "small leaf cards (%.2f m)" % species.leaf_card_size)
	var leaves := species.leaf_material as ShaderMaterial
	check(leaves != null and leaves.shader.resource_path.ends_with("foliage.gdshader"), "the leaves use the foliage shader (common wind)")
	if leaves != null:
		check(float(leaves.get_shader_parameter(&"wind_reference_height")) <= 3.0, "the leaves sway at the bush's own height")
	return true


func test_bush_variants_have_three_levels_of_detail() -> bool:
	for v in 4:
		var scene := load(TREE_DIR + "bush_%d.tscn" % v) as PackedScene
		check(scene != null, "bush_%d exists" % v)
		var root := scene.instantiate()
		check_eq(root.get_child_count(), 3, "bush_%d has three LODs" % v)
		var previous := 1 << 30
		for lod in root.get_child_count():
			var node := root.get_child(lod) as MeshInstance3D
			check_eq(node.name, StringName("BushLOD%d" % lod), "bush_%d LOD node name" % v)
			check(node.transform.is_equal_approx(Transform3D.IDENTITY), "bush_%d keeps the identity transform" % v)
			var triangles := _mesh_triangles(node.mesh)
			check(triangles < previous, "bush_%d: each LOD is lighter (%d)" % [v, triangles])
			previous = triangles
		var lod0 := (root.get_child(0) as MeshInstance3D).mesh
		check(_mesh_triangles(lod0) <= 3000, "bush_%d stays light enough to scatter (%d triangles)" % [v, _mesh_triangles(lod0)])
		var box := lod0.get_aabb()
		var rule := load(RULE_DIR + "bushes.tres") as ScatterRule
		# The trunk starts 0.6 m under the ground: the height is the top of the box.
		var tallest := box.end.y * rule.scale_max
		var smallest := box.end.y * rule.scale_min
		check(tallest <= 2.6 and smallest >= 1.2, "bush_%d is bush-sized once scattered (%.1f to %.1f m)" % [v, smallest, tallest])
		check(box.size.x * rule.scale_min >= 1.4, "bush_%d is wide (%.1f m at the smallest)" % [v, box.size.x * rule.scale_min])
		check(box.size.x > box.end.y * 0.9, "bush_%d is at least as wide as it is high (%.1f x %.1f m)" % [v, box.size.x, box.end.y])
		root.free()
	return true


func test_stumps_are_built_to_stand_out() -> bool:
	for stump_name in STUMP_SCENES:
		var scene := load(STUMP_DIR + stump_name + ".tscn") as PackedScene
		check(scene != null, "%s exists" % stump_name)
		var root := scene.instantiate()
		check_eq(root.get_child_count(), 3, "%s has three LODs" % stump_name)
		var previous := 1 << 30
		for lod in root.get_child_count():
			var node := root.get_child(lod) as MeshInstance3D
			check(node.transform.is_equal_approx(Transform3D.IDENTITY), "%s keeps the identity transform" % stump_name)
			var triangles := _mesh_triangles(node.mesh)
			check(triangles < previous, "%s: each LOD is lighter (%d)" % [stump_name, triangles])
			previous = triangles
		var lod0 := (root.get_child(0) as MeshInstance3D).mesh
		check_eq(lod0.get_surface_count(), 2, "%s: bark and cut wood are separate surfaces" % stump_name)
		var box := lod0.get_aabb()
		check(absf(box.position.y) < 0.01, "%s: the lowest point is on the ground" % stump_name)
		check(box.size.y >= 0.4 and box.size.y <= 1.5, "%s: knee to waist high (%.2f m)" % [stump_name, box.size.y])
		check(box.size.x >= 0.6, "%s: wide as a trunk (%.2f m)" % [stump_name, box.size.x])
		check(root.get_meta(&"trunk_radius", 0.0) > 0.2, "%s carries its collision radius" % stump_name)
		root.free()
	return true


func test_stump_rule_keeps_the_old_distribution() -> bool:
	var rule := load(RULE_DIR + "stumps.tres") as ScatterRule
	check_eq(rule.scenes.size(), STUMP_SCENES.size(), "the rule uses every stump variant")
	# The new models replace the old one on the old distribution: same count (about
	# 30 on the map), none in the open, so that the navmesh stays about the same.
	check(rule.scale_min >= 0.75 and rule.scale_max <= 1.3, "stumps keep the old size range (%.2f to %.2f)" % [rule.scale_min, rule.scale_max])
	check(rule.forest_density >= 6.0 and rule.forest_density <= 9.0, "stumps keep the old forest density (%.1f per hectare)" % rule.forest_density)
	check_eq(rule.open_density, 0.0, "no stumps in the open")
	check(rule.collision, "stumps are solid")
	return true


func test_bushes_and_stumps_respect_the_ground_rules() -> bool:
	for rule in _rules:
		var points: Array[Vector2] = []
		for batch in _scatter.batches:
			if batch.rule == rule:
				for t in batch.transforms:
					points.append(Vector2(t.origin.x, t.origin.z))
		check(points.size() > 0, "%s: placed on the small map (%d)" % [rule.rule_name, points.size()])
		var on_road := 0
		var in_water := 0
		var at_cave := 0
		for p in points:
			var i := _builder.index_of(p)
			if _builder.road_fields[0].distance[i] < _layout.roads[0].width * 0.5 + rule.road_clearance - 0.01:
				on_road += 1
			if _builder.river_field.distance[i] < _layout.river.width + rule.water_clearance - 0.01:
				in_water += 1
			if _builder.caves[0].field.distance[i] < rule.cave_clearance - 0.01:
				at_cave += 1
		check_eq(on_road, 0, "%s: nothing on the road" % rule.rule_name)
		check_eq(in_water, 0, "%s: nothing in the water" % rule.rule_name)
		check_eq(at_cave, 0, "%s: nothing at the cave" % rule.rule_name)
		var count: int = _scatter.placed.get(rule.rule_name, 0)
		var maximum := maxf(rule.forest_density, rule.open_density) * 2.5 * (_layout.size * _layout.size / VegetationScatter.HECTARE)
		check(float(count) <= maximum, "%s: density within bounds (%d)" % [rule.rule_name, count])
	check(_scatter.warnings.is_empty(), "no rule asks more than its spacing allows: %s" % [_scatter.warnings])
	return true


func test_bushes_gather_at_forest_edges() -> bool:
	var rule := load(RULE_DIR + "bushes.tres") as ScatterRule
	check(rule.forest_edge_only, "bushes favour the edge of the forest")
	var edge := 0
	var total := 0
	for batch in _scatter.batches:
		if batch.rule != rule:
			continue
		for t in batch.transforms:
			total += 1
			var forest := _builder.forest_mask(Vector2(t.origin.x, t.origin.z))
			if forest > 0.02 and forest < 0.98:
				edge += 1
	check(total > 0 and float(edge) / maxf(total, 1.0) > 0.3, "a good share of the bushes stand in the transition (%d of %d)" % [edge, total])
	return true
