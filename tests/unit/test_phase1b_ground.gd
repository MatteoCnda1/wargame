extends TestSuite
## Phase 1b, ground: damp soil along the water, worn grass kept discreet, colour
## variation at large scale, and the material settings that hide the repetition
## of the textures. Builds a small map (256 m) with a river, a ford, a road and
## a cave, then reads its control and colour maps.

const MATERIAL := "res://maps/battle_01/terrain_material.tres"
const LAYOUT := "res://maps/battle_01/battle_01_layout.tres"

var _builder: TerrainBuilder
var _control: PackedByteArray
var _color: PackedByteArray


func before_all() -> void:
	var layout := _small_layout()
	_builder = TerrainBuilder.new(layout)
	_builder.build()
	_control = _builder.make_control_image().get_data()
	_color = _builder.make_color_image().get_data()


## 256 m map: a river with a ford, a road that crosses it, a forest.
func _small_layout() -> MapLayout:
	var layout := MapLayout.new()
	layout.map_name = "test_ground"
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
	var forest := MapZone.new()
	forest.center = Vector2(-70, 70)
	forest.radius = 30.0
	layout.forests = [forest]
	layout.ground = load("res://game/data/terrain/ground_temperate.tres")
	return layout


func _tex(i: int) -> Vector3i:
	var value := _control.decode_u32(i * 4)
	return Vector3i((value >> 27) & 0x1F, (value >> 22) & 0x1F, (value >> 14) & 0xFF)


## Weight of a texture at a pixel: its blend share when it is the base or the overlay.
func _weight(i: int, texture: int) -> float:
	var t := _tex(i)
	var share := t.z / 255.0
	if t.x == texture and t.y == texture:
		return 1.0
	if t.x == texture:
		return 1.0 - share
	if t.y == texture:
		return share
	return 0.0


func _luminance(i: int) -> float:
	return (_color[i * 4] * 0.299 + _color[i * 4 + 1] * 0.587 + _color[i * 4 + 2] * 0.114) / 255.0


func test_ground_is_darker_and_wetter_near_the_water() -> bool:
	var n := _builder.n
	var damp_lum := 0.0
	var damp_rough := 0.0
	var damp_count := 0
	var dry_lum := 0.0
	var dry_rough := 0.0
	var dry_count := 0
	var damp_mud := 0.0
	for i in n * n:
		if _builder.river_field.distance[i] == INF or _builder.forest_mask(Vector2(_builder.origin.x + i % n, _builder.origin.y + i / n)) > 0.0:
			continue
		var d := _builder.river_field.distance[i]
		var above := _builder.heights[i] - _builder.layout.river.water_level
		if _builder.damp_at(i) > 0.85 and d > 10.0 and _builder.road_mask(i) < 0.01:
			damp_lum += _luminance(i)
			damp_rough += _color[i * 4 + 3] / 255.0
			damp_mud += _weight(i, TerrainBuilder.Tex.MUD)
			damp_count += 1
		elif _builder.damp_at(i) < 0.01 and above > 5.0:
			dry_lum += _luminance(i)
			dry_rough += _color[i * 4 + 3] / 255.0
			dry_count += 1
	check(damp_count > 50 and dry_count > 50, "damp and dry ground both exist (%d, %d px)" % [damp_count, dry_count])
	if damp_count == 0 or dry_count == 0:
		return true
	check(damp_lum / damp_count < dry_lum / dry_count * 0.85,
		"damp ground is darker (%.3f vs %.3f)" % [damp_lum / damp_count, dry_lum / dry_count])
	check(damp_rough / damp_count < dry_rough / dry_count - 0.1,
		"damp ground is less rough (%.2f vs %.2f)" % [damp_rough / damp_count, dry_rough / dry_count])
	check(damp_mud / damp_count > 0.2, "damp ground carries mud (%.2f of its weight)" % [damp_mud / damp_count])
	return true


func test_damp_stays_near_the_water() -> bool:
	var n := _builder.n
	var far_damp := 0
	var checked := 0
	var ground := _builder.ground
	var reach := ground.damp_reach + ground.damp_fray + _builder.layout.river.width * 0.5
	var ford: Vector2 = _builder.layout.river.fords[0].position
	for i in n * n:
		var d := _builder.river_field.distance[i]
		var p := Vector2(_builder.origin.x + i % n, _builder.origin.y + i / n)
		if d != INF and d < reach + 1.0 or p.distance_to(ford) < ground.ford_reach:
			continue
		checked += 1
		if _builder.damp_at(i) > 0.0:
			far_damp += 1
	check(checked > 10000, "pixels far from the water exist (%d)" % checked)
	check_eq(far_damp, 0, "no damp ground beyond the reach of the water and the fords")
	return true


func test_fords_are_churned_but_the_road_stays_dirt() -> bool:
	var n := _builder.n
	var ford: Vector2 = _builder.layout.river.fords[0].position
	var mud := 0.0
	var count := 0
	var bad_road := 0
	var road_count := 0
	for i in n * n:
		var p := Vector2(_builder.origin.x + i % n, _builder.origin.y + i / n)
		var inside := absf(p.x) < 100.0 and absf(p.y) < 100.0
		var river_d: float = _builder.river_field.distance[i]
		var beside_water := river_d != INF and river_d < _builder.layout.river.width * 0.5 + 8.0
		if _builder.road_mask(i) > 0.95 and inside and not beside_water:
			road_count += 1
			# Dirt, mixed with worn grass at its heart; mud never; the bed at the ford.
			var on_dirt := _weight(i, TerrainBuilder.Tex.DIRT) >= 0.45 or _weight(i, TerrainBuilder.Tex.RIVERBED) >= 0.9
			if not on_dirt or _weight(i, TerrainBuilder.Tex.MUD) > 0.1:
				bad_road += 1
		if _builder.road_mask(i) > 0.95:
			continue
		if p.distance_to(ford) < 25.0 and _builder.river_field.distance[i] > _builder.layout.river.width * 0.5 + 2.0:
			mud += _weight(i, TerrainBuilder.Tex.MUD)
			count += 1
	check(road_count > 100, "road pixels exist (%d)" % road_count)
	check_eq(bad_road, 0, "the road centre stays dirt and dry (or river bed at the ford)")
	check(count > 20 and mud / count > 0.3, "the banks of the ford are mud (%.2f of the weight over %d px)" % [mud / maxi(count, 1), count])
	return true


