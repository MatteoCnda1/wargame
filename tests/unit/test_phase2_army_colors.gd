extends TestSuite
## Army colours on the soldier: the clothes (the shirt and the braies) and the shield face take the colour of the army (ArmyPalette),
## the skin and the face keep theirs, units of one army share their materials, and the proximity fade, the first
## person view and the animation LODs keep working on top of it.

const PALETTE_PATH := "res://game/data/visual/army_palette.tres"

var fx: Phase2Fixture
var palette: ArmyPalette
var _spot: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.grey_shield = true # these tests look at the materials of the grey shield; the modelled ones are in test_phase2b_weapons_in_hand.gd
	await fx.setup(tree)
	palette = load(PALETTE_PATH) as ArmyPalette


func after_all() -> void:
	await fx.teardown()


func _unit(army_id: int) -> Unit:
	_spot += 1
	return fx.spawn(Vector3(-1200.0 + float(_spot) * 6.0, 0.0, -900.0), 0.0, 3000 + _spot, null, army_id)


func _body(unit: Unit) -> MeshInstance3D:
	return _body_of(unit.visual as UnitVisual)


func _face(unit: Unit) -> MeshInstance3D:
	return (unit.visual as UnitVisual)._shield_node.get_node("Face") as MeshInstance3D


func _shown(mesh_instance: MeshInstance3D, surface: int) -> BaseMaterial3D:
	return mesh_instance.get_active_material(surface) as BaseMaterial3D


func _near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.004 and absf(a.g - b.g) < 0.004 and absf(a.b - b.b) < 0.004


func test_the_palette_has_five_distinct_colours_far_from_the_joints() -> bool:
	check_eq(palette.colors.size(), 5, "five armies")
	var joints := Color(0.6655, 0.3982, 0.8582)
	for i: int in palette.colors.size():
		check(palette.colors[i].a == 1.0, "colour %d is opaque" % i)
		for j: int in range(i + 1, palette.colors.size()):
			var a: Color = palette.colors[i]
			var b: Color = palette.colors[j]
			check(absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.5, "armies %d and %d are far apart" % [i, j])
		var c: Color = palette.colors[i]
		check(absf(c.r - joints.r) + absf(c.g - joints.g) + absf(c.b - joints.b) > 0.5, "army %d is not the purple of the joints" % i)
	check_eq(palette.color_for(7), palette.colors[2], "a sixth army and beyond wrap around")
	check_eq(palette.color_for(-1), palette.colors[4], "and so does a negative id")
	check_eq(ArmyPalette.new().color_for(0), ArmyPalette.new().colors[0], "the script default is the same palette")
	return true


## The linen of the soldier with the light dye of army `army_id` (`ArmyPalette.body_mix`): what the shirt shows.
func _dyed(army_id: int) -> Color:
	var linen: Color = (load("res://assets/models/characters/mpfb/cloth.tres") as BaseMaterial3D).albedo_color
	return linen.lerp(palette.color_for(army_id), palette.body_mix)


func test_the_body_and_the_shield_take_the_colour_of_the_army() -> bool:
	var blue := _unit(0)
	var red := _unit(1)
	var blue_body := _shown(_body(blue), 0)
	var red_body := _shown(_body(red), 0)
	check(_near(blue_body.albedo_color, _dyed(0)), "army 0: body in the first colour (%s)" % blue_body.albedo_color)
	check(_near(red_body.albedo_color, _dyed(1)), "army 1: body in the second colour (%s)" % red_body.albedo_color)
	check(not _near(blue_body.albedo_color, red_body.albedo_color), "two armies, two colours")
	var skin_blue := _shown(_skin_of(blue.visual as UnitVisual), 0)
	var skin_red := _shown(_skin_of(red.visual as UnitVisual), 0)
	check(_near(skin_blue.albedo_color, Color.WHITE) and _near(skin_red.albedo_color, Color.WHITE), "the skin keeps the colour of its texture in both armies")
	var face_blue := _shown(_face(blue), 0)
	var face_red := _shown(_face(red), 0)
	check(not _near(face_blue.albedo_color, face_red.albedo_color), "the shield face differs between armies")
	check(face_blue.albedo_color.b > face_blue.albedo_color.r, "a blue shield face for the blue army (%s)" % face_blue.albedo_color)
	for unit: Unit in [blue, red]:
		unit.free()
	return true


