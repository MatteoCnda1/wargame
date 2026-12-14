extends TestSuite
## Phase 2b, aim-shield-fade: the shield slung on the back of the unit the camera follows becomes see-through (dithered, not
## blended) while the view aims a bow or a crossbow over the shoulder, and only then; and the shaders of the realistic weapons can do
## the same (opacity of one weapon, fade near the camera) without a material of their own per unit.
## Everything here is presentation: the last test shows the shield still stops the arrow and that the simulation never reads the fade.

const WEAPONS := "res://assets/models/weapons/%s/%s.tscn"
const SIM_FILES: Array[String] = [
	"res://game/units/unit.gd", "res://game/units/components/ranged.gd", "res://game/units/components/unit_solid.gd",
	"res://game/combat/combat_resolver.gd", "res://game/combat/hit_volumes.gd",
]
const SIM_FORBIDDEN: Array[String] = ["DitherFade", "_slung_opacity", "aimed_slung_shield_opacity", "dither_opacity"]

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = false # the mannequin: the slung shield and its materials are the real ones
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()
	ProjectileSystem.reset()


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


func _origin() -> Vector3:
	_lane += 1
	ProjectileSystem.reset()
	return Vector3(-1200.0 + 40.0 * float(_lane % 60), 0.0, 0.0) # always on the floor of the fixture


## An archer with the shield slung on his back (the bow is the active weapon), `aiming` held down by a controller that blocks.
func _archer(origin: Vector3, unit_id: int, aiming: bool, slot: int = Unit.WeaponSlot.BOW) -> Unit:
	var script := ScriptedController.new().look(0, 0.0)
	if aiming:
		script.block(0, true)
	var unit := fx.spawn(origin, 0.0, unit_id, script, 0, _tough())
	unit.equipment.slot = slot
	unit.ranged.reset()
	unit.ranged.set_nocked(true)
	unit.solid.reset()
	return unit


func _rig(unit: Unit) -> UnitCameraRig:
	var rig := UnitCameraRig.new()
	rig.target = unit
	fx.root.add_child(rig)
	return rig


## Ticks the units by hand, then gives the camera and the visuals the frame they would have had (`delta` of a 60 Hz frame).
func _run(units: Array[Unit], rig: UnitCameraRig, count: int) -> void:
	for i: int in count:
		fx.step(units, 1)
		rig._process(1.0 / 60.0)
		for unit: Unit in units:
			(unit.visual as UnitVisual)._process(1.0 / 60.0)


func _shield_node(unit: Unit) -> Node3D:
	return (unit.visual as UnitVisual).get("_shield_node") as Node3D


## The material drawn on every surface of the shield, as the renderer sees it.
func _shield_materials(unit: Unit) -> Array[Material]:
	var out: Array[Material] = []
	for node: Node in _shield_node(unit).find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		for surface: int in mesh_instance.mesh.get_surface_count():
			out.append(mesh_instance.get_active_material(surface))
	return out


## The opacity every surface of the shield is drawn with (1 when it is not dithered), or -1 when the surfaces disagree.
func _shield_opacity(unit: Unit) -> float:
	var opacity: float = -1.0
	for material: Material in _shield_materials(unit):
		var base := material as BaseMaterial3D
		var shown: float = 1.0
		if base.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
			shown = base.albedo_color.a / (ProximityFade.original_of(base) as BaseMaterial3D).albedo_color.a
		if opacity >= 0.0 and not is_equal_approx(opacity, shown):
			return -1.0
		opacity = shown
	return opacity


