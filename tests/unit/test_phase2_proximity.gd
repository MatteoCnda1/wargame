extends TestSuite
## The camera must never end up inside a body (docs/TECH.md §5.2): every surface of a unit dissolves
## nearer than a distance from the camera. The screen coverage itself is measured on rendered frames
## (tools/measure_cover.py); here, that the materials carry the fade with the numbers of the tuning, that
## the variants are shared, and that the first person switch changes them.

var fx: Phase2Fixture


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.grey_shield = true # these tests look at the materials of the grey shield; the modelled ones are in test_phase2b_weapons_in_hand.gd
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()


## [mode, min, max] of every surface drawn by the unit (body, sword, shield), as the renderer sees it.
func _fades(visual: UnitVisual, part: String) -> Array:
	var root: Node = visual.find_child("GeneralSkeleton", true, false)
	if part == "sword":
		root = visual.get_socket(&"weapon_r")
	elif part == "shield":
		root = visual.get_socket(&"shield_l")
	var out: Array = []
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if part == "body" and (visual.get_socket(&"weapon_r").is_ancestor_of(mesh_instance) or visual.get_socket(&"shield_l").is_ancestor_of(mesh_instance)):
			continue # the gear is on sockets under the skeleton
		for surface: int in mesh_instance.mesh.get_surface_count():
			var shader_material := mesh_instance.get_active_material(surface) as ShaderMaterial
			if shader_material != null and ProximityFade.shader_fades(shader_material):
				# A modelled weapon: the same pixel dither, by the parameters of its shader (weapon_fade.gdshaderinc).
				out.append([BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER, float(shader_material.get_shader_parameter(&"proximity_fade_min")),
						float(shader_material.get_shader_parameter(&"proximity_fade_max"))])
				continue
			var material := mesh_instance.get_active_material(surface) as StandardMaterial3D
			if material == null:
				out.append(null)
			else:
				out.append([material.distance_fade_mode, material.distance_fade_min_distance, material.distance_fade_max_distance])
	return out


func test_every_surface_of_a_unit_fades_near_the_camera() -> bool:
	var unit := fx.spawn(Vector3(-3000, 0, 0), 0.0, 1, null, 0, null, false)
	await fx.run_ticks(2)
	var visual := unit.visual as UnitVisual
	var tuning: UnitVisualTuning = visual.tuning
	check(tuning.fade_min_distance >= 0.2, "nothing is drawn nearer than 0.2 m (min %.2f)" % tuning.fade_min_distance)
	check(tuning.fade_max_distance > tuning.fade_min_distance, "the fade has a width")
	for part: String in ["body", "sword", "shield"]:
		var fades: Array = _fades(visual, part)
		check(not fades.is_empty(), "%s has surfaces" % part)
		for fade: Variant in fades:
			check(fade != null, "%s: every surface is a StandardMaterial3D or a shader that fades" % part)
			if fade != null:
				check_eq(fade[0], BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER, "%s: pixel dither" % part)
				check(absf(fade[1] - tuning.fade_min_distance) < 0.0001, "%s: min distance of the tuning" % part)
				check(absf(fade[2] - tuning.fade_max_distance) < 0.0001, "%s: max distance of the tuning" % part)
	unit.free()
	return true


func test_the_first_person_switch_changes_the_distances() -> bool:
	var unit := fx.spawn(Vector3(-3030, 0, 0), 0.0, 2, null, 0, null, false)
	await fx.run_ticks(2)
	var visual := unit.visual as UnitVisual
	var tuning: UnitVisualTuning = visual.tuning
	visual.set_first_person(true)
	for fade: Variant in _fades(visual, "body"):
		check(absf(fade[1] - tuning.own_body_fade_min_distance) < 0.0001, "own body in first person: its own min")
		check(absf(fade[2] - tuning.own_body_fade_max_distance) < 0.0001, "...and max")
	for part: String in ["sword", "shield"]:
		for fade: Variant in _fades(visual, part):
			check(absf(fade[1] - tuning.own_gear_fade_min_distance) < 0.0001, "own %s in first person: the gear's own min" % part)
	visual.set_first_person(false)
	for fade: Variant in _fades(visual, "body"):
		check(absf(fade[1] - tuning.fade_min_distance) < 0.0001, "back to the third person: the common min")
	unit.free()
	return true


