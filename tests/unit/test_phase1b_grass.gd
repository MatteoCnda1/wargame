extends TestSuite
## Phase 1b, grass: the species of GPU grass (meadow, tall dry grass, fine tufts)
## and the mask that keeps grass off roads, fords and cave entrances.

const SPECIES_DIR := "res://game/data/vegetation/grass/"
const SPECIES_NAMES: Array[String] = ["meadow", "tall_dry", "fine_tufts"]
const LAYOUT := "res://maps/battle_01/battle_01_layout.tres"
## Terrain texture ids (build_map.gd TEXTURE_NAMES): grass 0, rock 1, dirt 2, mud 3,
## riverbed 4, forest floor 5, worn grass 6, scree 7, rocky grass 8, mossy rock 9.
const TEXTURE_COUNT := 10
const BARE: Array[int] = [1, 2, 4, 9]

var _builder: TerrainBuilder
var _clearing: PackedByteArray
var _layout: MapLayout


func before_all() -> void:
	_layout = MapLayout.new()
	_layout.map_name = "test_grass"
	_layout.size = 256
	_layout.region_size = 64
	_layout.border_width = 20.0
	_layout.nav_margin = 10.0
	_layout.movement = load("res://game/data/navigation/infantry_movement.tres")
	var river := MapRiver.new()
	river.points = PackedVector2Array([Vector2(-20, -128), Vector2(0, 0), Vector2(-10, 128)])
	river.valley_width = 40.0
	river.water_level = 15.0
	var ford := MapFord.new()
	ford.position = Vector2(0, 0)
	river.fords = [ford]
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
	_layout.ground = load("res://game/data/terrain/ground_temperate.tres")
	_builder = TerrainBuilder.new(_layout)
	_builder.build()
	_clearing = _builder.make_clearing_image().get_data()


func _species(species_name: String) -> GrassSpecies:
	return load(SPECIES_DIR + species_name + ".tres") as GrassSpecies


func test_species_have_two_new_kinds_besides_the_meadow() -> bool:
	for species_name in SPECIES_NAMES:
		var species := _species(species_name)
		check(species != null, "%s loads" % species_name)
		if species == null:
			continue
		check(species.process_material != null and species.blade_material != null, "%s has its materials" % species_name)
		check_eq(species.species_name, species_name, "%s carries its name" % species_name)
	var layout := load(LAYOUT) as MapLayout
	check_eq(layout.grass.size(), 3, "battle_01 draws three kinds of grass")
	check_eq(layout.grass[0].species_name, "meadow", "the meadow comes first (it keeps the node name Grass)")
	var processes := {}
	for species in layout.grass:
		processes[species.process_material] = true
	check_eq(processes.size(), 3, "each species has a placement material of its own")
	return true


func test_densities_stay_within_bounds() -> bool:
	for species_name in SPECIES_NAMES:
		var species := _species(species_name)
		check_eq(species.texture_density.size(), TEXTURE_COUNT, "%s: one density per terrain texture" % species_name)
		for id in species.texture_density.size():
			check(species.texture_density[id] >= 0.0 and species.texture_density[id] <= 1.0, "%s: density %d within 0..1" % [species_name, id])
		for id in BARE:
			check_eq(species.texture_density[id], 0.0, "%s: no grass on texture %d (rock, dirt, riverbed, mossy rock)" % [species_name, id])
		check(species.spacing_scale >= 0.5 and species.spacing_scale <= 4.0, "%s: spacing factor is sane" % species_name)
	var meadow := _species("meadow")
	check_eq(meadow.texture_density[0], 1.0, "the meadow is full on grass")
	check(meadow.texture_density[6] >= 0.7 and meadow.texture_density[6] <= 1.0, "worn grass keeps most of its blades (%.2f)" % meadow.texture_density[6])
	for species_name in ["tall_dry", "fine_tufts"]:
		var species := _species(species_name)
		check(species.patch_to > species.patch_from, "%s grows in patches" % species_name)
		# Real patches in a green meadow, not a field: the noise must be high.
		check(species.patch_from >= 0.4, "%s: patches only where the noise is high (%.2f)" % [species_name, species.patch_from])
	check(_species("tall_dry").texture_density[0] <= 0.5, "tall dry grass is thin even inside a patch")
	var dry_tint := _species("tall_dry").process_material.get_shader_parameter(&"tint") as Vector3
	check(dry_tint.x < 1.8 and dry_tint.x > dry_tint.z, "tall dry grass is straw-coloured, not saturated (%s)" % [dry_tint])
	check(_species("tall_dry").spacing_scale > 1.0, "tall dry grass is sparser than the meadow")
	return true


