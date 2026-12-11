extends SceneTree
## Builds the low vegetation (ferns, shrubs, stumps, dead branches) from Poly Haven
## glTF sources: one scene per variant, three LODs each, one material per asset.
##
## Command order, from the project folder (raw sources stay outside Git):
##   1. python3 -I tools/fetch_assets.py scratchpad/raw_assets
##   2. python3 -I tools/prepare_vegetation_assets.py     (textures + import settings)
##   3. godot --headless --path . --import                (imports the textures)
##   4. godot --headless --path . --script res://tools/extract_low_vegetation.gd
##   5. godot --headless --path . --import                (imports the new scenes)
## Then rebuild the map with tools/build_map.gd.
##
## Terrain3D's instancer ignores the transform of the `<Name>LODn` nodes and draws
## the mesh at the instance origin. So the pivot (ground, centered) and the authored
## rotation are baked into the vertices, normals and tangents, and every node stays
## at the identity transform.
##
## Triangle budget (per variant): LOD0 3 000, LOD1 1 400, LOD2 800, except the
## shrubs (see `_declare_assets`). The simplifier (SurfaceTool.generate_lod, flagged
## deprecated in 4.7 in favor of ImporterMesh.generate_lods, whose LODs live inside
## the mesh and are no use to Terrain3D's LOD nodes) stops early on meshes made of
## separate leaves: the printed counts are what was actually reached.

const RAW_MODEL_DIR := "scratchpad/raw_assets/models"
const OUT_DIR := "res://assets/models/vegetation"
const TEXTURE_DIR := "res://assets/models/vegetation/textures"
const FOLIAGE_SHADER := "res://game/world/vegetation/foliage.gdshader"
## Index count wanted per LOD, as a share of the source, then capped.
const LOD_RATIOS: Array[float] = [1.0, 0.48, 0.30]
const LOD_INDEX_CAPS: Array[int] = [9000, 4200, 2400]


## What the tool needs to know about one source asset.
class AssetConfig:
	var file: String
	## Sub-folder of OUT_DIR.
	var group: String
	## Foliage shader (wind) when true, a plain PBR material otherwise.
	var foliage := false
	## Rotation baked into the vertices, in degrees (a source modelled upright
	## that should lie on the ground, for example).
	var rotation_degrees := Vector3.ZERO
	## Foliage only: sway in meters at `wind_reference_height`, and that height.
	var wind_sway := 0.0
	var wind_reference_height := 10.0
	## Foliage only: leaf flutter in meters, ramped up from 0 at the base to full at
	## `flutter_height`, so stems stay still.
	var leaf_flutter := 0.0
	var flutter_height := 0.0
	## Above 0, the scene carries a trunk collider: radius is this share of the
	## widest horizontal extent, height is the full height of the mesh.
	var trunk_radius_scale := 0.0
	## Index caps per LOD (3 indices per triangle), when the defaults are not right.
	var index_caps: Array[int] = LOD_INDEX_CAPS.duplicate()

	func _init(source_file: String, output_group: String) -> void:
		file = source_file
		group = output_group


var _assets: Dictionary[String, AssetConfig] = {}


func _initialize() -> void:
	_declare_assets()
	var failures := 0
	for asset_name: String in _assets:
		var config := _assets[asset_name]
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR.path_join(config.group)))
		var source_path := ProjectSettings.globalize_path(RAW_MODEL_DIR.path_join(asset_name).path_join(config.file))
		var gltf := GLTFDocument.new()
		var gltf_state := GLTFState.new()
		var source_error := gltf.append_from_file(source_path, gltf_state)
		var root := gltf.generate_scene(gltf_state) if source_error == OK else null
		if root == null:
			push_error("Cannot load %s (%d)" % [source_path, source_error])
			failures += 1
			continue
		var material := _save_material(asset_name, config)
		if material == null:
			failures += 1
			root.free()
			continue
		var meshes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
		meshes.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
		for i in meshes.size():
			if not _save_variant(meshes[i] as MeshInstance3D, "%s_%d" % [asset_name, i], config, material):
				failures += 1
		root.free()
	quit(1 if failures > 0 else 0)


func _declare_assets() -> void:
	var fern := AssetConfig.new("fern_02_1k.gltf", "ferns")
	fern.foliage = true
	fern.wind_sway = 0.03
	fern.wind_reference_height = 0.4
	_assets["fern_02"] = fern

	var shrub := AssetConfig.new("shrub_02_1k.gltf", "shrubs")
	shrub.foliage = true
	shrub.wind_sway = 0.05
	shrub.wind_reference_height = 1.0
	shrub.leaf_flutter = 0.002
	shrub.flutter_height = 0.6
	# Leaves are separate islands that the simplifier cannot merge: keep LOD0 as
	# modelled (5 to 9 k triangles). There are few shrubs, drawn up close only.
	shrub.index_caps = [30000, 9000, 4200]
	_assets["shrub_02"] = shrub

	_assets["dry_branches_medium_01"] = AssetConfig.new("dry_branches_medium_01_1k.gltf", "branches")

	# Modelled upright (439 mm tall): laid on the ground.
	var quiver_branch := AssetConfig.new("dead_quiver_branch_01_1k.gltf", "branches")
	quiver_branch.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	_assets["dead_quiver_branch_01"] = quiver_branch

	var stump := AssetConfig.new("tree_stump_01_1k.gltf", "stumps")
	stump.trunk_radius_scale = 0.24
	_assets["tree_stump_01"] = stump


