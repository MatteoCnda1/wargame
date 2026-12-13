extends SceneTree
## Generates the procedural low plants (reeds, cattails, meadow flowers), headless.
##
## Usage: godot --headless --path . --script res://tools/build_plants.gd
##
## For each PlantStyle in game/data/vegetation/plants/ and each variant, writes
## assets/models/vegetation/plants/<style>_<n>.tscn with three meshes named
## <Style>LOD0..2 (the naming Terrain3D's instancer looks for) and the meshes
## themselves (<style>_<n>_lod<k>.res). The nodes keep the identity transform:
## the pivot (middle of the base, on the ground) is in the vertices. Then rebuild
## the map with tools/build_map.gd.

const STYLE_DIR := "res://game/data/vegetation/plants"
const OUT_DIR := "res://assets/models/vegetation/plants"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var failed := 0
	var files := Array(DirAccess.get_files_at(STYLE_DIR))
	files.sort()
	for file: String in files:
		if not file.ends_with(".tres"):
			continue
		var style := load(STYLE_DIR.path_join(file)) as PlantStyle
		if style == null:
			continue
		for variant in style.variants:
			if not _build_variant(style, variant):
				failed += 1
	quit(1 if failed > 0 else 0)


func _build_variant(style: PlantStyle, variant: int) -> bool:
	var generator := PlantGenerator.new(style, hash(style.style_name) * 31 + variant * 7919)
	generator.generate()
	var base_name := "%s_%d" % [style.style_name, variant]
	var root := Node3D.new()
	root.name = base_name.to_pascal_case()
	root.set_meta("plant_height", generator.height())
	var triangles: Array[int] = []
	for lod in style.lod_stem_share.size():
		var mesh := generator.build_mesh(lod)
		var path := OUT_DIR.path_join("%s_lod%d.res" % [base_name, lod])
		if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("cannot save " + path)
			root.free()
			return false
		var instance := MeshInstance3D.new()
		instance.name = "%sLOD%d" % [base_name.to_pascal_case(), lod]
		instance.mesh = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as Mesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(instance)
		instance.owner = root
		var count := 0
		for s in mesh.get_surface_count():
			count += mesh.surface_get_array_index_len(s) / 3 if mesh.surface_get_array_index_len(s) > 0 else mesh.surface_get_array_len(s) / 3
		triangles.append(count)
	var scene := PackedScene.new()
	scene.pack(root)
	var err := ResourceSaver.save(scene, OUT_DIR.path_join(base_name + ".tscn"))
	print("%s: height %.2f m, triangles per LOD %s" % [base_name, generator.height(), triangles])
	root.free()
	return err == OK
