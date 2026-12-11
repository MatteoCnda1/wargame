extends SceneTree
## Builds compact, identity-transform Terrain3D vegetation scenes from CC0 glTF sources.
## Reproducible inputs: python3 -I tools/fetch_assets.py scratchpad/raw_assets,
## python3 tools/prepare_vegetation_assets.py, then run this script. Raw downloads
## stay outside version control; the committed outputs are the compact meshes,
## one material per asset, and S3TC-compressed texture resources.

const RAW_MODEL_DIR := "scratchpad/raw_assets/models"
const OUT_DIR := "res://assets/models/vegetation"
const FOLIAGE_SHADER := "res://game/world/vegetation/foliage.gdshader"
const LOD_RATIOS: Array[float] = [1.0, 0.48, 0.30]
const LOD_INDEX_CAPS: Array[int] = [9000, 4200, 2400]
var _texture_cache: Dictionary[String, Texture2D] = {}

## Model path, output group, foliage, pivot behavior, and authored correction rotation.
const ASSETS: Dictionary[String, Dictionary] = {
	"fern_02": {"file": "fern_02_1k.gltf", "group": "ferns", "foliage": true, "wind": 0.035, "flutter": 0.0, "flutter_height": 0.45, "rotation_degrees": Vector3.ZERO, "ground_pivot": true},
	"shrub_02": {"file": "shrub_02_1k.gltf", "group": "shrubs", "foliage": true, "wind": 0.055, "flutter": 0.002, "flutter_height": 0.65, "rotation_degrees": Vector3.ZERO, "ground_pivot": true},
	"dry_branches_medium_01": {"file": "dry_branches_medium_01_1k.gltf", "group": "branches", "foliage": false, "rotation_degrees": Vector3.ZERO, "ground_pivot": true},
	"dead_quiver_branch_01": {"file": "dead_quiver_branch_01_1k.gltf", "group": "branches", "foliage": false, "rotation_degrees": Vector3(90.0, 0.0, 0.0), "ground_pivot": true},
	"tree_stump_01": {"file": "tree_stump_01_1k.gltf", "group": "stumps", "foliage": false, "rotation_degrees": Vector3.ZERO, "ground_pivot": true, "trunk_radius_scale": 0.24},
}


func _initialize() -> void:
	for config: Dictionary in ASSETS.values():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR.path_join(String(config.group))))
	var failures := 0
	for asset_name: String in ASSETS:
		var config: Dictionary = ASSETS[asset_name]
		var source_path := ProjectSettings.globalize_path(RAW_MODEL_DIR.path_join(asset_name).path_join(String(config.file)))
		var gltf := GLTFDocument.new()
		var gltf_state := GLTFState.new()
		var source_error := gltf.append_from_file(source_path, gltf_state)
		var root := gltf.generate_scene(gltf_state) if source_error == OK else null
		if root == null:
			push_error("Cannot load %s (%d)" % [source_path, source_error])
			failures += 1
			continue
		var meshes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
		meshes.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
		for i in meshes.size():
			var instance := meshes[i] as MeshInstance3D
			var base_name := "%s_%d" % [asset_name, i]
			if not _save_variant(instance, base_name, asset_name, config):
				failures += 1
		root.free()
	quit(1 if failures > 0 else 0)