func _all_hashed(unit: Unit) -> bool:
	for material: Material in _shield_materials(unit):
		if (material as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
			return false
	return true


func _none_hashed(unit: Unit) -> bool:
	for material: Material in _shield_materials(unit):
		if (material as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return false
	return true


func _free(nodes: Array) -> void:
	for node: Variant in nodes:
		if is_instance_valid(node):
			(node as Node).free()
	ProjectileSystem.reset()


# --- The shield of the unit the camera follows -------------------------------------------------------------------

func test_the_slung_shield_takes_the_tuned_opacity_when_the_view_aims_and_gets_it_back_when_it_stops() -> bool:
	var archer := _archer(_origin(), 1, false)
	var rig := _rig(archer)
	var units: Array[Unit] = [archer]
	var tuning: UnitVisualTuning = (archer.visual as UnitVisual).tuning
	check(tuning.aimed_slung_shield_opacity > 0.0 and tuning.aimed_slung_shield_opacity < 1.0, "the opacity of the aim is tuned in the .tres (%.2f)" % tuning.aimed_slung_shield_opacity)
	_run(units, rig, 10)
	check((archer.visual as UnitVisual).get("_shield_slung") as bool, "the bow is in the hands: the shield is slung on the back")
	check_eq(_shield_opacity(archer), 1.0, "before the aim the slung shield is opaque")
	check(_none_hashed(archer), "...with the ordinary materials")
	# Aim: the opacity goes down in steps, over the tuned time, to the tuned value.
	archer.ranged.is_aiming = true
	var seen: Array[float] = []
	for i: int in 60:
		_run_aiming(units, rig, 1, true)
		seen.append(_shield_opacity(archer))
	check(is_equal_approx(seen[-1], tuning.aimed_slung_shield_opacity), "while aiming the shield has the tuned opacity (%.3f)" % seen[-1])
	check(_all_hashed(archer), "...by hashed alpha on every surface (dithered, not blended)")
	var in_between: int = seen.filter(func(value: float) -> bool: return value > tuning.aimed_slung_shield_opacity + 0.01 and value < 0.99).size()
	check(in_between >= 3, "the transition has steps between opaque and see-through (%d)" % in_between)
	check(in_between <= int(tuning.slung_shield_fade_seconds * 60.0) + 2, "and it is short: no more than the tuned %.2f s (%d frames)" % [tuning.slung_shield_fade_seconds, in_between])
	for i: int in range(1, seen.size()):
		check(seen[i] <= seen[i - 1] + 0.0001, "the opacity only goes down on the way in (frame %d)" % i)
	# Stop aiming: back to opaque, and the ordinary materials are back.
	_run_aiming(units, rig, 60, false)
	check_eq(_shield_opacity(archer), 1.0, "when the aim stops the shield is opaque again")
	check(_none_hashed(archer), "...with the shared materials back")
	_free([rig, archer])
	return true


## Like `_run`, with the aim held or let go (the controller of the unit is scripted: the flag is set after each tick).
func _run_aiming(units: Array[Unit], rig: UnitCameraRig, count: int, aiming: bool) -> void:
	for i: int in count:
		fx.step(units, 1)
		for unit: Unit in units:
			unit.ranged.is_aiming = aiming
		rig._process(1.0 / 60.0)
		for unit: Unit in units:
			(unit.visual as UnitVisual)._process(1.0 / 60.0)


func test_another_unit_that_aims_is_not_touched() -> bool:
	var origin := _origin()
	var mine := _archer(origin, 11, false)
	var other := _archer(origin + Vector3(6.0, 0.0, 0.0), 12, false)
	var rig := _rig(mine)
	var units: Array[Unit] = [mine, other]
	_run(units, rig, 5)
	var before := _shield_materials(other)
	# Both aim, the camera follows only the first.
	_run_aiming(units, rig, 40, true)
	check(_all_hashed(mine), "the unit the camera follows has its shield see-through")
	check_eq(_shield_opacity(other), 1.0, "another unit that aims keeps an opaque shield")
	check(_none_hashed(other), "...with its ordinary materials")
	var after := _shield_materials(other)
	for i: int in before.size():
		check(before[i] == after[i], "the shield of the other unit keeps the very same material on surface %d" % i)
	_free([rig, mine, other])
	return true


func test_the_shield_on_the_arm_and_the_first_person_view_do_not_change() -> bool:
	var origin := _origin()
	# The sword in the hands: the shield is on the forearm, nothing to do even if the view says it aims.
	var swordsman := _archer(origin, 21, false, Unit.WeaponSlot.SWORD)
	var rig := _rig(swordsman)
	var units: Array[Unit] = [swordsman]
	_run(units, rig, 5)
	(swordsman.visual as UnitVisual).set_aim_view(true)
	_run(units, rig, 30)
	check(not ((swordsman.visual as UnitVisual).get("_shield_slung") as bool), "the shield is on the arm")
	check_eq(_shield_opacity(swordsman), 1.0, "the shield on the forearm stays opaque while the view aims")
	(swordsman.visual as UnitVisual).set_aim_view(false)
	_free([rig, swordsman])
	# First person with a bow: the view does not tell the visual that it aims over the shoulder.
	var archer := _archer(_origin(), 22, true)
	var rig_fp := _rig(archer)
	rig_fp.set_mode(UnitCameraRig.Mode.FIRST_PERSON)
	units = [archer]
	_run_aiming(units, rig_fp, 40, true)
	check_eq(_shield_opacity(archer), 1.0, "in first person the slung shield is not touched")
	# Back to the third person: it goes see-through, and leaving for first person brings it back.
	rig_fp.set_mode(UnitCameraRig.Mode.THIRD_PERSON)
	_run_aiming(units, rig_fp, 40, true)
	check(_shield_opacity(archer) < 1.0, "third person: see-through")
	rig_fp.set_mode(UnitCameraRig.Mode.FIRST_PERSON)
	_run_aiming(units, rig_fp, 40, true)
	check_eq(_shield_opacity(archer), 1.0, "and first person again: opaque")
	_free([rig_fp, archer])
	return true


func test_the_camera_leaving_a_unit_gives_its_shield_back() -> bool:
	var origin := _origin()
	var first := _archer(origin, 31, false)
	var second := _archer(origin + Vector3(6.0, 0.0, 0.0), 32, false)
	var rig := _rig(first)
	var units: Array[Unit] = [first, second]
	_run_aiming(units, rig, 40, true)
	check(_shield_opacity(first) < 1.0, "the followed unit is see-through")
	rig.set_target(second)
	_run_aiming(units, rig, 40, true)
	check_eq(_shield_opacity(first), 1.0, "the unit the camera left has its shield back, even if it still aims")
	check(_shield_opacity(second) < 1.0, "and the new one is see-through")
	_free([rig, first, second])
	return true


func test_a_shield_that_goes_back_to_the_arm_while_the_view_aims_is_opaque() -> bool:
	var archer := _archer(_origin(), 41, true)
	var rig := _rig(archer)
	var units: Array[Unit] = [archer]
	_run_aiming(units, rig, 40, true)
	check(_shield_opacity(archer) < 1.0, "see-through while aiming")
	# The shield goes to the arm (what the ranged view does when the sword is taken back) and has to be opaque, whatever the
	# camera says. Called by hand: swapping the weapon of an archer that is still posing hits a separate, older error of RangedView.
	(archer.visual as UnitVisual).set_melee_gear_visible(true)
	_run_aiming(units, rig, 40, true)
	check(not ((archer.visual as UnitVisual).get("_shield_slung") as bool), "the shield is on the arm")
	check_eq(_shield_opacity(archer), 1.0, "it is opaque on the arm")
	_free([rig, archer])
	return true


# --- Materials ---------------------------------------------------------------------------------------------------

func test_the_materials_of_the_other_units_stay_shared_and_the_sources_untouched() -> bool:
	var origin := _origin()
	var mine := _archer(origin, 51, false)
	var other_a := _archer(origin + Vector3(6.0, 0.0, 0.0), 52, false)
	var other_b := _archer(origin + Vector3(12.0, 0.0, 0.0), 53, false) # the same army: the same tinted materials
	var rig := _rig(mine)
	var units: Array[Unit] = [mine, other_a, other_b]
	_run(units, rig, 5)
	var shared := _shield_materials(other_a)
	var own_before := _shield_materials(mine)
	check(shared == _shield_materials(other_b), "two units of the same army share every material of the shield")
	_run_aiming(units, rig, 40, true)
	check(_shield_materials(other_a) == shared and _shield_materials(other_b) == shared, "...and still do while the player aims")
	var mine_now := _shield_materials(mine)
	for i: int in mine_now.size():
		check(mine_now[i] != own_before[i], "the player's surface %d has a copy of its own while aiming" % i)
		check(DitherFade.under(mine_now[i]) == own_before[i], "...made from the shared material (surface %d)" % i)
		check_eq((own_before[i] as BaseMaterial3D).transparency, BaseMaterial3D.TRANSPARENCY_DISABLED, "and the shared material itself was not touched (surface %d)" % i)
	# One copy per source for the player: a second aim finds the same copies again, nothing piles up.
	var copies: Array[Material] = mine_now.duplicate()
	_run_aiming(units, rig, 40, false)
	_run_aiming(units, rig, 40, true)
	check(_shield_materials(mine) == copies, "a second aim reuses the copies of the first")
	_run_aiming(units, rig, 40, false)
	check(_shield_materials(mine) == own_before, "when it stops the shared materials are back, the very same ones")
	_free([rig, mine, other_a, other_b])
	return true


func test_the_see_through_shield_keeps_its_fade_near_the_camera() -> bool:
	var archer := _archer(_origin(), 61, true)
	var rig := _rig(archer)
	var units: Array[Unit] = [archer]
	_run_aiming(units, rig, 40, true)
	var visual := archer.visual as UnitVisual
	var tuning: UnitVisualTuning = visual.tuning
	for material: Material in _shield_materials(archer):
		var base := material as BaseMaterial3D
		check_eq(base.distance_fade_mode, BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER, "the copy still fades near the camera")
		check(is_equal_approx(base.distance_fade_max_distance, tuning.fade_max_distance), "...with the distances of the tuning")
	# Whatever re-applies the proximity fade (a camera switch) must not take the opacity away.
	visual.set_first_person(true)
	visual.set_first_person(false)
	check(is_equal_approx(_shield_opacity(archer), tuning.aimed_slung_shield_opacity), "a camera switch during the aim keeps the opacity")
	check(_all_hashed(archer), "...as hashed alpha")
	_free([rig, archer])
	return true


# --- The shield still does its job -------------------------------------------------------------------------------

func test_the_see_through_shield_on_the_back_still_stops_an_arrow() -> bool:
	var origin := _origin()
	var shooter := fx.spawn(origin, 0.0, 71, ScriptedController.new().look(0, 0.0, -0.07).attack(2, 112), 1, _tough())
	shooter.equipment.slot = Unit.WeaponSlot.BOW
	shooter.ranged.reset()
	shooter.ranged.set_nocked(true)
	# The player faces away from the shooter, bow in hands, aiming: the shield on his back is see-through.
	var bearer := _archer(origin + Vector3(0.0, 0.0, -14.0), 72, true)
	var rig := _rig(bearer)
	var units: Array[Unit] = [shooter, bearer]
	var blocked: Array[int] = [0]
	var wounded: Array[int] = [0]
	var opacity_at_impact: Array[float] = [-2.0]
	bearer.blocked.connect(func(_info: HitInfo) -> void:
		blocked[0] += 1
		opacity_at_impact[0] = _shield_opacity(bearer))
	bearer.hit_received.connect(func(info: HitInfo) -> void: wounded[0] += 0 if info.blocked else 1)
	check(bearer.solid.has_shield and bearer.solid.slung, "the shield is slung")
	for i: int in 250:
		fx.step(units, 1)
		rig._process(1.0 / 60.0)
		(bearer.visual as UnitVisual)._process(1.0 / 60.0)
	check_eq(blocked[0], 1, "the arrow struck the shield on the back")
	check_eq(wounded[0], 0, "and wounded nobody")
	check(bearer.ranged.is_aiming, "the player was aiming at that moment")
	check(is_equal_approx(opacity_at_impact[0], (bearer.visual as UnitVisual).tuning.aimed_slung_shield_opacity), "while the shield was see-through (%.3f)" % opacity_at_impact[0])
	_free([rig, shooter, bearer])
	return true


func test_the_simulation_never_reads_the_fade() -> bool:
	for path: String in SIM_FILES:
		var text: String = FileAccess.get_file_as_string(path)
		check(not text.is_empty(), "%s can be read" % path.get_file())
		for word: String in SIM_FORBIDDEN:
			check(not text.contains(word), "%s never mentions %s" % [path.get_file(), word])
	return true


# --- The realistic weapons ---------------------------------------------------------------------------------------

func _weapon(weapon_id: String) -> WeaponModel:
	var scene := load(WEAPONS % [weapon_id, weapon_id]) as PackedScene
	return scene.instantiate() as WeaponModel


## Every ShaderMaterial shown by a level of detail of a model.
func _shader_materials(model: WeaponModel) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	for node: MeshInstance3D in model.lods():
		for surface: int in node.mesh.get_surface_count():
			var shader_material := node.get_active_material(surface) as ShaderMaterial
			if shader_material != null:
				out.append(shader_material)
	return out


func test_the_shaders_of_the_realistic_weapons_have_the_opacity_and_the_proximity_fade() -> bool:
	for shader_path: String in ["res://game/weapons/weapon_surface.gdshader", "res://game/weapons/shield_paint.gdshader"]:
		var code: String = FileAccess.get_file_as_string(shader_path)
		# One instance parameter shared by the surfaces of a mesh needs the same rank in every shader: the include comes first.
		check(code.find("#include \"weapon_fade.gdshaderinc\"") >= 0 and (code.find("\ninstance uniform") < 0 or code.find("#include \"weapon_fade.gdshaderinc\"") < code.find("\ninstance uniform")), "%s: dither_opacity is its first instance uniform" % shader_path.get_file())
		check(code.contains("weapon_fade.gdshaderinc"), "%s includes the fade" % shader_path.get_file())
		check(code.contains("ALPHA = fade_alpha("), "%s writes the faded alpha" % shader_path.get_file())
		check(code.contains("ALPHA_HASH_SCALE"), "%s dithers it (hashed alpha: opaque pass, no sorting)" % shader_path.get_file())
	var include: String = FileAccess.get_file_as_string("res://game/weapons/weapon_fade.gdshaderinc")
	check(include.contains("instance uniform float dither_opacity"), "the opacity of one weapon is an instance uniform (the material stays shared)")
	check(include.contains("uniform float proximity_fade_min") and include.contains("uniform float proximity_fade_max"), "the distances of the fade are uniforms")
	for weapon_id: String in ["shield_round", "shield_heater", "pavise", "arming_sword", "longbow", "crossbow", "halberd"]:
		var model := _weapon(weapon_id)
		var materials := _shader_materials(model)
		check(not materials.is_empty(), "%s has shader materials" % weapon_id)
		for material: ShaderMaterial in materials:
			check(ProximityFade.shader_fades(material), "%s: %s can fade" % [weapon_id, material.resource_name])
		model.free()
	return true


func test_a_realistic_shield_takes_the_dithered_opacity_on_every_level_and_keeps_its_shared_materials() -> bool:
	for weapon_id: String in ["shield_round", "shield_heater"]:
		var model := _weapon(weapon_id)
		var root := Node3D.new()
		root.add_child(model)
		var before := _shader_materials(model)
		DitherFade.apply(model, 0.35, {})
		for level: MeshInstance3D in model.lods():
			check_eq(float(level.get_instance_shader_parameter(&"dither_opacity")), 0.35, "%s %s: opacity 0.35 on the instance" % [weapon_id, level.name])
		var after := _shader_materials(model)
		check(before == after, "%s: the materials are the shared ones, no copy" % weapon_id)
		DitherFade.apply(model, 1.0, {})
		for level: MeshInstance3D in model.lods():
			var value: Variant = level.get_instance_shader_parameter(&"dither_opacity")
			check(value == null or is_equal_approx(float(value), 1.0), "%s %s: opaque again" % [weapon_id, level.name])
		root.free()
	# Two shields: the opacity of one is not the opacity of the other (instance uniform).
	var a := _weapon("shield_round")
	var b := _weapon("shield_round")
	var holder := Node3D.new()
	holder.add_child(a)
	holder.add_child(b)
	DitherFade.apply(a, 0.4, {})
	check_eq(float(a.lod(0).get_instance_shader_parameter(&"dither_opacity")), 0.4, "shield A is see-through")
	var other: Variant = b.lod(0).get_instance_shader_parameter(&"dither_opacity")
	check(other == null or is_equal_approx(float(other), 1.0), "shield B is not")
	check(_shader_materials(a) == _shader_materials(b), "and they share their materials")
	holder.free()
	return true


func test_the_proximity_fade_sets_the_uniforms_of_a_realistic_weapon_and_shares_the_variant() -> bool:
	var a := _weapon("shield_round")
	var b := _weapon("shield_round")
	var holder := Node3D.new()
	holder.add_child(a)
	holder.add_child(b)
	var sources := _shader_materials(a)
	ProximityFade.apply(a, 0.25, 0.6)
	ProximityFade.apply(b, 0.25, 0.6)
	var faded := _shader_materials(a)
	check_eq(faded.size(), sources.size(), "every surface is still a ShaderMaterial")
	for i: int in faded.size():
		check(faded[i] != sources[i], "surface %d: a faded variant of its own" % i)
		check(ProximityFade.original_of(faded[i]) == sources[i], "...made from the shared source (surface %d)" % i)
		check_eq(float(faded[i].get_shader_parameter(&"proximity_fade_min")), 0.25, "min distance on surface %d" % i)
		check_eq(float(faded[i].get_shader_parameter(&"proximity_fade_max")), 0.6, "max distance on surface %d" % i)
		check(sources[i].get_shader_parameter(&"proximity_fade_max") == null, "the source material is untouched (surface %d)" % i)
	check(faded == _shader_materials(b), "two shields share the variants (the draw calls stay batched)")
	# Other distances start from the source again; 0 puts the source back.
	ProximityFade.apply(a, 0.12, 0.25)
	check_eq(float(_shader_materials(a)[0].get_shader_parameter(&"proximity_fade_max")), 0.25, "other distances: a variant of the same source")
	check(ProximityFade.original_of(_shader_materials(a)[0]) == sources[0], "...made from the source, not from the variant")
	ProximityFade.apply(a, 0.0, 0.0)
	check(_shader_materials(a) == sources, "a max distance of 0 gives the sources back")
	holder.free()
	return true


func test_both_fades_stack_on_a_realistic_weapon() -> bool:
	var model := _weapon("shield_heater")
	var root := Node3D.new()
	root.add_child(model)
	ProximityFade.apply(model, 0.25, 0.6)
	var faded := _shader_materials(model)
	DitherFade.apply(model, 0.35, {})
	check(_shader_materials(model) == faded, "the opacity is an instance uniform: the faded materials stay")
	check_eq(float(model.lod(0).get_instance_shader_parameter(&"dither_opacity")), 0.35, "and the opacity is on the instance")
	root.free()
	return true


func test_a_material_with_an_alpha_of_its_own_or_a_foreign_shader_is_left_alone() -> bool:
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(1.0, 1.0, 1.0, 0.5)
	var foreign := ShaderMaterial.new()
	foreign.shader = Shader.new()
	foreign.shader.code = "shader_type spatial;\nvoid fragment() { ALBEDO = vec3(1.0); }\n"
	for material: Material in [glass, foreign]:
		var root := Node3D.new()
		var mesh_instance := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.material = material
		mesh_instance.mesh = box
		root.add_child(mesh_instance)
		var variants: Dictionary = {}
		DitherFade.apply(root, 0.3, variants)
		check(mesh_instance.get_active_material(0) == material, "%s: the material is left as it is" % material.get_class())
		check(mesh_instance.get_surface_override_material(0) == null, "%s: no override" % material.get_class())
		check(variants.is_empty(), "%s: no copy made" % material.get_class())
		check(mesh_instance.get_instance_shader_parameter(&"dither_opacity") == null, "%s: no instance parameter set" % material.get_class())
		root.free()
	check_eq(glass.albedo_color.a, 0.5, "the alpha of the glass is untouched")
	return true
