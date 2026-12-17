class_name WeaponModel
extends Node3D
## Root of a modelled weapon scene (phase 2b, assets/models/weapons/<name>/<name>.tscn, built by tools/build_weapon_scenes.gd).
##
## A weapon scene is a fixed object (no skeleton, no animation) made of:
##   LOD0, LOD1, LOD2   MeshInstance3D, the three levels of detail (visibility ranges swap them by distance);
##   Collision          a StaticBody3D with no layer and no mask, only holding the simplified convex shapes (the game
##                      takes the shapes it needs, or uses them as they are);
##   Grip, GripOff, TraceGuard, TraceTip, ...  Marker3D, direct children (same names as the greybox sword).
## Axes: the long axis (blade, shaft, bow stave) is +Y, the front (face of a shield, shooting direction) is +Z, one unit is a metre.
## The real mass is the metadata `mass_kg` (balance data, not read by the physics). The bow and the crossbow have blend
## shapes (shape keys) on every level of detail: `set_blend` moves them all.

const LOD_COUNT: int = 3
const MODEL_DIR: String = "res://assets/models/weapons/%s/%s.tscn"

static var _scenes: Dictionary = {}

## Id in weapons_catalog.json.
@export var weapon_id: StringName = &""
## Mass of the real object (kg).
@export var mass_kg: float = 0.0


## The mesh of a level of detail (0 = finest), or null.
func lod(level: int) -> MeshInstance3D:
	return get_node_or_null("LOD%d" % level) as MeshInstance3D


func lods() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for level in LOD_COUNT:
		var node := lod(level)
		if node != null:
			out.append(node)
	return out


## A named point of the model (Grip, TraceTip, ...), or null.
func marker(marker_name: StringName) -> Marker3D:
	return get_node_or_null(NodePath(marker_name)) as Marker3D


## Triangles of a level of detail.
func triangle_count(level: int) -> int:
	var node := lod(level)
	if node == null or node.mesh == null:
		return 0
	var total: int = 0
	for surface in node.mesh.get_surface_count():
		var arrays: Array = node.mesh.surface_get_arrays(surface)
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]
		total += (indices as PackedInt32Array).size() / 3 if indices != null else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total


## Box of a level of detail in the frame of the root, for the rest shape (no blend shape): measured on the vertices, because
## the mesh's own box is enlarged to hold the blend shapes (so that culling does not cut a drawn bow).
func lod_aabb(level: int) -> AABB:
	var node := lod(level)
	if node == null or node.mesh == null:
		return AABB()
	var box := AABB()
	var first: bool = true
	for surface in node.mesh.get_surface_count():
		var vertices: PackedVector3Array = node.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for point in vertices:
			if first:
				box = AABB(point, Vector3.ZERO)
				first = false
			else:
				box = box.expand(point)
	return node.transform * box


## The shapes of the Collision body.
func collision_shapes() -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	var body := get_node_or_null("Collision")
	if body != null:
		for child in body.get_children():
			if child is CollisionShape3D:
				out.append(child)
	return out


## Names of the blend shapes (shape keys) of the model.
func blend_shape_names() -> PackedStringArray:
	var names := PackedStringArray()
	var node := lod(0)
	if node != null and node.mesh != null:
		for index in node.mesh.get_blend_shape_count():
			names.append(String(node.mesh.get_blend_shape_name(index)))
	return names


## Sets a blend shape (0 = the rest shape, 1 = the key) on every level of detail.
func set_blend(shape: StringName, value: float) -> void:
	for node in lods():
		var index: int = node.find_blend_shape_by_name(shape)
		if index >= 0:
			node.set_blend_shape_value(index, value)


## Colours of an army on the painted face (shields and pavise): the field, the charge and which charge (0..7 in the
## atlas). Instance parameters of the shield_paint material: no copy of the material, shields of the same army batch.
func set_army(field: Color, charge: Color = Color(0.92, 0.9, 0.82), charge_cell: int = 0) -> void:
	for node in lods():
		node.set_instance_shader_parameter(&"army_color", field)
		node.set_instance_shader_parameter(&"blazon_color", charge)
		node.set_instance_shader_parameter(&"blazon_cell", float(charge_cell))


## True when the model has the army parameter (a shield or the pavise). Instance uniforms are not listed by
## Shader.get_shader_uniform_list (and the headless renderer has no list), so the source of the shader is read.
func has_army_param() -> bool:
	var node := lod(0)
	if node == null or node.mesh == null:
		return false
	for surface in node.mesh.get_surface_count():
		var material := node.mesh.surface_get_material(surface) as ShaderMaterial
		if material != null and material.shader != null and material.shader.code.contains("instance uniform vec4 army_color"):
			return true
	return false


## The scene of a modelled weapon (cached), or null for an unknown id.
static func scene_of(id: StringName) -> PackedScene:
	if id == &"":
		return null
	var found: Variant = _scenes.get(id)
	if found == null:
		var path := MODEL_DIR % [id, id]
		found = load(path) if ResourceLoader.exists(path) else null
		_scenes[id] = found
	return found as PackedScene


## An instance for a soldier: the model without its `Collision` body (the simulation owns the collision of a unit; a static body per
## sword and shield of 150 soldiers would be 300 bodies in the physics server for nothing).
static func instantiate_for_unit(id: StringName) -> WeaponModel:
	var scene := scene_of(id)
	if scene == null:
		return null
	var model := scene.instantiate() as WeaponModel
	var body := model.get_node_or_null("Collision")
	if body != null:
		model.remove_child(body)
		body.free()
	return model