func _save_variant(source: MeshInstance3D, base_name: String, asset_name: String, config: Dictionary) -> bool:
	var source_mesh := source.mesh as ArrayMesh
	if source_mesh == null:
		push_error("Expected ArrayMesh for " + base_name)
		return false
	var authored_rotation := Basis.from_euler(Vector3(config.rotation_degrees) * (PI / 180.0))
	var source_transform := _root_relative_transform(source)
	var bake_transform := Transform3D(authored_rotation, Vector3.ZERO) * source_transform
	var transformed := _bake_mesh(source_mesh, bake_transform)
	var aabb := transformed.get_aabb()
	var base_offset := Vector3(aabb.get_center().x, aabb.position.y if bool(config.ground_pivot) else aabb.get_center().y, aabb.get_center().z)
	var material_path := OUT_DIR.path_join("materials").path_join(asset_name + ".tres")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(material_path.get_base_dir()))
	var material := _make_material(asset_name, config)
	if ResourceSaver.save(material, material_path) != OK:
		push_error("Cannot save " + material_path)
		return false
	for surface in transformed.get_surface_count():
		transformed.surface_set_material(surface, material)
	var root := Node3D.new()
	root.name = base_name.to_pascal_case()
	if config.has("trunk_radius_scale"):
		root.set_meta("trunk_radius", maxf(aabb.size.x, aabb.size.z) * float(config.trunk_radius_scale))
		root.set_meta("bole_height", aabb.size.y)
	for lod in 3:
		var lod_mesh := _lod_mesh(transformed, lod, base_offset)
		var mesh_path := OUT_DIR.path_join(String(config.group)).path_join("%s_lod%d.res" % [base_name, lod])
		if ResourceSaver.save(lod_mesh, mesh_path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("Cannot save " + mesh_path)
			root.free()
			return false
		var child := MeshInstance3D.new()
		child.name = "%sLOD%d" % [base_name.to_pascal_case(), lod]
		child.mesh = ResourceLoader.load(mesh_path, "", ResourceLoader.CACHE_MODE_REPLACE)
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
	var triangles := 0
	for surface in transformed.get_surface_count():
		triangles += transformed.surface_get_array_index_len(surface) / 3
	print("%s: %d triangles, bounds %s" % [base_name, triangles, aabb.size])
	return err == OK


func _bake_mesh(source: ArrayMesh, transform: Transform3D) -> ArrayMesh:
	var result := ArrayMesh.new()
	var normal_matrix := transform.basis.inverse().transposed()
	for surface in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface)
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in positions.size():
			positions[i] = transform * positions[i]
		arrays[Mesh.ARRAY_VERTEX] = positions
		if not (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).is_empty():
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in normals.size():
				normals[i] = (normal_matrix * normals[i]).normalized()
			arrays[Mesh.ARRAY_NORMAL] = normals
		if not (arrays[Mesh.ARRAY_TANGENT] as PackedFloat32Array).is_empty():
			var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
			for i in range(0, tangents.size(), 4):
				var tangent := transform.basis * Vector3(tangents[i], tangents[i + 1], tangents[i + 2])
				tangent = tangent.normalized()
				tangents[i] = tangent.x
				tangents[i + 1] = tangent.y
				tangents[i + 2] = tangent.z
			arrays[Mesh.ARRAY_TANGENT] = tangents
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
		result.surface_set_material(result.get_surface_count() - 1, source.surface_get_material(surface))
	return result


func _root_relative_transform(node: Node3D) -> Transform3D:
	var transform := node.transform
	var parent := node.get_parent()
	while parent is Node3D:
		transform = (parent as Node3D).transform * transform
		parent = parent.get_parent()
	return transform


func _make_material(asset_name: String, config: Dictionary) -> Material:
	var texture_base := "res://assets/models/vegetation/textures/" + asset_name
	if bool(config.foliage):
		var shader_material := ShaderMaterial.new()
		shader_material.shader = load(FOLIAGE_SHADER) as Shader
		shader_material.set_shader_parameter("albedo_texture", _load_source_texture(texture_base + "_albedo.jpg"))
		shader_material.set_shader_parameter("wind_sway", float(config.wind))
		shader_material.set_shader_parameter("leaf_flutter", float(config.flutter))
		shader_material.set_shader_parameter("leaf_flutter_height", float(config.flutter_height))
		return shader_material
	var material := StandardMaterial3D.new()
	material.albedo_texture = _load_source_texture(texture_base + "_albedo.jpg")
	material.normal_enabled = true
	material.normal_texture = _load_source_texture(texture_base + "_normal.jpg")
	material.roughness_texture = _load_source_texture(texture_base + "_orm.jpg")
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	material.ao_enabled = true
	material.ao_texture = _load_source_texture(texture_base + "_orm.jpg")
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.metallic_texture = _load_source_texture(texture_base + "_orm.jpg")
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	material.metallic = 1.0
	material.roughness = 1.0
	return material


