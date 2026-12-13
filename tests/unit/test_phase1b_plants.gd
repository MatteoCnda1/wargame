extends TestSuite
## Phase 1b, plants of the meadow and the water margin: where the reeds, cattails and
## flowers may stand (reeds only along the water, nothing on the road, in the ford
## or at the cave entrance), how many of them there are, and that the placement is
## the same every time. Scatters the real rules of battle_01 over a 256 m map with
## a river, a ford, a road, a cave and a forest.

const RULE_DIR := "res://game/data/vegetation/scatter/"
const WATER_RULES: Array[String] = ["reeds", "cattails"]
const FLOWER_RULES: Array[String] = ["daisies", "buttercups", "cornflowers", "poppies"]

var _builder: TerrainBuilder
var _layout: MapLayout
var _rules: Array[ScatterRule] = []
var _scatter: VegetationScatter


func before_all() -> void:
	_layout = _small_layout()
	_builder = TerrainBuilder.new(_layout)
	_builder.build()
	for rule_name in WATER_RULES + FLOWER_RULES:
		_rules.append(load(RULE_DIR + rule_name + ".tres") as ScatterRule)
	_scatter = VegetationScatter.new(_builder)
	_scatter.scatter(_rules)


func _small_layout() -> MapLayout:
	var layout := MapLayout.new()
	layout.map_name = "test_plants"
	layout.size = 256
	layout.region_size = 64
	layout.border_width = 20.0
	layout.nav_margin = 10.0
	layout.movement = load("res://game/data/navigation/infantry_movement.tres")
	var river := MapRiver.new()
	river.points = PackedVector2Array([Vector2(-20, -128), Vector2(0, 0), Vector2(-10, 128)])
	river.valley_width = 40.0
	river.water_level = 15.0
	var ford := MapFord.new()
	ford.position = Vector2(0, 0)
	river.fords = [ford]
	layout.river = river
	var road := MapPath.new()
	road.points = PackedVector2Array([Vector2(-128, 10), Vector2(128, -5)])
	layout.roads = [road]
	var cave := MapCave.new()
	cave.points = PackedVector3Array([Vector3(-60, 0, -45), Vector3(-60, 1, -75)])
	cave.widths = PackedFloat32Array([5, 5])
	cave.heights = PackedFloat32Array([4, 4])
	cave.open_end = false
	layout.caves = [cave]
	var forest := MapZone.new()
	forest.center = Vector2(-70, 70)
	forest.radius = 30.0
	layout.forests = [forest]
	layout.ground = load("res://game/data/terrain/ground_temperate.tres")
	return layout


func _positions(rule_name: String) -> PackedVector2Array:
	var points := PackedVector2Array()
	for batch in _scatter.batches:
		if batch.rule.rule_name == rule_name:
			for t in batch.transforms:
				points.append(Vector2(t.origin.x, t.origin.z))
	return points


func test_reeds_stand_only_along_the_water() -> bool:
	var half_width := _layout.river.width * 0.5
	for rule_name in WATER_RULES:
		var rule := _rule(rule_name)
		var points := _positions(rule_name)
		check(points.size() > 20, "%s: reeds are placed (%d)" % [rule_name, points.size()])
		var outside := 0
		for p in points:
			var edge_distance := _builder.river_field.distance[_builder.index_of(p)] - half_width
			if edge_distance < -rule.water_inside - 0.01 or edge_distance > rule.water_outside + 0.01:
				outside += 1
		check_eq(outside, 0, "%s: every clump is within %.0f m of the water edge" % [rule_name, rule.water_outside])
	for rule_name in FLOWER_RULES:
		var near := 0
		for p in _positions(rule_name):
			if _builder.river_field.distance[_builder.index_of(p)] < _layout.river.width + 4.0:
				near += 1
		check_eq(near, 0, "%s: flowers keep away from the river" % rule_name)
	return true


func test_nothing_on_roads_fords_and_cave_entrances() -> bool:
	# Known places of the test map (see _small_layout), with fixed distances that do
	# not depend on the margins of the rules: the road runs from (-128, 10) to
	# (128, -5), the ford is at the origin, the cave mouth near (-60, -50).
	for rule in _rules:
		var on_road := 0
		var in_ford := 0
		var at_cave := 0
		for p in _positions(rule.rule_name):
			var road_y := lerpf(10.0, -5.0, (p.x + 128.0) / 256.0)
			if absf(p.y - road_y) < 3.0:
				on_road += 1
			if p.length() < 6.0:
				in_ford += 1
			if p.distance_to(Vector2(-60, -50)) < 6.0:
				at_cave += 1
		check_eq(on_road, 0, "%s: nothing on the road" % rule.rule_name)
		check_eq(in_ford, 0, "%s: nothing in the ford" % rule.rule_name)
		check_eq(at_cave, 0, "%s: nothing at the cave" % rule.rule_name)
	return true


