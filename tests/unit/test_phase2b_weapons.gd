extends TestSuite
## Phase 2b, realistic weapons modelled by script (assets/models/weapons/, tools/blender/wl_*.py): every weapon of the catalogue has
## a scene that loads, three levels of detail inside their triangle budget, a size inside the historical range, a collision shape,
## its markers, its shape keys (bow, crossbow) and, for shields and the pavise, the army colour parameter.
## The weapons are not in the game yet (step 2 replaces the greybox shapes): nothing here touches units or combat.

const CATALOG := "res://assets/models/weapons/weapons_catalog.json"
const MATERIALS := "res://assets/models/weapons/materials/"
const TEXTURES := "res://assets/textures/weapons/"
const LICENSES := "res://assets/LICENSES.md"
const SHAPE_KEYS: Dictionary = {"longbow": ["drawn_71cm"], "crossbow": ["string_spanned"]}
const ARMY_WEAPONS: Array[String] = ["shield_heater", "shield_round", "pavise"]

var _catalog: Dictionary = {}


func before_all() -> void:
	var file := FileAccess.open(CATALOG, FileAccess.READ)
	if file != null:
		_catalog = (JSON.parse_string(file.get_as_text()) as Dictionary).get("weapons", {})


func _weapon(weapon_id: String) -> WeaponModel:
	var scene := load("res://assets/models/weapons/%s/%s.tscn" % [weapon_id, weapon_id]) as PackedScene
	if scene == null:
		return null
	return scene.instantiate() as WeaponModel


func test_catalog_lists_the_v1_and_v2_weapons() -> bool:
	check_eq(_catalog.size(), 16, "16 weapons in the catalogue")
	var v1: int = 0
	var v2: int = 0
	for weapon_id: String in _catalog:
		if _catalog[weapon_id]["version"] == "V1":
			v1 += 1
		else:
			v2 += 1
	check_eq(v1, 11, "11 V1 models (sword, two shields, pavise, bow, crossbow, cranequin, two arrows, bolt, bag)")
	check_eq(v2, 5, "5 V2 models (longsword, mace, axe, spear, halberd)")
	return true


func test_every_scene_loads_with_three_levels() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		check(model != null, "%s: scene loads" % weapon_id)
		if model == null:
			continue
		check_eq(model.weapon_id, StringName(weapon_id), "%s: weapon_id" % weapon_id)
		check_eq(model.lods().size(), 3, "%s: three levels of detail" % weapon_id)
		model.free()
	return true


func test_triangles_are_inside_the_budget_and_decrease() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var budget: Array = _catalog[weapon_id]["budget"]
		var tris: Array[int] = [model.triangle_count(0), model.triangle_count(1), model.triangle_count(2)]
		check(tris[0] >= int(budget[0]) and tris[0] <= int(budget[1]), "%s: LOD0 %d triangles inside %s" % [weapon_id, tris[0], budget])
		check(tris[1] < tris[0] and tris[2] < tris[1], "%s: levels decrease %s" % [weapon_id, tris])
		model.free()
	return true


func test_sizes_are_inside_the_historical_ranges() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var size: Vector3 = model.lod_aabb(0).size
		var ranges: Dictionary = _catalog[weapon_id]["aabb"]
		for axis: String in ["x", "y", "z"]:
			var value: float = size["xyz".find(axis)]
			var limits: Array = ranges[axis]
			check(value >= float(limits[0]) and value <= float(limits[1]), "%s: size %s = %.3f inside %.2f-%.2f" % [weapon_id, axis, value, limits[0], limits[1]])
		model.free()
	return true


func test_levels_of_detail_share_the_silhouette() -> bool:
	# LOD1 and LOD2 are other meshes of the same object: their box must stay close to LOD0 (the swap must not make the weapon jump).
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var base: AABB = model.lod_aabb(0)
		for level in [1, 2]:
			var other: AABB = model.lod_aabb(level)
			var slack: float = maxf(0.02, base.size.length() * 0.06)
			check(other.position.distance_to(base.position) < slack and other.end.distance_to(base.end) < slack, "%s: LOD%d box close to LOD0" % [weapon_id, level])
		model.free()
	return true