func _save_variant(source: MeshInstance3D, base_name: String, config: AssetConfig, material: Material) -> bool:
	var source_mesh := source.mesh as ArrayMesh
	if source_mesh == null:
		push_error("Expected ArrayMesh for " + base_name)
		return false
	var authored_rotation := Basis.from_euler(config.rotation_degrees * (PI / 180.0))
	var bake_transform := Transform3D(authored_rotation, Vector3.ZERO) * _root_relative_transform(source)
	var baked := _bake_mesh(source_mesh, bake_transform)
	var aabb := baked.get_aabb()
	# Pivot: centered horizontally, lowest point on the ground.
	var pivot := Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z)
	var root := Node3D.new()
	root.name = base_name.to_pascal_case()
	if config.trunk_radius_scale > 0.0:
		root.set_meta("trunk_radius", maxf(aabb.size.x, aabb.size.z) * config.trunk_radius_scale)
		root.set_meta("bole_height", aabb.size.y)
	for lod in LOD_RATIOS.size():
		var lod_mesh := _lod_mesh(baked, lod, pivot, material, config.index_caps)
		var mesh_path := OUT_DIR.path_join(config.group).path_join("%s_lod%d.res" % [base_name, lod])
		if ResourceSaver.save(lod_mesh, mesh_path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("Cannot save " + mesh_path)
			root.free()
			return false
		var child := MeshInstance3D.new()
		child.name = "%sLOD%d" % [base_name.to_pascal_case(), lod]
		child.mesh = ResourceLoader.load(mesh_path, "", ResourceLoader.CACHE_MODE_REPLACE) as Mesh
		child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(child)
		child.owner = root
		print("%s LOD%d: %d triangles, %d vertices" % [base_name, lod, _triangle_count(lod_mesh), _vertex_count(lod_mesh)])
	var scene := PackedScene.new()
	var err := scene.pack(root)
	if err == OK:
		err = ResourceSaver.save(scene, OUT_DIR.path_join(config.group).path_join(base_name + ".tscn"))
	root.free()
	print("%s: source %d triangles, size %.2f x %.2f x %.2f m (w x h x d)" % [
		base_name, _triangle_count(baked), aabb.size.x, aabb.size.y, aabb.size.z])
	return err == OK


func _triangle_count(mesh: ArrayMesh) -> int:
	var total := 0
	for surface in mesh.get_surface_count():
		total += mesh.surface_get_array_index_len(surface) / 3
	return total


func _vertex_count(mesh: ArrayMesh) -> int:
	var total := 0
	for surface in mesh.get_surface_count():
		total += mesh.surface_get_array_len(surface)
	return total


## Applies `transform` to positions, normals and tangents of every surface.
func _bake_mesh(source: ArrayMesh, transform: Transform3D) -> ArrayMesh:
	var result := ArrayMesh.new()
	var normal_matrix := transform.basis.inverse().transposed()
	for surface in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface)
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in positions.size():
			positions[i] = transform * positions[i]
		arrays[Mesh.ARRAY_VERTEX] = positions
		if arrays[Mesh.ARRAY_NORMAL] != null:
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in normals.size():
				normals[i] = (normal_matrix * normals[i]).normalized()
			arrays[Mesh.ARRAY_NORMAL] = normals
		if arrays[Mesh.ARRAY_TANGENT] != null:
			var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
			for i in range(0, tangents.size(), 4):
				var tangent := (transform.basis * Vector3(tangents[i], tangents[i + 1], tangents[i + 2])).normalized()
				tangents[i] = tangent.x
				tangents[i + 1] = tangent.y
				tangents[i + 2] = tangent.z
			arrays[Mesh.ARRAY_TANGENT] = tangents
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
	return result


func _root_relative_transform(node: Node3D) -> Transform3D:
	var transform := node.transform
	var parent := node.get_parent()
	while parent is Node3D:
		transform = (parent as Node3D).transform * transform
		parent = parent.get_parent()
	return transform


## Saves the material of one asset to OUT_DIR/materials and returns it as loaded
## from disk, so that every LOD mesh refers to the file instead of embedding a copy.
func _save_material(asset_name: String, config: AssetConfig) -> Material:
	var path := OUT_DIR.path_join("materials").path_join(asset_name + ".tres")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var material := _make_material(asset_name, config)
	if material == null or ResourceSaver.save(material, path) != OK:
		push_error("Cannot save " + path)
		return null
	_drop_unset_shader_parameters(path)
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as Material


