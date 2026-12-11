extends SceneTree
## Generates the procedural tree variants, headless.
##
## Usage: godot --headless --path . --script res://tools/build_vegetation.gd
##
## For each species in game/data/vegetation/ and each variant seed, writes
## assets/models/vegetation/trees/<species>_<n>.tscn with three meshes named
## <Species>LOD0..2 (the naming Terrain3D's instancer looks for). The root keeps
## the tree height, trunk radius and bole height as metadata for collision shapes.

const SPECIES_DIR := "res://game/data/vegetation"
const OUT_DIR := "res://assets/models/vegetation/trees"
const VARIANTS := 4


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var failed := 0
	for file in DirAccess.get_files_at(SPECIES_DIR):
		if not file.ends_with(".tres"):
			continue
		var species := load(SPECIES_DIR.path_join(file)) as TreeSpecies
		if species == null:
			continue
		for v in VARIANTS:
			if not _build_variant(species, v):
				failed += 1
	quit(1 if failed > 0 else 0)


func _build_variant(species: TreeSpecies, variant: int) -> bool:
	var gen := TreeGenerator.new(species, hash(species.species_name) + variant * 7919)
	gen.generate()
	var base_name := "%s_%d" % [species.species_name, variant]
	var root := Node3D.new()
	root.name = base_name.to_pascal_case()
	root.set_meta("tree_height", gen.height)
	root.set_meta("trunk_radius", gen.trunk_radius_at_base())
	root.set_meta("bole_height", gen.bole_height())
	var tris: Array[int] = []
	for lod in TreeGenerator.LODS.size():
		var mesh := gen.build_mesh(lod)
		var path := OUT_DIR.path_join("%s_lod%d.res" % [base_name, lod])
		if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("cannot save " + path)
			return false
		var instance := MeshInstance3D.new()
		instance.name = "%sLOD%d" % [species.species_name.to_pascal_case(), lod]
		instance.mesh = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
		root.add_child(instance)
		instance.owner = root
		var count := 0
		for s in mesh.get_surface_count():
			count += mesh.surface_get_array_index_len(s) / 3
		tris.append(count)
	var scene := PackedScene.new()
	scene.pack(root)
	var err := ResourceSaver.save(scene, OUT_DIR.path_join(base_name + ".tscn"))
	root.free()
	print("%s: height %.1f m, trunk %.2f m, triangles per LOD %s" % [base_name, gen.height, gen.trunk_radius_at_base(), tris])
	return err == OK