func test_the_faded_materials_are_shared_and_the_source_is_untouched() -> bool:
	var a := fx.spawn(Vector3(-3060, 0, 0), 0.0, 3, null, 0, null, false)
	var b := fx.spawn(Vector3(-3090, 0, 0), 0.0, 4, null, 0, null, false) # same army: the army colour is shared too
	await fx.run_ticks(2)
	var mesh_a := ((a.visual as UnitVisual).find_child("GeneralSkeleton", true, false) as Node).find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mesh_b := ((b.visual as UnitVisual).find_child("GeneralSkeleton", true, false) as Node).find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	check(mesh_a.get_active_material(0) == mesh_b.get_active_material(0), "two units share the faded material (the draw calls stay batched)")
	var source := mesh_a.mesh.surface_get_material(0) as StandardMaterial3D
	check_eq(source.distance_fade_mode, BaseMaterial3D.DISTANCE_FADE_DISABLED, "the material of the mesh itself is not faded")
	# Switching the fade off restores the mesh's own materials.
	ProximityFade.apply(mesh_a.get_parent(), 0.0, 0.0)
	var shown := mesh_a.get_active_material(0) as BaseMaterial3D
	check_eq(shown.distance_fade_mode, BaseMaterial3D.DISTANCE_FADE_DISABLED, "a max distance of 0 switches the fade off...")
	check(ArmyTint.original_of(shown) == source, "...and what is left is the army-coloured copy of the mesh's own material (the colour stays)")
	a.free()
	b.free()
	return true


## A box with one surface of the given material, under a plain Node3D.
func _boxed(material: Material) -> Node3D:
	var root := Node3D.new()
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.material = material
	mesh_instance.mesh = box
	root.add_child(mesh_instance)
	return root


func test_every_base_material_type_fades_and_other_types_are_left_alone() -> bool:
	var orm := ORMMaterial3D.new()
	var root := _boxed(orm)
	ProximityFade.apply(root, 0.3, 0.9)
	var mesh_instance := root.get_child(0) as MeshInstance3D
	var shown := mesh_instance.get_active_material(0) as BaseMaterial3D
	check(shown is ORMMaterial3D, "an ORMMaterial3D fades and stays an ORMMaterial3D")
	check_eq(shown.distance_fade_mode, BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER, "the ORM variant dithers")
	check(is_equal_approx(shown.distance_fade_max_distance, 0.9), "the ORM variant carries the max distance")
	check_eq(orm.distance_fade_mode, BaseMaterial3D.DISTANCE_FADE_DISABLED, "the ORM source is untouched")
	root.free()
	# A shader material cannot fade: left in place, no override, no crash (one warning, see the log).
	var shader_material := ShaderMaterial.new()
	var shader_root := _boxed(shader_material)
	ProximityFade.apply(shader_root, 0.3, 0.9)
	var shader_mesh := shader_root.get_child(0) as MeshInstance3D
	check(shader_mesh.get_active_material(0) == shader_material, "a ShaderMaterial is left as it is")
	check(shader_mesh.get_surface_override_material(0) == null, "no override is made for a ShaderMaterial")
	shader_root.free()
	return true


func test_a_surface_override_is_kept_and_fades() -> bool:
	var own := StandardMaterial3D.new()
	var tint := StandardMaterial3D.new()
	tint.albedo_color = Color(0.8, 0.1, 0.1)
	var root := _boxed(own)
	var mesh_instance := root.get_child(0) as MeshInstance3D
	mesh_instance.set_surface_override_material(0, tint)
	ProximityFade.apply(root, 0.3, 0.9)
	var shown := mesh_instance.get_active_material(0) as StandardMaterial3D
	check_eq(shown.albedo_color, tint.albedo_color, "the colour of the override survives the fade")
	check_eq(shown.distance_fade_mode, BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER, "and it fades")
	# Other distances start from the override's source, never from the variant.
	ProximityFade.apply(root, 0.1, 0.5)
	shown = mesh_instance.get_active_material(0) as StandardMaterial3D
	check(is_equal_approx(shown.distance_fade_max_distance, 0.5), "calling again changes the distances")
	check(ProximityFade.original_of(shown) == tint, "the source of the variant is still the override")
	# Off: the override comes back.
	ProximityFade.apply(root, 0.0, 0.0)
	check(mesh_instance.get_active_material(0) == tint, "a max distance of 0 gives the override back")
	root.free()
	return true
