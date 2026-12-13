extends SceneTree
## Generates the procedural tree stumps (flat cut, broken, rotten), headless.
##
## Usage: godot --headless --path . --script res://tools/build_stumps.gd
##
## Writes assets/models/vegetation/stumps/stump_<shape>_<n>.tscn with three meshes
## named Stump<Shape><N>LOD0..2 (the naming Terrain3D's instancer looks for), the
## meshes (…_lod<k>.res) and the cut-wood material (stump_cut.res, growth rings
## drawn by StumpGenerator.make_cut_material). The root holds the collision radius
## and height as metadata. Then rebuild the map with tools/build_map.gd.

const OUT_DIR := "res://assets/models/vegetation/stumps"
const BARK := "res://game/world/vegetation/materials/oak_bark.tres"
const VARIANTS_PER_SHAPE := 2


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var cut := StumpGenerator.make_cut_material(4711)
	var cut_path := OUT_DIR.path_join("stump_cut.res")
	ResourceSaver.save(cut, cut_path, ResourceSaver.FLAG_COMPRESS)
	cut = ResourceLoader.load(cut_path, "", ResourceLoader.CACHE_MODE_REPLACE) as Material
	var bark := load(BARK) as Material
	var failed := 0
	for shape in StumpGenerator.Shape.values():
		for variant in VARIANTS_PER_SHAPE:
			var shape_name: String = StumpGenerator.Shape.keys()[shape].to_lower()
			var generator := StumpGenerator.new(shape, 1000 + shape * 37 + variant * 5)
			generator.bark_material = bark
			generator.cut_material = cut
			if not _build(generator, shape_name, variant):
				failed += 1
	quit(1 if failed > 0 else 0)


func _build(generator: StumpGenerator, shape_name: String, variant: int) -> bool:
	var base_name := "stump_%s_%d" % [shape_name, variant]
	var root := Node3D.new()
	root.name = base_name.to_pascal_case()
	root.set_meta("trunk_radius", generator.collision_radius())
	root.set_meta("bole_height", generator.height)
	var triangles: Array[int] = []
	for lod in StumpGenerator.LODS.size():
		var mesh := generator.build_mesh(lod)
		var path := OUT_DIR.path_join("%s_lod%d.res" % [base_name, lod])
		if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("cannot save " + path)
			root.free()
			return false
		var instance := MeshInstance3D.new()
		instance.name = "%sLOD%d" % [base_name.to_pascal_case(), lod]
		instance.mesh = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as Mesh
		root.add_child(instance)
		instance.owner = root
		var count := 0
		for s in mesh.get_surface_count():
			count += mesh.surface_get_array_len(s) / 3
		triangles.append(count)
	var scene := PackedScene.new()
	scene.pack(root)
	var err := ResourceSaver.save(scene, OUT_DIR.path_join(base_name + ".tscn"))
	print("%s: height %.2f m, radius %.2f m, triangles per LOD %s" % [base_name, generator.height, generator.radius, triangles])
	root.free()
	return err == OK