func test_units_of_one_army_share_their_materials_and_the_models_own_are_untouched() -> bool:
	var first := _unit(2)
	var second := _unit(2)
	var other := _unit(3)
	check(_shown(_body(first), 0) == _shown(_body(second), 0), "two units of one army share the body material (draw calls stay batched)")
	check(_shown(_body(first), 0) != _shown(_body(other), 0), "another army has its own")
	check(_shown(_face(first), 0) == _shown(_face(second), 0), "and the shield face")
	var own := ((first.visual as UnitVisual)._model as SoldierBody).profile.cloth_material as BaseMaterial3D
	check(_near(own.albedo_color, Color(0.82, 0.78, 0.68)), "the linen of the profile is still linen: nothing was painted on a shared resource")
	var shield_own := _face(first).mesh.surface_get_material(0) as BaseMaterial3D
	check(_near(shield_own.albedo_color, Color(0.45, 0.3, 0.16)), "and the wood of the shield scene too")
	for unit: Unit in [first, second, other]:
		unit.free()
	return true


func test_the_proximity_fade_and_the_first_person_view_keep_the_colour() -> bool:
	var unit := _unit(1)
	var visual := unit.visual as UnitVisual
	var third := _shown(_body(unit), 0)
	check(third.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER, "third person: the body fades near the camera")
	check(_near(third.albedo_color, _dyed(1)), "and is still red")
	visual.set_first_person(true)
	var first := _shown(_body(unit), 0)
	check(first.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER and _near(first.albedo_color, _dyed(1)), "first person: faded with the larger distances, still red")
	check(first != third, "(the first person fade is its own material)")
	check(_shown(_face(unit), 0).distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER, "the shield face fades too")
	visual.set_first_person(false)
	check(_shown(_body(unit), 0) == third, "back to third person: the same shared material as before")
	# What the fade is made from is the painted material, never the model's amber.
	check(ProximityFade.original_of(third).has_meta(ArmyTint.SOURCE_META), "the fade variant was made from the painted copy")
	unit.free()
	return true


func test_repainting_does_not_pile_up_and_follows_the_new_army() -> bool:
	var unit := _unit(0)
	var visual := unit.visual as UnitVisual
	var face_before := _shown(_face(unit), 0).albedo_color
	for i: int in 3:
		visual.apply_army_colors(0)
	check(_near(_shown(_face(unit), 0).albedo_color, face_before), "painting the same army again changes nothing (the 90 % mix is taken from the wood, not from the paint)")
	visual.apply_army_colors(4)
	check(_near(_shown(_body(unit), 0).albedo_color, _dyed(4)), "a new army: the new colour")
	visual.apply_army_colors(0)
	check(_near(_shown(_body(unit), 0).albedo_color, _dyed(0)), "and back")
	unit.free()
	return true


func test_animation_lods_do_not_change_the_colours() -> bool:
	var unit := _unit(3)
	var visual := unit.visual as UnitVisual
	var colour := _shown(_body(unit), 0).albedo_color
	for lod: int in [1, 2, 0]:
		visual.set_animation_lod(lod)
		fx.step([unit] as Array[Unit], 3)
		check(_near(_shown(_body(unit), 0).albedo_color, colour), "animation LOD %d: same colour" % lod)
	unit.free()
	return true


func test_a_unit_without_army_palette_keeps_the_model_colours() -> bool:
	var unit := _unit(1)
	var plain := load("res://game/units/visual/unit_visual.tscn") as PackedScene
	var bare := plain.instantiate() as UnitVisual
	bare.army_palette = null
	fx.root.add_child(bare)
	check(_near(_shown(_body_of(bare), 0).albedo_color, Color(0.82, 0.78, 0.68)), "a visual not bound to any unit stays linen")
	bare.apply_army_colors(1)
	check(_near(_shown(_body_of(bare), 0).albedo_color, Color(0.82, 0.78, 0.68)), "and with no palette stays linen")
	bare.free()
	unit.free()
	return true


func _body_of(visual: UnitVisual) -> MeshInstance3D:
	return (visual._model as SoldierBody).mesh_of("Cloth", 0)


func _skin_of(visual: UnitVisual) -> MeshInstance3D:
	return (visual._model as SoldierBody).mesh_of("Body", 0)


func test_the_greybox_unit_uses_the_same_palette() -> bool:
	# The fixture spawns mannequins: the greybox goes through the spawner.
	var unit := UnitSpawner.spawn(fx.root, Vector3(-1100.0, 0.0, -900.0), 0.0, 3101, 3, null, 0, false, null, UnitSpawner.GREYBOX_SCENE)
	check_eq((unit.visual as GreyboxVisual)._base_color, palette.color_for(3), "greybox army 3: the palette's fourth colour")
	unit.free()
	return true
