@tool
extends SceneTree
## Builds the Godot side of the modelled weapons (phase 2b): the shared materials and one scene per weapon.
##
## Run after the Blender export and one import (docs/ASSET_PIPELINE.md 3.7):
##   godot --headless --path . --import
##   godot --headless --path . --script res://tools/build_weapon_scenes.gd [-- name,name]
##   godot --headless --path . --import
## Reads assets/models/weapons/weapons_catalog.json (written by tools/blender/build_weapons.py) and, for each weapon, the
## imported glb: the three LOD meshes are copied to <name>_lod0..2.res (their surfaces get the shared materials by name,
## and a mesh with blend shapes gets an AABB that holds the deformed shape), the `-convcolonly` shapes become the
## Collision body, the empties become Marker3D. The root is a WeaponModel (game/weapons/weapon_model.gd).

const MODELS := "res://assets/models/weapons/"
const TEXTURES := "res://assets/textures/weapons/"
const MATERIALS := "res://assets/models/weapons/materials/"
const SURFACE_SHADER: Shader = preload("res://game/weapons/weapon_surface.gdshader")
const PAINT_SHADER: Shader = preload("res://game/weapons/shield_paint.gdshader")
const WEAPON_MODEL: GDScript = preload("res://game/weapons/weapon_model.gd")
const MARGIN_NEAR: float = 0.4
const MARGIN_FAR: float = 1.5

# Material id (the Blender slot is `wl_<id>`) -> textures and parameters of the shared material.
const WOOD_EDGE := {"edge_strength": 0.55, "edge_roughness": 0.5, "edge_metallic": 0.0, "dirt_strength": 0.65, "dirt_roughness": 0.85, "dirt_metal_loss": 0.0, "ao_strength": 0.95}
const MATERIAL_TABLE: Dictionary = {
	"yew": {"maps": "yew", "tint": Color(1.0, 0.94, 0.88), "params": {"edge_color": Color(0.84, 0.64, 0.4), "dirt_color": Color(0.11, 0.075, 0.045)}, "wood": true},
	"walnut": {"maps": "walnut", "tint": Color(1.0, 0.95, 0.9), "params": {"edge_color": Color(0.6, 0.42, 0.26), "dirt_color": Color(0.07, 0.05, 0.035)}, "wood": true},
	"ash": {"maps": "ash", "tint": Color(1.0, 0.97, 0.92), "params": {"edge_color": Color(0.9, 0.78, 0.58), "dirt_color": Color(0.2, 0.15, 0.09)}, "wood": true},
	"oak": {"maps": "oak", "tint": Color(1.0, 0.95, 0.88), "params": {"edge_color": Color(0.7, 0.55, 0.38), "dirt_color": Color(0.1, 0.075, 0.05)}, "wood": true},
	"paint_base": {"maps": "paint_base", "tint": Color(1.0, 0.96, 0.9), "params": {"edge_color": Color(0.85, 0.72, 0.52), "dirt_color": Color(0.16, 0.12, 0.08)}, "wood": true},
	"horn": {"maps": "horn", "tint": Color(1.0, 0.98, 0.9), "params": {"edge_color": Color(0.96, 0.92, 0.8), "dirt_color": Color(0.22, 0.17, 0.1), "edge_strength": 0.4, "edge_roughness": 0.3, "edge_metallic": 0.0, "dirt_strength": 0.5, "dirt_metal_loss": 0.0}, "roughness_scale": 0.5},
	"steel": {"maps": "steel", "tint": Color(1.0, 1.0, 1.0), "params": {"edge_color": Color(0.86, 0.86, 0.84), "edge_strength": 0.95, "edge_roughness": 0.2, "edge_metallic": 1.0, "dirt_color": Color(0.09, 0.075, 0.06), "dirt_strength": 0.65, "dirt_roughness": 0.65, "dirt_metal_loss": 0.45}, "roughness_scale": 0.85},
	"iron": {"maps": "iron", "tint": Color(0.82, 0.8, 0.78), "params": {"edge_color": Color(0.5, 0.5, 0.5), "edge_strength": 0.8, "edge_roughness": 0.3, "edge_metallic": 1.0, "dirt_color": Color(0.05, 0.04, 0.035), "dirt_strength": 0.7, "dirt_roughness": 0.75, "dirt_metal_loss": 0.4}, "roughness_scale": 0.9},
	"leather_dark": {"maps": "leather_dark", "tint": Color(0.72, 0.68, 0.64), "params": {"edge_color": Color(0.36, 0.25, 0.16), "edge_strength": 0.7, "edge_roughness": 0.45, "edge_metallic": 0.0, "dirt_color": Color(0.05, 0.035, 0.025), "dirt_strength": 0.7, "dirt_roughness": 0.85, "dirt_metal_loss": 0.0}},
	"leather_tan": {"maps": "leather_tan", "tint": Color(0.95, 0.9, 0.85), "params": {"edge_color": Color(0.66, 0.48, 0.32), "edge_strength": 0.7, "edge_roughness": 0.45, "edge_metallic": 0.0, "dirt_color": Color(0.1, 0.07, 0.045), "dirt_strength": 0.75, "dirt_roughness": 0.85, "dirt_metal_loss": 0.0}},
	"linen": {"maps": "linen", "tint": Color(1.0, 0.97, 0.9), "params": {"edge_color": Color(0.88, 0.82, 0.7), "edge_strength": 0.5, "edge_roughness": 0.9, "edge_metallic": 0.0, "dirt_color": Color(0.3, 0.23, 0.15), "dirt_strength": 0.9, "dirt_roughness": 0.95, "dirt_metal_loss": 0.0}},
}