## Worn grass patches stay small and weak in the open ground away from the
## roads (they read as stains from a distance otherwise).
func test_worn_grass_patches_are_discreet() -> bool:
	var n := _builder.n
	var open := 0
	var strong := 0
	for i in n * n:
		var p := Vector2(_builder.origin.x + i % n, _builder.origin.y + i / n)
		if _builder.forest_mask(p) > 0.0 or _builder.road_mask(i) > 0.0 or _builder.slope_at(i) > 12.0:
			continue
		if _builder.river_field.distance[i] != INF and _builder.river_field.distance[i] < 60.0:
			continue
		var road_d := INF
		for f in _builder.road_fields:
			road_d = minf(road_d, f.distance[i])
		if road_d < 12.0:
			continue
		open += 1
		if _weight(i, TerrainBuilder.Tex.WORN_GRASS) > 0.25:
			strong += 1
	check(open > 2000, "open ground pixels (%d)" % open)
	check(float(strong) / maxf(open, 1.0) < 0.01, "less than 1 %% of the open ground is clearly worn (%d / %d)" % [strong, open])
	return true


func test_color_map_varies_at_large_scale_and_is_deterministic() -> bool:
	var n := _builder.n
	# Brightness averaged over 32 m blocks of dry open ground: the blocks differ.
	var sums: Dictionary[Vector2i, float] = {}
	var counts: Dictionary[Vector2i, int] = {}
	for i in n * n:
		if _builder.damp_at(i) > 0.0 or _builder.road_mask(i) > 0.0:
			continue
		var p := Vector2(_builder.origin.x + i % n, _builder.origin.y + i / n)
		if _builder.forest_mask(p) > 0.0:
			continue
		var key := Vector2i((i % n) / 32, (i / n) / 32)
		sums[key] = sums.get(key, 0.0) + _luminance(i)
		counts[key] = counts.get(key, 0) + 1
	var lo := 1.0
	var hi := 0.0
	for key in sums:
		if counts[key] < 600:
			continue
		var mean: float = sums[key] / counts[key]
		lo = minf(lo, mean)
		hi = maxf(hi, mean)
	check(hi - lo > 0.04, "block brightness varies over the map (%.3f .. %.3f)" % [lo, hi])
	check(hi - lo < 0.5, "the variation stays natural (%.3f .. %.3f)" % [lo, hi])
	var again := TerrainBuilder.new(_builder.layout)
	again.build()
	check_eq(hash(again.make_color_image().get_data()), hash(_color), "same layout, same colour map")
	check_eq(hash(again.make_control_image().get_data()), hash(_control), "same layout, same control map")
	return true


## The saved material of battle_01 hides the repetition: macro variation with
## tinted noises, dual scaling parameters for the high preset, height blend.
## The dry tint turned the forest floor and the mud rust-coloured: it stays off them.
func test_dry_tint_stays_off_forest_and_wet_soil() -> bool:
	var index := _builder.index_of(Vector2(-70, 70))
	var red := float(_color[index * 4])
	var blue := float(_color[index * 4 + 2])
	check(red / maxf(blue, 1.0) < 1.25, "the forest floor is not rust-coloured (r %.0f, b %.0f)" % [red, blue])
	var worst := 0.0
	for z in range(-120, 121, 8):
		for x in range(-120, 121, 8):
			var i := _builder.index_of(Vector2(x, z))
			if _builder.damp_at(i) > 0.6:
				worst = maxf(worst, float(_color[i * 4]) / maxf(float(_color[i * 4 + 2]), 1.0))
	check(worst < 1.45, "wet soil is not rust-coloured (worst r/b %.2f)" % worst)
	return true


func test_material_hides_repetition() -> bool:
	var material := ResourceLoader.load(MATERIAL, "", ResourceLoader.CACHE_MODE_IGNORE) as Terrain3DMaterial
	check(material != null, "terrain material loads")
	if material == null:
		return true
	check(material.macro_variation_enabled, "macro variation enabled")
	check(not material.dual_scaling_enabled, "dual scaling is the graphics preset's choice: off in the saved material")
	var params: Dictionary = material.get(&"_shader_parameters")
	var tint_1: Color = params.get(&"macro_variation1", Color.WHITE)
	var tint_2: Color = params.get(&"macro_variation2", Color.WHITE)
	check(tint_1.get_luminance() < 0.95 and tint_2.get_luminance() < 0.95, "the macro variation tints are not white (%s, %s)" % [tint_1, tint_2])
	check(float(params.get(&"blend_sharpness", 0.0)) >= 0.6, "height blend is sharp")
	check(float(params.get(&"dual_scale_far", 0.0)) > float(params.get(&"dual_scale_near", 1.0)), "dual scaling fades in with distance")
	var layout := load(LAYOUT) as MapLayout
	check(layout.ground != null, "the battle_01 layout has a ground style")
	return true