## The rule that decides where a plant may not grow, on points whose answer is known.
func test_blocked_known_points() -> bool:
	var road_y := lerpf(10.0, -5.0, (60.0 + 128.0) / 256.0)
	var ford: MapFord = _layout.river.fords[0]
	var ford_edge := ford.length * 0.5
	for rule_name in FLOWER_RULES:
		var rule := _rule(rule_name)
		var blocked := func(p: Vector2) -> bool: return _scatter._blocked(rule, _builder.index_of(p), p)
		check(blocked.call(Vector2(60, road_y)), "%s: blocked on the road" % rule_name)
		check(blocked.call(Vector2(0, 0)), "%s: blocked in the ford" % rule_name)
		check(blocked.call(Vector2(-60, -50)), "%s: blocked at the cave entrance" % rule_name)
		check(blocked.call(Vector2(-20, -60)), "%s: blocked beside the water" % rule_name)
		check(not blocked.call(Vector2(80, 85)), "%s: free in the open meadow" % rule_name)
	for rule_name in WATER_RULES:
		var rule := _rule(rule_name)
		var blocked := func(p: Vector2) -> bool: return _scatter._blocked(rule, _builder.index_of(p), p)
		check(blocked.call(Vector2(80, 85)), "%s: blocked far from the water" % rule_name)
		check(blocked.call(Vector2(60, road_y)), "%s: blocked on the road" % rule_name)
		# Along the bank, just outside the ford: allowed, then blocked inside the ford
		# margin (the river runs from (-20, -128) to (0, 0), the bank is 8 m from it).
		var bank := Vector2(-12.4, -64.0)
		var near_ford := Vector2(-1.0, -ford_edge - 0.5)
		if rule.ford_clearance > 0.0:
			check(blocked.call(near_ford + Vector2(-9.0, 0.0)), "%s: blocked inside the ford margin" % rule_name)
		check(not blocked.call(bank + Vector2(-9.0, 0.0)), "%s: allowed on the bank far from the ford" % rule_name)
	return true


func test_densities_stay_within_bounds() -> bool:
	for rule in _rules:
		var count: int = _scatter.placed.get(rule.rule_name, 0)
		var expected: float = _scatter.expected.get(rule.rule_name, 0.0)
		check(count > 0, "%s: some instances are placed" % rule.rule_name)
		check(count <= expected * 1.2 + 10.0, "%s: placed %d stays near what the density asks (%.0f)" % [rule.rule_name, count, expected])
		# Never denser than one instance per spacing cell.
		var map_hectares := _layout.size * _layout.size / VegetationScatter.HECTARE
		var most := map_hectares * VegetationScatter.HECTARE / (rule.spacing * rule.spacing * 0.5)
		check(count <= most, "%s: %d instances respect the spacing" % [rule.rule_name, count])
		var max_density := maxf(rule.open_density, rule.forest_density) * 2.5
		check(float(count) / map_hectares <= max_density, "%s: at most %.0f per hectare" % [rule.rule_name, max_density])
	check(_scatter.warnings.is_empty(), "no rule asks for more than its spacing allows: %s" % [_scatter.warnings])
	return true


func test_flowers_gather_in_patches() -> bool:
	for rule_name in FLOWER_RULES:
		var rule := _rule(rule_name)
		check(rule.clustering >= 0.9 and rule.patch_frequency > 0.0, "%s gathers in patches of its own" % rule_name)
		# Patches: the counts per 16 m square vary much more than for flowers thrown
		# at random (dispersion index, variance over mean: 1 for those).
		var counts := PackedFloat32Array()
		counts.resize(256)
		for p in _positions(rule_name):
			var cell := clampi(floori((p.x + 128.0) / 16.0), 0, 15) + 16 * clampi(floori((p.y + 128.0) / 16.0), 0, 15)
			counts[cell] += 1.0
		var mean := 0.0
		for c in counts:
			mean += c / 256.0
		var variance := 0.0
		for c in counts:
			variance += (c - mean) * (c - mean) / 256.0
		check(variance / maxf(mean, 0.001) > 1.5, "%s: flowers are patchy (dispersion index %.1f)" % [rule_name, variance / maxf(mean, 0.001)])
	return true


func test_each_colour_has_its_own_patches() -> bool:
	var squares := {}
	for rule_name in FLOWER_RULES:
		var cells := {}
		for p in _positions(rule_name):
			cells[Vector2i(floori(p.x / 8.0), floori(p.y / 8.0))] = true
		squares[rule_name] = cells
	var shared := 0
	var daisy_squares: Dictionary = squares["daisies"]
	for cell in daisy_squares:
		if (squares["poppies"] as Dictionary).has(cell):
			shared += 1
	check(shared < daisy_squares.size() * 0.6, "daisies and poppies do not grow in the same squares (%d of %d)" % [shared, daisy_squares.size()])
	return true


func test_plants_sit_on_the_ground_and_placement_is_repeatable() -> bool:
	var off_ground := 0
	for batch in _scatter.batches:
		for t in batch.transforms:
			var ground := _builder.height_at.call(Vector2(t.origin.x, t.origin.z)) as float
			if absf(t.origin.y - (ground - batch.rule.sink)) > 0.12:
				off_ground += 1
	check_eq(off_ground, 0, "every plant stands on the terrain")
	var again := VegetationScatter.new(_builder)
	again.scatter(_rules)
	check_eq(again.instance_count(), _scatter.instance_count(), "same layout, same number of plants")
	var first_hash := 0
	var second_hash := 0
	for k in _scatter.batches.size():
		first_hash = hash([first_hash, _scatter.batches[k].transforms])
		second_hash = hash([second_hash, again.batches[k].transforms])
	check_eq(second_hash, first_hash, "same layout, same positions")
	return true


func test_rules_exist_in_the_map_layout() -> bool:
	var layout := load("res://maps/battle_01/battle_01_layout.tres") as MapLayout
	var names: Array[String] = []
	for rule in layout.vegetation:
		names.append(rule.rule_name)
	for rule_name in WATER_RULES + FLOWER_RULES:
		check(names.has(rule_name), "battle_01 scatters %s" % rule_name)
	return true


func _rule(rule_name: String) -> ScatterRule:
	for rule in _rules:
		if rule.rule_name == rule_name:
			return rule
	return null