func _init() -> void:
	var only: PackedStringArray = PackedStringArray()
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		only = args[0].split(",")
	DirAccess.make_dir_recursive_absolute(MATERIALS)
	_build_materials()
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MODELS + "weapons_catalog.json"))
	var failed: int = 0
	var weapons: Dictionary = catalog["weapons"]
	for weapon_id: String in weapons:
		if not only.is_empty() and not only.has(weapon_id):
			continue
		if not FileAccess.file_exists(MODELS + weapon_id + "/" + weapon_id + ".glb"):
			printerr("no glb for %s, skipped" % weapon_id)
			failed += 1
			continue
		if not _build_weapon(weapon_id, weapons[weapon_id]):
			failed += 1
	quit(1 if failed > 0 else 0)


func _texture(name: String) -> Texture2D:
	return load(TEXTURES + name) as Texture2D


func _build_materials() -> void:
	for id: String in MATERIAL_TABLE:
		var info: Dictionary = MATERIAL_TABLE[id]
		var material := ShaderMaterial.new()
		material.resource_name = id
		material.shader = SURFACE_SHADER
		var maps: String = info["maps"]
		material.set_shader_parameter(&"albedo_tex", _texture(maps + "_albedo.jpg"))
		material.set_shader_parameter(&"normal_tex", _texture(maps + "_normal.jpg"))
		material.set_shader_parameter(&"orm_tex", _texture(maps + "_orm.jpg"))
		material.set_shader_parameter(&"tint", info["tint"])
		if info.has("roughness_scale"):
			material.set_shader_parameter(&"roughness_scale", info["roughness_scale"])
		if info.get("wood", false):
			for key: String in WOOD_EDGE:
				material.set_shader_parameter(StringName(key), WOOD_EDGE[key])
		var params: Dictionary = info["params"]
		for key: String in params:
			material.set_shader_parameter(StringName(key), params[key])
		_save(material, MATERIALS + id + ".tres")
	var paint := ShaderMaterial.new()
	paint.resource_name = "shield_paint"
	paint.shader = PAINT_SHADER
	paint.set_shader_parameter(&"albedo_tex", _texture("paint_base_albedo.jpg"))
	paint.set_shader_parameter(&"normal_tex", _texture("paint_base_normal.jpg"))
	paint.set_shader_parameter(&"orm_tex", _texture("paint_base_orm.jpg"))
	paint.set_shader_parameter(&"blazon_atlas", _texture("blazon_atlas.png"))
	paint.set_shader_parameter(&"edge_color", Color(0.85, 0.72, 0.52))
	paint.set_shader_parameter(&"edge_strength", 0.9)
	paint.set_shader_parameter(&"edge_roughness", 0.6)
	paint.set_shader_parameter(&"edge_metallic", 0.0)
	paint.set_shader_parameter(&"dirt_color", Color(0.14, 0.1, 0.06))
	paint.set_shader_parameter(&"dirt_strength", 0.8)
	paint.set_shader_parameter(&"dirt_metal_loss", 0.0)
	_save(paint, MATERIALS + "shield_paint.tres")
	var feather := StandardMaterial3D.new()
	feather.resource_name = "feather"
	feather.albedo_texture = _texture("feather.png")
	feather.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	feather.alpha_scissor_threshold = 0.5
	feather.cull_mode = BaseMaterial3D.CULL_DISABLED
	feather.roughness = 0.85
	feather.vertex_color_use_as_albedo = false
	_save(feather, MATERIALS + "feather.tres")


func _save(resource: Resource, path: String) -> void:
	var error: int = ResourceSaver.save(resource, path)
	if error != OK:
		printerr("cannot save %s (%d)" % [path, error])


func _pascal(text: String) -> String:
	var out: String = ""
	for part in text.split("_"):
		out += part.capitalize()
	return out