func test_species_differ_in_height_and_shape() -> bool:
	var meadow := _species("meadow")
	var tall := _species("tall_dry")
	var tufts := _species("fine_tufts")
	var meadow_height := (meadow.process_material.get_shader_parameter(&"max_scale") as Vector3).y
	var tall_height := (tall.process_material.get_shader_parameter(&"max_scale") as Vector3).y
	var tufts_height := (tufts.process_material.get_shader_parameter(&"max_scale") as Vector3).y
	check(tall_height > meadow_height * 2.0, "tall dry grass stands well above the meadow (%.2f vs %.2f)" % [tall_height, meadow_height])
	check(tufts_height < meadow_height * 0.6, "fine tufts are much shorter (%.2f vs %.2f)" % [tufts_height, meadow_height])
	check(tufts.blades_per_clump > meadow.blades_per_clump, "tufts have more, finer blades")
	check(tufts.blade_width < meadow.blade_width, "tuft blades are thinner")
	var tall_tint := tall.process_material.get_shader_parameter(&"tint") as Vector3
	check(tall_tint.x > tall_tint.z * 1.5, "tall dry grass is golden (red above blue)")
	return true


func test_species_applies_to_a_grass_field() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	# The Graphics autoload gives every new GrassField the preset's spacing.
	var plain := GrassField.new()
	tree.root.add_child(plain)
	var field := GrassField.new()
	field.species = _species("fine_tufts")
	tree.root.add_child(field)
	check_eq(field.blades_per_clump, field.species.blades_per_clump, "the clump shape comes from the species")
	check_eq(field.instance_spacing, plain.instance_spacing, "the field keeps the preset's spacing")
	check(absf(field.spacing() - plain.spacing() * field.species.spacing_scale) < 0.02, "spacing is the preset's times the species factor (%.3f vs %.3f)" % [field.spacing(), plain.spacing()])
	check(field.process_material == field.species.process_material, "the placement material comes from the species")
	plain.queue_free()
	field.queue_free()
	return true


func test_a_running_field_follows_a_preset_change() -> bool:
	var field := GrassField.new()
	field.species = _species("tall_dry")
	field.set_density(0.4, 3)
	check(is_equal_approx(field.instance_spacing, 0.4) and field.grid_width == 3, "a field that is not running takes the density as it is")
	check(absf(field.spacing() - 0.4 * field.species.spacing_scale) < 0.02, "the species factor applies to the new spacing (%.3f)" % field.spacing())
	field.set_density(0.3, 5)
	check(absf(field.spacing() - 0.3 * field.species.spacing_scale) < 0.02, "and again after a second change, without compounding (%.3f)" % field.spacing())
	field.free()
	return true


func test_clearing_covers_road_ford_and_cave() -> bool:
	var rect := _builder.image_rect()
	check_eq(int(rect.size.x), _builder.n, "the mask covers the whole image")
	var cleared := func(p: Vector2) -> bool:
		var i := _builder.index_of(p)
		return _clearing[i] == 255
	# Road centre line at x = 60 (it runs from (-128, 10) to (128, -5)).
	var road_y := lerpf(10.0, -5.0, (60.0 + 128.0) / 256.0)
	check(cleared.call(Vector2(60, road_y)), "the road surface is cleared")
	check(cleared.call(Vector2(-90, lerpf(10.0, -5.0, 38.0 / 256.0))), "the road is cleared along its length")
	check(cleared.call(Vector2(0, 0)), "the ford is cleared")
	check(cleared.call(Vector2(-60, -50)), "the approach to the cave is cleared")
	check(not cleared.call(Vector2(70, 80)), "the open meadow is not cleared")
	check(not cleared.call(Vector2(-100, -100)), "the far meadow is not cleared")
	var count := 0
	for b in _clearing:
		if b == 255:
			count += 1
	var share := float(count) / _clearing.size()
	check(share > 0.01 and share < 0.2, "the mask is a small part of the map (%.1f %%)" % (share * 100.0))
	return true


func test_clearing_is_deterministic_and_in_the_map() -> bool:
	var again := _builder.make_clearing_image().get_data()
	check_eq(hash(again), hash(_clearing), "same map, same mask")
	var texture := ResourceLoader.load("res://maps/battle_01/generated/grass_clearing.res") as Texture2D
	check(texture != null, "battle_01 has its clearing mask")
	if texture != null:
		check_eq(texture.get_width(), 1024 + 0, "the saved mask has the size of the map images")
	return true


func test_process_shader_reads_the_mask_and_the_wind() -> bool:
	var code := FileAccess.get_file_as_string("res://game/world/vegetation/grass/grass_process.gdshader")
	check(code.contains("clearing"), "the placement shader reads the clearing mask")
	check(code.contains("patch_from"), "the placement shader has patches")
	check(code.contains("wind_force"), "the placement shader uses the common wind")
	return true