func _load_source_texture(path: String) -> Texture2D:
	if _texture_cache.has(path):
		return _texture_cache[path]
	var image := Image.load_from_file(ProjectSettings.globalize_path(path))
	if image == null or image.is_empty():
		push_error("Cannot load image " + path)
		return null
	var mipmap_error := image.generate_mipmaps()
	if mipmap_error != OK:
		push_error("Cannot generate mipmaps for %s (%d)" % [path, mipmap_error])
		return null
	var compression_error := image.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_GENERIC)
	if compression_error != OK:
		push_error("Cannot compress image %s (%d)" % [path, compression_error])
		return null
	var texture := ImageTexture.create_from_image(image)
	var texture_path := path.get_base_dir().path_join(path.get_file().get_basename() + ".res")
	var save_error := ResourceSaver.save(texture, texture_path, ResourceSaver.FLAG_COMPRESS)
	if save_error != OK:
		push_error("Cannot save compressed texture %s (%d)" % [texture_path, save_error])
		return null
	texture = ResourceLoader.load(texture_path, "", ResourceLoader.CACHE_MODE_REPLACE) as Texture2D
	_texture_cache[path] = texture
	return texture


func _lod_mesh(source: ArrayMesh, level: int, base_offset: Vector3) -> ArrayMesh:
	var result := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if not indices.is_empty():
			var target := mini(indices.size(), int(float(indices.size()) * LOD_RATIOS[level]))
			target = mini(target, LOD_INDEX_CAPS[level])
			if target < indices.size():
				var simplifier := SurfaceTool.new()
				simplifier.create_from(source, surface)
				var simplified := simplifier.generate_lod(1.0, maxi(3, target))
				if simplified.size() >= 3:
					arrays[Mesh.ARRAY_INDEX] = simplified
		arrays = _compact_arrays(arrays, base_offset)
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
		result.surface_set_material(result.get_surface_count() - 1, source.surface_get_material(surface))
	return result


func _compact_arrays(arrays: Array, base_offset: Vector3) -> Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var remap: Dictionary[int, int] = {}
	var used := PackedInt32Array()
	for old_index in indices:
		if not remap.has(old_index):
			remap[old_index] = used.size()
			used.append(old_index)
	for i in indices.size():
		indices[i] = remap[indices[i]]
	arrays[Mesh.ARRAY_INDEX] = indices
	for array_index in arrays.size():
		if array_index == Mesh.ARRAY_INDEX or arrays[array_index] == null:
			continue
		if array_index == Mesh.ARRAY_TANGENT or array_index == Mesh.ARRAY_BONES or array_index == Mesh.ARRAY_WEIGHTS:
			continue
		var values: Variant = arrays[array_index]
		if values is PackedVector3Array or values is PackedVector2Array or values is PackedColorArray or values is PackedFloat32Array:
			var compacted: Variant = values.duplicate()
			compacted.resize(used.size())
			for new_index in used.size():
				compacted[new_index] = values[used[new_index]]
			if array_index == Mesh.ARRAY_VERTEX:
				for i in compacted.size():
					compacted[i] -= base_offset
			arrays[array_index] = compacted
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	if not tangents.is_empty():
		var compact_tangents := PackedFloat32Array()
		compact_tangents.resize(used.size() * 4)
		for new_index in used.size():
			for component in 4:
				compact_tangents[new_index * 4 + component] = tangents[used[new_index] * 4 + component]
		arrays[Mesh.ARRAY_TANGENT] = compact_tangents
	return arrays