## Copies a LOD mesh to its own resource with the shared materials, and an AABB that holds the blend shapes.
func _finish_mesh(source: ArrayMesh, path: String) -> ArrayMesh:
	var mesh: ArrayMesh = source.duplicate() as ArrayMesh
	for surface in mesh.get_surface_count():
		var current: Material = mesh.surface_get_material(surface)
		var id: String = String(current.resource_name).trim_prefix("wl_") if current != null else ""
		var shared_path: String = MATERIALS + id + ".tres"
		if ResourceLoader.exists(shared_path):
			mesh.surface_set_material(surface, load(shared_path) as Material)
		else:
			printerr("%s: no shared material for '%s'" % [path, id])
	if mesh.get_blend_shape_count() > 0:
		var box: AABB = mesh.get_aabb()
		for surface in mesh.get_surface_count():
			var base: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for shape: Array in mesh.surface_get_blend_shape_arrays(surface):
				var pts: PackedVector3Array = shape[Mesh.ARRAY_VERTEX]
				for i in pts.size():
					box = box.expand(pts[i] if mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED else base[i] + pts[i])
		mesh.custom_aabb = box.grow(0.01)
	_save(mesh, path)
	return load(path) as ArrayMesh


func _build_weapon(weapon_id: String, entry: Dictionary) -> bool:
	var imported: Node = (load(MODELS + weapon_id + "/" + weapon_id + ".glb") as PackedScene).instantiate()
	var root: Node3D = WEAPON_MODEL.new()
	root.name = _pascal(weapon_id)
	root.set("weapon_id", StringName(weapon_id))
	root.set("mass_kg", float(entry["mass_kg"]))
	root.set_meta(&"kind", entry["kind"])
	root.set_meta(&"version", entry["version"])
	root.set_meta(&"title", entry["title"])
	var distances: Array = entry["lod_distances"]
	var ok: bool = true
	for level in 3:
		var source := imported.get_node_or_null("%s_LOD%d" % [weapon_id, level]) as MeshInstance3D
		if source == null:
			printerr("%s: LOD%d missing in the glb" % [weapon_id, level])
			ok = false
			continue
		var node := MeshInstance3D.new()
		node.name = "LOD%d" % level
		node.mesh = _finish_mesh(source.mesh as ArrayMesh, "%s%s/%s_lod%d.res" % [MODELS, weapon_id, weapon_id, level])
		node.transform = source.transform
		if level == 0:
			node.visibility_range_end = distances[0]
			node.visibility_range_end_margin = MARGIN_NEAR
		elif level == 1:
			node.visibility_range_begin = distances[0]
			node.visibility_range_begin_margin = MARGIN_NEAR
			node.visibility_range_end = distances[1]
			node.visibility_range_end_margin = MARGIN_FAR
		else:
			node.visibility_range_begin = distances[1]
			node.visibility_range_begin_margin = MARGIN_FAR
		root.add_child(node)
		node.owner = root
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = 0
	body.collision_mask = 0
	root.add_child(body)
	body.owner = root
	for child in imported.get_children():
		if child is StaticBody3D:
			for shape_node in child.get_children():
				if shape_node is CollisionShape3D:
					var shape := CollisionShape3D.new()
					shape.name = child.name
					shape.shape = (shape_node as CollisionShape3D).shape.duplicate()
					shape.transform = (child as Node3D).transform
					body.add_child(shape)
					shape.owner = root
		elif child is Node3D and not (child is MeshInstance3D):
			var marker := Marker3D.new()
			marker.name = child.name
			marker.transform = (child as Node3D).transform
			root.add_child(marker)
			marker.owner = root
	var packed := PackedScene.new()
	packed.pack(root)
	var path: String = "%s%s/%s.tscn" % [MODELS, weapon_id, weapon_id]
	var error: int = ResourceSaver.save(packed, path)
	if error != OK:
		printerr("cannot save %s (%d)" % [path, error])
		ok = false
	else:
		_fix_unique_ids(path)
	print("%s: %s (%d markers, %d collision shapes)" % [weapon_id, path, root.get_children().filter(func(c: Node) -> bool: return c is Marker3D).size(), body.get_child_count()])
	imported.free()
	root.free()
	return ok


## Godot draws a new random `unique_id` for every node each time a scene is saved: the files would differ on every rebuild. They are
## replaced by a hash of the scene path and of the node's name and parent, so that the same script gives the same bytes.
func _fix_unique_ids(path: String) -> void:
	var text: String = FileAccess.get_file_as_string(path)
	var regex := RegEx.new()
	regex.compile("\\[node name=\"([^\"]+)\"[^\\]]*?(?: parent=\"([^\"]*)\")? unique_id=(\\d+)\\]")
	var out: String = ""
	var cursor: int = 0
	for found in regex.search_all(text):
		var parent: String = found.get_string(2)
		var wanted: int = ("%s|%s|%s" % [path, parent, found.get_string(1)]).hash() & 0x7fffffff
		var line: String = found.get_string()
		out += text.substr(cursor, found.get_start() - cursor) + line.replace("unique_id=" + found.get_string(3), "unique_id=%d" % wanted)
		cursor = found.get_end()
	out += text.substr(cursor)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(out)
	file.close()