func test_visibility_ranges_swap_the_levels() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var d: Array = _catalog[weapon_id]["lod_distances"]
		check_eq(model.lod(0).visibility_range_end, float(d[0]), "%s: LOD0 ends where LOD1 begins" % weapon_id)
		check_eq(model.lod(1).visibility_range_begin, float(d[0]), "%s: LOD1 begins" % weapon_id)
		check_eq(model.lod(1).visibility_range_end, float(d[1]), "%s: LOD1 ends" % weapon_id)
		check_eq(model.lod(2).visibility_range_begin, float(d[1]), "%s: LOD2 begins" % weapon_id)
		model.free()
	return true


func test_collision_shapes_are_convex_and_inert() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var shapes: Array[CollisionShape3D] = model.collision_shapes()
		check(shapes.size() >= 1, "%s: has a simplified collision shape" % weapon_id)
		for shape in shapes:
			var convex := shape.shape as ConvexPolygonShape3D
			check(convex != null and convex.points.size() >= 4, "%s: %s is a convex hull" % [weapon_id, shape.name])
		var body := model.get_node_or_null("Collision") as StaticBody3D
		check(body != null and body.collision_layer == 0 and body.collision_mask == 0, "%s: the collision body takes no layer and no mask" % weapon_id)
		model.free()
	return true


## The hulls follow the mesh: the box of all the hulls stays inside the box of LOD0 (grown by 3 cm: a hull may stick out a little
## where the mesh is a thin or curved part) and is not much smaller than it (a hull that lost its place, like a shield hull shifted
## behind the plate, fails one or the other).
func test_collision_hulls_follow_the_mesh() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var mesh_box: AABB = model.lod_aabb(0)
		var hull_box := AABB()
		var first: bool = true
		for shape in model.collision_shapes():
			var convex := shape.shape as ConvexPolygonShape3D
			for point in convex.points:
				var local: Vector3 = shape.transform * point
				hull_box = AABB(local, Vector3.ZERO) if first else hull_box.expand(local)
				first = false
		var grown: AABB = mesh_box.grow(0.03)
		check(grown.encloses(hull_box), "%s: the hulls stay inside the mesh box (mesh %s, hulls %s)" % [weapon_id, mesh_box, hull_box])
		for axis in 3:
			check(hull_box.size[axis] >= mesh_box.size[axis] * 0.35, "%s: the hulls cover the mesh along axis %d (%.3f of %.3f)" % [weapon_id, axis, hull_box.size[axis], mesh_box.size[axis]])
		model.free()
	return true


## Markers that legitimately lie outside the box of the rest shape: the drawn string of the bow, the spanned string of the
## crossbow (both are where the blend shape takes the string), and the belt loop of the bag, which hangs behind it.
const OUTSIDE_THE_BOX: Array[String] = ["NockingPointDrawn", "StringCentreDrawn", "BeltLoop"]
## Markers whose axes are not the model's own: {weapon: {marker: [up, forward]}} (all the others have the identity basis).
const MARKER_AXES: Dictionary = {
	"shield_heater": {"Grip": [Vector3.RIGHT, Vector3.BACK * -1.0], "ArmStrap": [Vector3.UP, Vector3.BACK * -1.0]},
	"shield_round": {"Grip": [Vector3.RIGHT, Vector3.BACK * -1.0], "ArmStrap": [Vector3.UP, Vector3.BACK * -1.0]},
	"pavise": {"Grip": [Vector3.RIGHT, Vector3.BACK * -1.0], "ArmStrap": [Vector3.UP, Vector3.BACK * -1.0]},
	"crossbow": {"Shoulder": [Vector3.UP, Vector3.BACK * -1.0]},
	"cranequin": {"Grip": [Vector3.RIGHT, Vector3.BACK]},
	"arrow_bag": {"BeltLoop": [Vector3.UP, Vector3.BACK * -1.0]},
}