func _make_material(asset_name: String, config: AssetConfig) -> Material:
	var base := TEXTURE_DIR.path_join(asset_name)
	if config.foliage:
		var albedo := _texture(base + "_albedo.jpg")
		if albedo == null:
			return null
		var shader_material := ShaderMaterial.new()
		shader_material.shader = load(FOLIAGE_SHADER) as Shader
		shader_material.set_shader_parameter("albedo_texture", albedo)
		shader_material.set_shader_parameter("wind_sway", config.wind_sway)
		shader_material.set_shader_parameter("wind_reference_height", config.wind_reference_height)
		shader_material.set_shader_parameter("leaf_flutter", config.leaf_flutter)
		shader_material.set_shader_parameter("leaf_flutter_height", config.flutter_height)
		return shader_material
	var albedo := _texture(base + "_albedo.jpg")
	var normal := _texture(base + "_normal.jpg")
	var orm := _texture(base + "_orm.jpg")
	if albedo == null or normal == null or orm == null:
		return null
	var material := StandardMaterial3D.new()
	material.albedo_texture = albedo
	material.normal_enabled = true
	material.normal_texture = normal
	# Poly Haven packs ambient occlusion, roughness and metalness in R, G and B.
	material.ao_enabled = true
	material.ao_texture = orm
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.roughness = 1.0
	material.roughness_texture = orm
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	material.metallic = 1.0
	material.metallic_texture = orm
	material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	return material


func _texture(path: String) -> Texture2D:
	var texture := load(path) as Texture2D
	if texture == null:
		push_error("Cannot load %s: run tools/prepare_vegetation_assets.py and godot --import first" % path)
	return texture


## ResourceSaver writes `shader_parameter/x = null` for every uniform left at its
## default: drop those lines, they only add noise.
func _drop_unset_shader_parameters(path: String) -> void:
	var absolute := ProjectSettings.globalize_path(path)
	var kept := PackedStringArray()
	for line in FileAccess.get_file_as_string(absolute).split("\n"):
		if not (line.begins_with("shader_parameter/") and line.ends_with(" = null")):
			kept.append(line)
	var file := FileAccess.open(absolute, FileAccess.WRITE)
	file.store_string("\n".join(kept))
	file.close()


## One LOD of `source`: indices simplified to the LOD budget, then vertices that are
## no longer referenced removed, and the pivot subtracted.
func _lod_mesh(source: ArrayMesh, level: int, pivot: Vector3, material: Material, index_caps: Array[int]) -> ArrayMesh:
	var result := ArrayMesh.new()
	for surface in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(surface)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var target := mini(int(float(indices.size()) * LOD_RATIOS[level]), index_caps[level])
		if target < indices.size():
			var simplifier := SurfaceTool.new()
			simplifier.create_from(source, surface)
			var simplified := simplifier.generate_lod(1.0, maxi(3, target))
			if simplified.size() >= 3:
				arrays[Mesh.ARRAY_INDEX] = simplified
		_compact_arrays(arrays, pivot)
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays)
		result.surface_set_material(result.get_surface_count() - 1, material)
	return result


## Keeps only the vertices the index array uses (in first-use order), renumbers the
## indices and moves the pivot to the origin.
func _compact_arrays(arrays: Array, pivot: Vector3) -> void:
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var remap: Dictionary[int, int] = {}
	var used := PackedInt32Array()
	for i in indices.size():
		var old_index := indices[i]
		if not remap.has(old_index):
			remap[old_index] = used.size()
			used.append(old_index)
		indices[i] = remap[old_index]
	arrays[Mesh.ARRAY_INDEX] = indices
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var kept_positions := PackedVector3Array()
	for old_index in used:
		kept_positions.append(positions[old_index] - pivot)
	arrays[Mesh.ARRAY_VERTEX] = kept_positions
	if arrays[Mesh.ARRAY_NORMAL] != null:
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var kept := PackedVector3Array()
		for old_index in used:
			kept.append(normals[old_index])
		arrays[Mesh.ARRAY_NORMAL] = kept
	if arrays[Mesh.ARRAY_TANGENT] != null:
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
		var kept := PackedFloat32Array()
		for old_index in used:
			for component in 4:
				kept.append(tangents[old_index * 4 + component])
		arrays[Mesh.ARRAY_TANGENT] = kept
	if arrays[Mesh.ARRAY_TEX_UV] != null:
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var kept := PackedVector2Array()
		for old_index in used:
			kept.append(uvs[old_index])
		arrays[Mesh.ARRAY_TEX_UV] = kept
	if arrays[Mesh.ARRAY_COLOR] != null:
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var kept := PackedColorArray()
		for old_index in used:
			kept.append(colors[old_index])
		arrays[Mesh.ARRAY_COLOR] = kept
