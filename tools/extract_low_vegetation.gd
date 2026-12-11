extends SceneTree
## Extracts Poly Haven vegetation meshes into small Terrain3D instancer scenes.
## Stage the raw glTF folders temporarily under SOURCE_DIR, run `godot --import`,
## then execute this script. Remove SOURCE_DIR afterward; raw sources stay outside
## the repository and only the derived meshes, scenes, and used textures remain.

const SOURCE_DIR := "res://assets/models/vegetation/source"
const OUT_DIR := "res://assets/models/vegetation"
const FOLIAGE_SHADER := "res://game/world/vegetation/foliage.gdshader"

const ASSETS := {
	"fern_02": {"group": "ferns", "foliage": true, "wind": 0.045},
	"shrub_03": {"group": "shrubs", "foliage": true, "wind": 0.07},
	"dry_branches_medium_01": {"group": "branches", "foliage": false},
	"dead_quiver_branch_01": {"group": "branches", "foliage": false},
	"tree_stump_01": {"group": "stumps", "foliage": false},
}


func _initialize() -> void:
	for config: Dictionary in ASSETS.values():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR.path_join(String(config.group))))
	var failures := 0
	for asset_name: String in ASSETS:
		var source_path := SOURCE_DIR.path_join(asset_name).path_join(asset_name + ".gltf")
		var source := load(source_path) as PackedScene
		if source == null:
			push_error("Cannot load " + source_path)
			failures += 1
			continue
		var config: Dictionary = ASSETS[asset_name]
		var root := source.instantiate()
		var meshes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
		meshes.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
		for i in meshes.size():
			var instance := meshes[i] as MeshInstance3D
			var base_name := "%s_%d" % [asset_name, i]
			if not _save_variant(instance, base_name, config):
				failures += 1
		root.free()
	quit(1 if failures > 0 else 0)


func _save_variant(source: MeshInstance3D, base_name: String, config: Dictionary) -> bool:
	var source_mesh := source.mesh as ArrayMesh
	if source_mesh == null:
		push_error("Expected ArrayMesh for " + base_name)
		return false
	var mesh := source_mesh.duplicate() as ArrayMesh
	var asset_name := base_name.substr(0, base_name.rfind("_"))
	var material := _make_material(asset_name, config)
	for surface in mesh.get_surface_count():
		mesh.surface_set_material(surface, material)
	var aabb := _transformed_aabb(mesh.get_aabb(), source.transform)
	var base_offset := Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
	var root := Node3D.new()
	root.name = base_name.to_pascal_case()
	if base_name.begins_with("tree_stump_01"):
		root.set_meta("trunk_radius", maxf(aabb.size.x, aabb.size.z) * 0.24)
		root.set_meta("bole_height", aabb.size.y)
	for lod in 3:
		var lod_mesh := _lod_mesh(mesh, lod)
		var mesh_path := OUT_DIR.path_join(String(config.group)).path_join("%s_lod%d.res" % [base_name, lod])
		if ResourceSaver.save(lod_mesh, mesh_path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("Cannot save " + mesh_path)
			root.free()
			return false
		var child := MeshInstance3D.new()
		child.name = "%sLOD%d" % [base_name.to_pascal_case(), lod]
		child.mesh = ResourceLoader.load(mesh_path, "", ResourceLoader.CACHE_MODE_REPLACE)
		child.transform = source.transform
		child.position -= base_offset
		child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(child)
		child.owner = root
		var lod_triangles := 0
		for surface in lod_mesh.get_surface_count():
			lod_triangles += lod_mesh.surface_get_array_index_len(surface) / 3
		print("%s LOD%d: %d triangles" % [base_name, lod, lod_triangles])
	var scene := PackedScene.new()
	var err := scene.pack(root)
	if err == OK:
		err = ResourceSaver.save(scene, OUT_DIR.path_join(String(config.group)).path_join(base_name + ".tscn"))
	root.free()
	var tris := 0
	for surface in mesh.get_surface_count():
		tris += mesh.surface_get_array_index_len(surface) / 3
	print("%s: %d triangles, bounds %s" % [base_name, tris, aabb.size])
	return err == OK


func _make_material(asset_name: String, config: Dictionary) -> Material:
	var texture_base := "res://assets/models/vegetation/textures/" + asset_name
	if config.foliage:
		var shader_material := ShaderMaterial.new()
		shader_material.shader = load(FOLIAGE_SHADER) as Shader
		shader_material.set_shader_parameter("albedo_texture", load(texture_base + "_albedo.jpg"))
		shader_material.set_shader_parameter("alpha_cut", 0.02)
		shader_material.set_shader_parameter("wind_sway", float(config.wind))
		shader_material.set_shader_parameter("leaf_flutter", float(config.wind) * 0.3)
		return shader_material
	var material := StandardMaterial3D.new()
	material.albedo_texture = load(texture_base + "_albedo.jpg") as Texture2D
	material.normal_enabled = true
	material.normal_texture = load(texture_base + "_normal.jpg") as Texture2D
	material.roughness_texture = load(texture_base + "_orm.jpg") as Texture2D
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	material.ao_enabled = true
	material.ao_texture = load(texture_base + "_orm.jpg") as Texture2D
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.metallic_texture = load(texture_base + "_orm.jpg") as Texture2D
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	material.metallic = 1.0
	material.roughness = 1.0
	return material


func _lod_mesh(source: ArrayMesh, level: int) -> ArrayMesh:
	var result := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		if not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var ratios := [1.0, 0.48, 0.18]
			var caps := [9000, 4200, 1400]
			var target := mini(indices.size(), int(indices.size() * ratios[level]))
			if target > caps[level]:
				target = caps[level]
			if target < indices.size():
				var simplifier := SurfaceTool.new()
				simplifier.create_from(source, surface)
				var simplified := simplifier.generate_lod(1.0, maxi(3, target))
				if simplified.size() >= 3:
					arrays[Mesh.ARRAY_INDEX] = simplified
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
		result.surface_set_material(result.get_surface_count() - 1, source.surface_get_material(surface))
	return result


func _transformed_aabb(box: AABB, transform: Transform3D) -> AABB:
	var points := PackedVector3Array()
	for x in 2:
		for y in 2:
			for z in 2:
				points.append(transform * (box.position + box.size * Vector3(x, y, z)))
	var result := AABB(points[0], Vector3.ZERO)
	for point in points:
		result = result.expand(point)
	return result