func test_markers_exist_and_are_on_the_model() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var box: AABB = model.lod_aabb(0).grow(0.05)
		for marker_name: String in _catalog[weapon_id]["markers"]:
			var marker: Marker3D = model.marker(StringName(marker_name))
			check(marker != null, "%s: marker %s" % [weapon_id, marker_name])
			if marker != null and not OUTSIDE_THE_BOX.has(marker_name):
				check(box.has_point(marker.position), "%s: marker %s is on the model (%s, box %s)" % [weapon_id, marker_name, marker.position, box])
		model.free()
	return true


## The orientation of the markers is what the script declared (the exporter turns the axes of an empty, a first version of the
## script turned every marker by a quarter turn: +Y came out as +Z). The default is the identity: up +Y, forward +Z.
func test_markers_have_the_declared_orientation() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var special: Dictionary = MARKER_AXES.get(weapon_id, {})
		for marker_name: String in _catalog[weapon_id]["markers"]:
			var marker: Marker3D = model.marker(StringName(marker_name))
			if marker == null:
				continue
			var up: Vector3 = Vector3.UP
			var forward: Vector3 = Vector3.BACK
			if special.has(marker_name):
				up = (special[marker_name] as Array)[0]
				forward = (special[marker_name] as Array)[1]
			check(marker.basis.y.is_equal_approx(up), "%s: %s up is %s (got %s)" % [weapon_id, marker_name, up, marker.basis.y])
			check(marker.basis.z.is_equal_approx(forward), "%s: %s forward is %s (got %s)" % [weapon_id, marker_name, forward, marker.basis.z])
			check(absf(marker.basis.determinant() - 1.0) < 0.001, "%s: %s is a proper rotation" % [weapon_id, marker_name])
		model.free()
	return true


func test_blades_have_trace_markers_along_the_long_axis() -> bool:
	for weapon_id: String in ["arming_sword", "longsword", "mace", "spear", "halberd"]:
		var model := _weapon(weapon_id)
		if model == null:
			check(false, "%s: scene loads" % weapon_id)
			continue
		var guard: Marker3D = model.marker(&"TraceGuard")
		var tip: Marker3D = model.marker(&"TraceTip")
		check(guard != null and tip != null, "%s: TraceGuard and TraceTip" % weapon_id)
		if guard != null and tip != null:
			check(tip.position.y > guard.position.y + 0.05, "%s: the tip is beyond the guard along +Y" % weapon_id)
		model.free()
	var axe := _weapon("axe")
	check(axe != null and axe.marker(&"TraceGuard") != null and axe.marker(&"TraceTip") != null, "axe: TraceGuard and TraceTip along the edge")
	if axe != null:
		check(axe.marker(&"TraceTip").position.y > axe.marker(&"TraceGuard").position.y + 0.1, "axe: the edge line is long")
		axe.free()
	return true


func test_two_handed_weapons_have_a_second_grip() -> bool:
	for weapon_id: String in ["longsword", "spear", "halberd", "crossbow"]:
		var model := _weapon(weapon_id)
		if model == null:
			check(false, "%s: scene loads" % weapon_id)
			continue
		var grip: Marker3D = model.marker(&"Grip")
		var off: Marker3D = model.marker(&"GripOff")
		check(grip != null and off != null, "%s: Grip and GripOff" % weapon_id)
		if grip != null and off != null:
			check(grip.position.distance_to(off.position) > (0.08 if weapon_id == "longsword" else 0.15), "%s: the two hands are apart" % weapon_id)
		model.free()
	return true


func test_bow_and_crossbow_have_their_shape_keys() -> bool:
	for weapon_id: String in SHAPE_KEYS:
		var model := _weapon(weapon_id)
		if model == null:
			check(false, "%s: scene loads" % weapon_id)
			continue
		var names: PackedStringArray = model.blend_shape_names()
		for shape_name: String in SHAPE_KEYS[weapon_id]:
			check(names.has(shape_name), "%s: shape key %s" % [weapon_id, shape_name])
		# Every level of detail carries it, and set_blend moves them all.
		for node in model.lods():
			check(node.find_blend_shape_by_name(StringName(SHAPE_KEYS[weapon_id][0])) >= 0, "%s: %s has the shape key" % [weapon_id, node.name])
		model.set_blend(StringName(SHAPE_KEYS[weapon_id][0]), 1.0)
		for node in model.lods():
			check_eq(node.get_blend_shape_value(node.find_blend_shape_by_name(StringName(SHAPE_KEYS[weapon_id][0]))), 1.0, "%s: set_blend reaches %s" % [weapon_id, node.name])
		model.free()
	for weapon_id: String in _catalog:
		if SHAPE_KEYS.has(weapon_id):
			continue
		var model := _weapon(weapon_id)
		if model != null:
			check_eq(model.blend_shape_names().size(), 0, "%s: no shape key" % weapon_id)
			model.free()
	return true


## The string of the longbow when drawn is at 71 cm from the grip and the bow is bent more; the string of the crossbow
## spanned is held at the nut. Measured on the blend shape vertices, not on the markers.
func test_shape_keys_move_the_string_where_the_history_says() -> bool:
	var bow := _weapon("longbow")
	var rest: Dictionary = _vertex_extent(bow, "drawn_71cm")
	check(absf(float(rest["blend_min_z"]) - (-0.71)) < 0.025, "longbow drawn: string at 71 cm (%.3f)" % rest["blend_min_z"])
	check(float(rest["base_min_z"]) > -0.22, "longbow braced: brace height under 22 cm (%.3f)" % rest["base_min_z"])
	check(float(rest["max_move"]) > 0.4, "longbow: the string moves by more than 40 cm (%.3f)" % rest["max_move"])
	var nock: Marker3D = bow.marker(&"StringCentreDrawn")
	check(nock != null and absf(nock.position.z + 0.71) < 0.001, "longbow: StringCentreDrawn at 71 cm")
	bow.free()
	var crossbow := _weapon("crossbow")
	var cross: Dictionary = _vertex_extent(crossbow, "string_spanned")
	check(float(cross["max_move"]) > 0.12, "crossbow: the string moves by more than 12 cm (%.3f)" % cross["max_move"])
	var spanned: Marker3D = crossbow.marker(&"StringCentreSpanned")
	var relaxed: Marker3D = crossbow.marker(&"StringCentre")
	check(spanned != null and relaxed != null and relaxed.position.z - spanned.position.z > 0.10 and relaxed.position.z - spanned.position.z < 0.22, "crossbow: power stroke between 10 and 22 cm")
	crossbow.free()
	return true


## Lowest z of the rest shape, of the blend shape and the largest vertex displacement between the two (LOD0, all surfaces).
func _vertex_extent(model: WeaponModel, shape_name: String) -> Dictionary:
	var mesh := model.lod(0).mesh as ArrayMesh
	var index: int = model.lod(0).find_blend_shape_by_name(StringName(shape_name))
	var out: Dictionary = {"base_min_z": INF, "blend_min_z": INF, "max_move": 0.0}
	for surface in mesh.get_surface_count():
		var base: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		var shape: PackedVector3Array = mesh.surface_get_blend_shape_arrays(surface)[index][Mesh.ARRAY_VERTEX]
		for i in base.size():
			var target: Vector3 = shape[i] if mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED else base[i] + shape[i]
			out["base_min_z"] = minf(out["base_min_z"], base[i].z)
			out["blend_min_z"] = minf(out["blend_min_z"], target.z)
			out["max_move"] = maxf(out["max_move"], base[i].distance_to(target))
	return out


func test_shields_and_pavise_take_the_army_colour() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var expected: bool = ARMY_WEAPONS.has(weapon_id)
		check_eq(model.has_army_param(), expected, "%s: army colour parameter is %s" % [weapon_id, expected])
		if expected:
			var tree_root := Node3D.new()
			tree_root.add_child(model)
			model.set_army(Color(0.2, 0.4, 0.8), Color(1, 1, 1), 3)
			var colour: Variant = model.lod(0).get_instance_shader_parameter(&"army_color")
			check(colour is Color and (colour as Color).is_equal_approx(Color(0.2, 0.4, 0.8)), "%s: army_color is set on the instance" % weapon_id)
			check_eq(float(model.lod(1).get_instance_shader_parameter(&"blazon_cell")), 3.0, "%s: blazon_cell is set on every level" % weapon_id)
			tree_root.free()
		else:
			model.free()
	return true


func test_shields_have_a_second_uv_set_for_the_blazon() -> bool:
	for weapon_id: String in ARMY_WEAPONS:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var mesh := model.lod(0).mesh as ArrayMesh
		var has_uv2: bool = false
		for surface in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(surface)
			has_uv2 = has_uv2 or (arrays[Mesh.ARRAY_TEX_UV2] != null and (arrays[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).size() > 0)
		check(has_uv2, "%s: UV2 for the blazon" % weapon_id)
		model.free()
	return true


func test_meshes_carry_baked_wear_in_the_vertex_colour() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var mesh := model.lod(0).mesh as ArrayMesh
		var colours: int = 0
		for surface in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(surface)
			if arrays[Mesh.ARRAY_COLOR] != null:
				colours += (arrays[Mesh.ARRAY_COLOR] as PackedColorArray).size()
		check(colours > 0, "%s: baked ao / wear / dirt in COLOR" % weapon_id)
		model.free()
	return true


func test_materials_are_shared_between_weapons() -> bool:
	var steel_users: Array[String] = []
	for weapon_id: String in ["arming_sword", "longsword", "mace", "halberd"]:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		var mesh := model.lod(0).mesh
		for surface in mesh.get_surface_count():
			var material: Material = mesh.surface_get_material(surface)
			if material != null and material.resource_path == MATERIALS + "steel.tres":
				steel_users.append(weapon_id)
				break
		model.free()
	check_eq(steel_users.size(), 4, "the steel material is the same resource in four weapons")
	return true


func test_textures_are_cc0_and_recorded() -> bool:
	# Every texture of the weapons has to be traceable in the licence register (ASSET_PIPELINE 7).
	var licenses := FileAccess.get_file_as_string(LICENSES)
	check(licenses.contains("assets/textures/weapons/"), "the weapon textures have a line in assets/LICENSES.md")
	for id in ["Wood081", "Wood063", "Wood090A", "Wood049", "Wood094", "Metal054A", "Metal038", "Leather028", "Leather029", "Fabric032"]:
		check(licenses.contains(id), "ambientCG %s is in the register" % id)
	check(licenses.contains("assets/models/weapons/"), "the modelled weapons have a line in assets/LICENSES.md")
	var count: int = 0
	for file in DirAccess.get_files_at(TEXTURES):
		if file.ends_with("_albedo.jpg"):
			count += 1
			check(ResourceLoader.exists(TEXTURES + file), "%s is imported" % file)
	check(count >= 11, "eleven material textures (%d)" % count)
	return true


func test_masses_are_metadata_of_the_real_objects() -> bool:
	for weapon_id: String in _catalog:
		var model := _weapon(weapon_id)
		if model == null:
			continue
		check(model.mass_kg > 0.0 and is_equal_approx(model.mass_kg, float(_catalog[weapon_id]["mass_kg"])), "%s: mass %.3f kg" % [weapon_id, model.mass_kg])
		check(model.has_meta(&"kind") and model.has_meta(&"version") and model.has_meta(&"title"), "%s: kind, version and title metadata" % weapon_id)
		model.free()
	var sword := _weapon("arming_sword")
	check(sword.mass_kg > 0.9 and sword.mass_kg < 1.6, "arming sword weighs 0.9-1.6 kg (historical: 1.0-1.5 kg)")
	sword.free()
	var pavise := _weapon("pavise")
	check(pavise.mass_kg > 5.0 and pavise.mass_kg < 12.0, "pavise weighs 5-12 kg")
	pavise.free()
	return true
