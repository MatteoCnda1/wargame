extends SceneTree
## Builds a map from its MapLayout, headless.
##
## Usage:
##   godot --headless --path . --script res://tools/build_map.gd -- <layout.tres> [--preview <dir>] [--preview-only]
##
## Writes next to the layout: terrain/ (Terrain3D regions and scattered
## vegetation instances), terrain_assets.tres, terrain_material.tres, generated/
## (river, caves, tree collision) and the map scene. With --preview, also writes
## a shaded top view PNG.

const TERRAIN_TEXTURES := "res://assets/textures/terrain"
const ENVIRONMENT_SCENE := "res://game/world/environment/day_environment.tscn"
const WATER_MATERIAL := "res://game/world/water/river_water.tres"
const CAVE_ROCK_MATERIAL := "res://game/world/map/materials/cave_rock.tres"
const CAVE_FLOOR_MATERIAL := "res://game/world/map/materials/cave_floor.tres"
const CAVE_SKIN_MATERIAL := "res://game/world/map/materials/cave_skin.tres"
const CAVE_ROOT_MATERIAL := "res://game/world/map/materials/cave_root.tres"
const CAVE_TIMBER_MATERIAL := "res://game/world/map/materials/cave_timber.tres"
## Side of the cells the cave collision is split into, in meters.
const CAVE_COLLISION_CHUNK := 12.0
const TEXTURE_NAMES: Array[String] = ["grass", "rock", "dirt", "mud", "riverbed", "forest_floor", "worn_grass", "scree", "rocky_grass", "mossy_rock"]
## Per texture: uv_scale, detiling rotation, detiling shift, normal depth, ao strength.
const TEXTURE_SETTINGS: Array[Array] = [
	[0.12, 0.6, 0.3, 1.0, 0.5],
	[0.06, 0.25, 0.2, 1.2, 0.6],
	[0.15, 0.4, 0.3, 1.0, 0.5],
	[0.15, 0.4, 0.3, 1.0, 0.5],
	[0.2, 0.5, 0.3, 1.0, 0.6],
	[0.12, 0.6, 0.3, 1.0, 0.5],
	[0.12, 0.6, 0.3, 1.0, 0.5],
	[0.15, 0.5, 0.3, 1.1, 0.6],
	[0.1, 0.5, 0.3, 1.0, 0.5],
	[0.06, 0.25, 0.2, 1.2, 0.6],
]


## The builder of the run, for the helpers that need the finished terrain.
var builder_ref: TerrainBuilder


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <layout.tres> [--preview <dir>] [--preview-only]")
		quit(2)
		return
	var layout := load(args[0]) as MapLayout
	if layout == null:
		push_error("not a MapLayout: " + args[0])
		quit(2)
		return
	var problems := _check_layout(layout)
	if not problems.is_empty():
		for problem in problems:
			push_error("layout: " + problem)
		quit(2)
		return
	var preview_dir := ""
	var idx := args.find("--preview")
	if idx >= 0 and idx + 1 < args.size():
		preview_dir = args[idx + 1]
	var preview_only := args.has("--preview-only")
	var map_dir := args[0].get_base_dir()

	var t0 := Time.get_ticks_msec()
	var builder := TerrainBuilder.new(layout)
	builder_ref = builder
	builder.build()
	var height_img := builder.make_height_image()
	var control_img := builder.make_control_image()
	var color_img := builder.make_color_image()
	print("terrain built in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	_report(builder)
	for w in builder.warnings:
		print("WARNING: ", w)
	if not builder.errors.is_empty():
		for e in builder.errors:
			push_error(e)
		quit(1)
		return
	t0 = Time.get_ticks_msec()
	var scatter := VegetationScatter.new(builder)
	scatter.scatter(layout.vegetation)
	print("vegetation scattered in %.1f s: %d instances, %d trunk colliders" % [
		(Time.get_ticks_msec() - t0) / 1000.0, scatter.instance_count(), scatter.colliders.size()])
	for batch in scatter.batches:
		print("  %s: %d" % [batch.scene.resource_path.get_file().get_basename(), batch.transforms.size()])
	for rule: ScatterRule in layout.vegetation:
		print("  rule %s: %d placed of %.0f asked by the density" % [
			rule.rule_name, scatter.placed.get(rule.rule_name, 0), scatter.expected.get(rule.rule_name, 0.0)])
	for w in scatter.warnings:
		print("WARNING: ", w)

	if not preview_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(preview_dir)
		var path := preview_dir.path_join(layout.map_name + "_top.png")
		_make_preview(builder, control_img, scatter).save_png(path)
		print("preview: ", path)
	if preview_only:
		quit(0)
		return

	var ok := await _save_terrain(layout, map_dir, height_img, control_img, color_img, scatter)
	if ok:
		ok = await _save_scene(builder, scatter, map_dir)
	quit(0 if ok else 1)


## Settings the builder cannot work with; empty when the layout is usable.
func _check_layout(layout: MapLayout) -> PackedStringArray:
	var problems := PackedStringArray()
	if layout.region_size <= 0 or layout.size % (2 * layout.region_size) != 0:
		problems.append("size (%d) must be a multiple of 2 x region_size (%d)" % [layout.size, layout.region_size])
	if layout.navmesh_template == null:
		problems.append("navmesh_template is missing")
	if layout.movement == null:
		problems.append("movement is missing")
	if layout.nav_chunk_size <= 0.0:
		problems.append("nav_chunk_size must be positive")
	return problems


func _report(builder: TerrainBuilder) -> void:
	var lo := INF
	var hi := -INF
	for h in builder.heights:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	print("height range: %.1f .. %.1f m" % [lo, hi])
	for c in builder.caves.size():
		var path := builder.caves[c]
		var cave := builder.layout.caves[c]
		print("cave %d: length %.0f m, open end %s" % [c, path.length, path.open_end])
		for k in cave.points.size():
			var p := cave.points[k]
			var at := path.field.project(Vector2(p.x, p.z))
			var s := path.at(at)
			var ground := builder.height_at(Vector2(p.x, p.z))
			print("  point %d: floor %.1f, ceiling %.1f, terrain %.1f (cover %.1f m)" % [k, s.x, s.x + s.z, ground, ground - s.x - s.z])
	var hole_count := 0
	for v in builder.holes:
		hole_count += v
	print("holes: %d px" % hole_count)


func _save_terrain(layout: MapLayout, map_dir: String, height_img: Image, control_img: Image, color_img: Image, scatter: VegetationScatter) -> bool:
	var data_dir := map_dir.path_join("terrain")
	_clear_dir(data_dir)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(data_dir))

	var terrain := Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.region_size = layout.region_size as Terrain3D.RegionSize
	terrain.vertex_spacing = 1.0
	terrain.assets = _make_assets(scatter)
	var ground := layout.ground if layout.ground != null else GroundStyle.new()
	terrain.material = _make_material(ground)
	root.add_child(terrain)
	await process_frame
	# The shader exists once the material is in a Terrain3D in the tree: its
	# parameters set before that are lost (the saved file keeps none of them).
	_tune_material(terrain.material, ground)
	var half := layout.half_size()
	terrain.data.import_images([height_img, control_img, color_img], Vector3(-half, 0.0, -half), 0.0, 1.0)
	for id in scatter.batches.size():
		var batch := scatter.batches[id]
		if not batch.transforms.is_empty():
			terrain.instancer.add_transforms(id, batch.transforms, batch.colors, false)
	terrain.data.save_directory(data_dir)

	var assets_path := map_dir.path_join("terrain_assets.tres")
	var material_path := map_dir.path_join("terrain_material.tres")
	# The Graphics autoload turned dual scaling on when the terrain entered the tree
	# (high preset): the saved material has it off, the preset decides at load.
	terrain.material.dual_scaling_enabled = false
	var err := ResourceSaver.save(terrain.assets, assets_path)
	err = maxi(err, ResourceSaver.save(terrain.material, material_path))
	print("terrain saved: ", data_dir, " (", DirAccess.get_files_at(data_dir).size(), " regions)")
	terrain.queue_free()
	await process_frame
	return err == OK


## The map scene: environment, terrain, the generated world pieces and the
## navigation mesh.
func _save_scene(builder: TerrainBuilder, scatter: VegetationScatter, map_dir: String) -> bool:
	var layout := builder.layout
	var generated_dir := map_dir.path_join("generated")
	# Every file in it is rebuilt: nothing stale (old chunk or shape) survives.
	_clear_dir(generated_dir)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(generated_dir))
	var world := Node3D.new()
	world.name = layout.map_name.to_pascal_case()

	var environment := (load(ENVIRONMENT_SCENE) as PackedScene).instantiate()
	world.add_child(environment)
	environment.owner = world

	var terrain := Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.region_size = layout.region_size as Terrain3D.RegionSize
	terrain.vertex_spacing = 1.0
	terrain.data_directory = map_dir.path_join("terrain")
	terrain.assets = load(map_dir.path_join("terrain_assets.tres"))
	terrain.material = load(map_dir.path_join("terrain_material.tres"))
	# Bots fight everywhere on the map: collision must not follow the camera only.
	terrain.collision_mode = Terrain3DCollision.FULL_GAME
	world.add_child(terrain)
	terrain.owner = world
	var nav_baker := NavChunkBaker.new(layout.navmesh_template, layout.nav_chunk_size, terrain)

	if layout.river != null:
		var water := MeshInstance3D.new()
		water.name = "River"
		water.mesh = _save_resource(RiverMeshBuilder.build(layout.river, builder.river_field), generated_dir.path_join("river.res"))
		water.material_override = load(WATER_MATERIAL)
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(water)
		water.owner = world

	var caves := Node3D.new()
	caves.name = "Caves"
	world.add_child(caves)
	caves.owner = world
	var cave_builder := CaveMeshBuilder.new(layout.seed)
	var dressing := CaveDressing.new(layout.seed + 17)
	for c in builder.caves.size():
		# The styled openings of this cave, by end (null = plain mouth).
		var ends: Array[CaveEntrance] = [null, null]
		for e in builder.entrances:
			if e.cave_index == c:
				ends[e.end] = e
		var mesh := cave_builder.build(builder.caves[c], ends)
		mesh = _save_resource(mesh, generated_dir.path_join("cave_%d.res" % c))
		var cave := MeshInstance3D.new()
		cave.name = "Cave%d" % c
		cave.mesh = mesh
		cave.set_surface_override_material(0, load(CAVE_FLOOR_MATERIAL))
		cave.set_surface_override_material(1, load(CAVE_ROCK_MATERIAL))
		caves.add_child(cave)
		cave.owner = world
		var body := StaticBody3D.new()
		body.name = "Collision"
		cave.add_child(body)
		body.owner = world
		var chunks := _split_faces(mesh.get_faces(), CAVE_COLLISION_CHUNK)
		for k in chunks.size():
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(chunks[k])
			# One-sided: the faces point into the tunnel. Double-sided concave
			# shapes made Jolt miss some ray casts against the walls.
			shape.backface_collision = false
			var collision := CollisionShape3D.new()
			collision.name = "Shape%d" % k
			collision.shape = _save_resource(shape, generated_dir.path_join("cave_%d_shape_%d.res" % [c, k]))
			body.add_child(collision)
			collision.owner = world
		nav_baker.add_mesh(mesh, cave.transform)
		if layout.caves[c].style == null:
			var pieces := dressing.dress(builder.caves[c], builder.height_at)
			_dress_cave(cave, pieces, generated_dir, str(c), world)
			for piece in pieces:
				nav_baker.add_mesh(load(piece.mesh_path) as Mesh, piece.transform)
		for e in ends:
			if e != null:
				_build_entrance(e, cave_builder, cave, generated_dir, world, nav_baker)

	# No grass on roads, fords and cave entrances: one mask shared by every species.
	var clearing := _save_resource(ImageTexture.create_from_image(builder.make_clearing_image()), generated_dir.path_join("grass_clearing.res")) as Texture2D
	var grass_colors := _texture_average_colors()
	for k in layout.grass.size():
		var species := layout.grass[k]
		var grass := GrassField.new()
		# The first species keeps the name of the single grass field of the old maps.
		grass.name = "Grass" if k == 0 else "Grass_" + species.species_name
		grass.terrain = terrain
		grass.species = species
		grass.texture_colors = grass_colors
		grass.clearing = clearing
		grass.clearing_rect = builder.image_rect()
		# Species differ in layout: one seed each, so that they do not line up.
		grass.seed = layout.seed + k * 7919
		world.add_child(grass)
		grass.owner = world

	var trees := TreeColliders.new()
	trees.name = "TreeCollision"
	trees.data = _save_resource(scatter.colliders, generated_dir.path_join("tree_collision.res"))
	world.add_child(trees)
	trees.owner = world
	nav_baker.set_trunks(scatter.colliders)

	# The ambience of the map (wind, river, leaves, birds, occlusion): it reads the layout, the trunks and the terrain.
	var ambience := AmbienceDirector.new()
	ambience.name = "Ambience"
	ambience.layout = layout
	ambience.settings = load("res://game/data/audio/ambience_battle_01.tres") as AmbienceSettings
	ambience.sound_set = load("res://game/data/audio/ambience_sounds.tres") as AmbienceSoundSet
	world.add_child(ambience)
	ambience.owner = world

	# The terrain loads its data only inside the tree.
	root.add_child(world)
	await process_frame
	await process_frame
	var lo := INF
	var hi := -INF
	for h in builder.heights:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	nav_baker.height_range = Vector2(lo - 20.0, hi + 20.0)
	_bake_navigation(nav_baker, layout, generated_dir, world)
	root.remove_child(world)

	var scene := PackedScene.new()
	var err := scene.pack(world)
	if err == OK:
		err = ResourceSaver.save(scene, map_dir.path_join(layout.map_name + ".tscn"))
	world.free()
	print("scene saved: ", map_dir.path_join(layout.map_name + ".tscn"), " (", error_string(err), ")")
	return err == OK


## One NavigationRegion3D per chunk that has walkable ground.
func _bake_navigation(nav_baker: NavChunkBaker, layout: MapLayout, generated_dir: String, world: Node) -> void:
	var t0 := Time.get_ticks_msec()
	var holder := Node3D.new()
	holder.name = "Navigation"
	world.add_child(holder)
	holder.owner = world
	var polygons := 0
	for key in nav_baker.chunk_keys(layout.half_size()):
		var navmesh := nav_baker.bake_chunk(key)
		if navmesh == null:
			continue
		polygons += navmesh.get_polygon_count()
		var region := NavigationRegion3D.new()
		region.name = "Chunk_%d_%d" % [key.x, key.y]
		region.navigation_mesh = _save_resource(navmesh, generated_dir.path_join("nav_%d_%d.res" % [key.x, key.y]))
		holder.add_child(region)
		region.owner = world
	print("navigation baked in %.1f s: %d chunks, %d polygons" % [
		(Time.get_ticks_msec() - t0) / 1000.0, holder.get_child_count(), polygons])


## Groups triangles by the horizontal cell of their center: smaller pieces keep
## the broad phase bounds tight.
func _split_faces(faces: PackedVector3Array, cell: float) -> Array[PackedVector3Array]:
	var groups: Dictionary[Vector2i, PackedVector3Array] = {}
	for t in range(0, faces.size(), 3):
		var center := (faces[t] + faces[t + 1] + faces[t + 2]) / 3.0
		var key := Vector2i(floori(center.x / cell), floori(center.z / cell))
		var group: PackedVector3Array = groups.get(key, PackedVector3Array())
		group.append_array([faces[t], faces[t + 1], faces[t + 2]])
		groups[key] = group
	var result: Array[PackedVector3Array] = []
	for key: Vector2i in groups:
		result.append(groups[key])
	return result


## A styled opening: the rock skin over the terrain wall around it, the floor
## of its threshold (with collision and navigation), the rocks around it,
## bushes, roots, shoring and mist.
func _build_entrance(e: CaveEntrance, cave_builder: CaveMeshBuilder, cave: Node3D, generated_dir: String, world: Node, nav_baker: NavChunkBaker) -> void:
	var gaps := builder_ref.uncovered_points(e)
	if not gaps.is_empty():
		print("WARNING: cave %d opening %d: %d points of the dropped terrain cells are not covered by the rock skin or the threshold floor (x, y, u): %s" % [e.cave_index, e.end, gaps.size(), gaps.slice(0, 12)])
	var work := builder_ref.earthwork(e)
	print("cave %d opening %d: set back %.1f m, earthwork fill %.0f m3, cut %.0f m3, highest fill %.2f m" % [
		e.cave_index, e.end, e.recess, work.fill, work.cut, work.max_rise])
	var tag := "%d_%d" % [e.cave_index, e.end]
	var holder := Node3D.new()
	holder.name = "Entrance%d" % e.end
	cave.add_child(holder)
	holder.owner = world
	# For the tests and the game: where the opening is.
	holder.set_meta(&"mouth", e.mouth)
	holder.set_meta(&"out", e.out)
	holder.set_meta(&"half_width", e.half_width)
	holder.set_meta(&"top", e.top_height())
	holder.set_meta(&"recess", e.recess)
	holder.set_meta(&"daylight", e.daylight)
	holder.set_meta(&"fill", work.fill)
	holder.set_meta(&"cut", work.cut)
	holder.set_meta(&"max_rise", work.max_rise)
	var portal := MeshInstance3D.new()
	portal.name = "Portal"
	var portal_mesh := cave_builder.build_portal(e)
	portal.mesh = _save_resource(portal_mesh, generated_dir.path_join("cave_%s_portal.res" % tag))
	portal.set_surface_override_material(0, load(CAVE_SKIN_MATERIAL))
	portal.set_surface_override_material(1, load(CAVE_FLOOR_MATERIAL))
	holder.add_child(portal)
	portal.owner = world
	# The threshold floor (surface 1) is ground to walk on: collision and
	# navigation, one-sided like the floor of the tunnel.
	var threshold := StaticBody3D.new()
	threshold.name = "ThresholdCollision"
	holder.add_child(threshold)
	threshold.owner = world
	var floor_shape := ConcavePolygonShape3D.new()
	floor_shape.set_faces(_surface_faces(portal_mesh, 1))
	floor_shape.backface_collision = false
	var floor_collision := CollisionShape3D.new()
	floor_collision.name = "Shape"
	floor_collision.shape = _save_resource(floor_shape, generated_dir.path_join("cave_%s_threshold_shape.res" % tag))
	threshold.add_child(floor_collision)
	floor_collision.owner = world
	nav_baker.add_faces(_surface_faces(portal_mesh, 1))

	var dressing := CaveEntranceDressing.new(e, builder_ref.layout.seed + e.cave_index * 977)
	dressing.build()
	_dress_cave(holder, dressing.rocks, generated_dir, tag, world, e.style.rock_lod_bias)
	for piece in dressing.rocks:
		nav_baker.add_mesh(load(piece.mesh_path) as Mesh, piece.transform)

	if dressing.roots != null:
		var roots := MeshInstance3D.new()
		roots.name = "Roots"
		roots.mesh = _save_resource(dressing.roots, generated_dir.path_join("cave_%s_roots.res" % tag))
		roots.material_override = e.style.root_material if e.style.root_material != null else load(CAVE_ROOT_MATERIAL)
		roots.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(roots)
		roots.owner = world

	if dressing.timber != null:
		var timber := MeshInstance3D.new()
		timber.name = "Timber"
		timber.mesh = _save_resource(dressing.timber.mesh, generated_dir.path_join("cave_%s_timber.res" % tag))
		timber.material_override = e.style.timber_material if e.style.timber_material != null else load(CAVE_TIMBER_MATERIAL)
		holder.add_child(timber)
		timber.owner = world
		nav_baker.add_mesh(dressing.timber.mesh, Transform3D.IDENTITY)
		for k in dressing.timber.posts.size():
			var post := dressing.timber.posts[k]
			var body := StaticBody3D.new()
			body.name = "Post%dCollision" % k
			body.transform = post.transform
			var shape := BoxShape3D.new()
			shape.size = post.size
			var collision := CollisionShape3D.new()
			collision.name = "Shape"
			collision.shape = shape
			body.add_child(collision)
			timber.add_child(body)
			body.owner = world
			collision.owner = world

	_add_plants(holder, dressing.bushes, "Bushes", e.style.vegetation_range, world)
	_add_plants(holder, dressing.branches, "Branches", e.style.vegetation_range, world)

	var mist := CaveMist.new()
	mist.name = "Mist"
	mist.opening = Vector2(e.max_half_width() * 2.0, e.top_height())
	mist.depth = e.style.mist_depth
	mist.spill = e.style.mist_spill
	mist.density = e.style.mist_density
	mist.color = e.style.mist_color
	mist.height_share = e.style.mist_height
	mist.card_strength = e.style.mist_card_strength
	var z_axis := e.out
	var x_axis := Vector3.UP.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis)
	mist.transform = Transform3D(Basis(x_axis, y_axis, z_axis), e.mouth)
	holder.add_child(mist)
	mist.owner = world


## One MultiMeshInstance3D per mesh of `groups` (mesh path -> transforms).
func _add_plants(holder: Node3D, groups: Dictionary[String, Array], prefix: String, range_end: float, world: Node) -> void:
	var variant := 0
	for mesh_path in groups:
		var transforms: Array = groups[mesh_path]
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = load(mesh_path) as Mesh
		multi.instance_count = transforms.size()
		for k in transforms.size():
			multi.set_instance_transform(k, transforms[k])
		var instance := MultiMeshInstance3D.new()
		instance.name = "%s%d" % [prefix, variant]
		instance.multimesh = multi
		instance.visibility_range_end = range_end
		holder.add_child(instance)
		instance.owner = world
		variant += 1


## Triangles of one surface of a mesh, as a flat list of vertices.
func _surface_faces(mesh: ArrayMesh, surface: int) -> PackedVector3Array:
	var arrays := mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces := PackedVector3Array()
	for i in indices:
		faces.append(vertices[i])
	return faces


## Boulders around the openings of a cave, each with a static convex body (the
## scale is baked into the shape: physics bodies must not be scaled).
func _dress_cave(cave: Node3D, pieces: Array[CaveDressing.Piece], generated_dir: String, tag: String, world: Node, lod_bias := 1.0) -> void:
	var holder := Node3D.new()
	holder.name = "Dressing"
	cave.add_child(holder)
	holder.owner = world
	for k in pieces.size():
		var piece := pieces[k]
		var mesh := load(piece.mesh_path) as Mesh
		var rock := MeshInstance3D.new()
		rock.name = "Rock%d" % k
		rock.mesh = mesh
		rock.transform = piece.transform
		rock.lod_bias = lod_bias
		holder.add_child(rock)
		rock.owner = world
		var scale := piece.transform.basis.get_scale().x
		var hull := mesh.create_convex_shape(true, true) as ConvexPolygonShape3D
		var points := hull.points
		for i in points.size():
			points[i] *= scale
		hull.points = points
		var body := StaticBody3D.new()
		body.name = "Rock%dCollision" % k
		body.transform = Transform3D(piece.transform.basis.orthonormalized(), piece.transform.origin)
		var collision := CollisionShape3D.new()
		collision.name = "Shape"
		collision.shape = _save_resource(hull, generated_dir.path_join("cave_%s_rock_%d_shape.res" % [tag, k]))
		body.add_child(collision)
		holder.add_child(body)
		body.owner = world
		collision.owner = world


## Saves a generated resource and returns it loaded from disk, so the scene
## references the file instead of embedding a copy.
func _save_resource(resource: Resource, path: String) -> Resource:
	var err := ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("cannot save %s: %s" % [path, error_string(err)])
		return resource
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)


func _make_assets(scatter: VegetationScatter) -> Terrain3DAssets:
	var assets := Terrain3DAssets.new()
	# One mesh asset per scene variant, in batch order.
	for id in scatter.batches.size():
		var batch := scatter.batches[id]
		var rule := batch.rule
		var mesh_asset := Terrain3DMeshAsset.new()
		mesh_asset.name = batch.scene.resource_path.get_file().get_basename()
		mesh_asset.scene_file = batch.scene
		mesh_asset.cast_shadows = RenderingServer.SHADOW_CASTING_SETTING_ON if rule.cast_shadows else RenderingServer.SHADOW_CASTING_SETTING_OFF
		for lod in rule.lod_ranges.size():
			mesh_asset.set_lod_range(lod, rule.lod_ranges[lod])
		mesh_asset.last_lod = rule.lod_ranges.size() - 1
		mesh_asset.last_shadow_lod = rule.last_shadow_lod
		mesh_asset.shadow_impostor = rule.shadow_impostor
		mesh_asset.fade_margin = rule.fade_margin
		assets.set_mesh_asset(id, mesh_asset)
	for id in TEXTURE_NAMES.size():
		var tex_name := TEXTURE_NAMES[id]
		var settings := TEXTURE_SETTINGS[id]
		var ta := Terrain3DTextureAsset.new()
		ta.name = tex_name
		ta.albedo_texture = load(TERRAIN_TEXTURES.path_join(tex_name).path_join(tex_name + "_alb_ht.png"))
		ta.normal_texture = load(TERRAIN_TEXTURES.path_join(tex_name).path_join(tex_name + "_nrm_rgh.png"))
		ta.uv_scale = settings[0]
		ta.detiling_rotation = settings[1]
		ta.detiling_shift = settings[2]
		ta.normal_depth = settings[3]
		ta.ao_strength = settings[4]
		assets.set_texture_asset(id, ta)
	return assets


## Linear average albedo of each terrain texture, to tint the grass like the ground.
func _texture_average_colors() -> PackedColorArray:
	var colors := PackedColorArray()
	for tex_name in TEXTURE_NAMES:
		var path := TERRAIN_TEXTURES.path_join(tex_name).path_join(tex_name + "_alb_ht.png")
		var image := Image.load_from_file(ProjectSettings.globalize_path(path))
		image.convert(Image.FORMAT_RGB8)
		# Halving steps average every pixel (a direct resize would sample a few).
		while image.get_width() > 1:
			image.resize(maxi(image.get_width() / 2, 1), maxi(image.get_height() / 2, 1), Image.INTERPOLATE_BILINEAR)
		colors.append(image.get_pixel(0, 0).srgb_to_linear())
	return colors


func _make_material(ground: GroundStyle) -> Terrain3DMaterial:
	var material := Terrain3DMaterial.new()
	# Noise hills beyond the map edges so the horizon is not empty (no collision there).
	material.world_background = Terrain3DMaterial.NOISE
	material.auto_shader_enabled = false
	material.macro_variation_enabled = true
	material.projection_enabled = true
	# Off in the saved material: the graphics preset turns it on (high only), so the
	# shader is not generated twice at load in the low preset.
	material.dual_scaling_enabled = false
	return material


## The textures repeat: macro colour variation (two noises) hides it close up,
## dual scaling at a distance, a sharper height blend breaks the transitions.
func _tune_material(material: Terrain3DMaterial, ground: GroundStyle) -> void:
	material.set_shader_param("blend_sharpness", ground.blend_sharpness)
	material.set_shader_param("macro_variation1", ground.macro_variation_1)
	material.set_shader_param("macro_variation2", ground.macro_variation_2)
	material.set_shader_param("noise1_scale", ground.macro_scale_1)
	material.set_shader_param("noise2_scale", ground.macro_scale_2)
	material.set_shader_param("macro_variation_slope", ground.macro_slope)
	material.set_shader_param("dual_scale_texture", ground.dual_scale_texture)
	material.set_shader_param("dual_scale_near", ground.dual_scale_near)
	material.set_shader_param("dual_scale_far", ground.dual_scale_far)
	material.set_shader_param("dual_scale_reduction", ground.dual_scale_reduction)


func _clear_dir(dir: String) -> void:
	var abs_dir := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	for f in DirAccess.get_files_at(abs_dir):
		DirAccess.remove_absolute(abs_dir.path_join(f))


## Shaded top view: hillshade times the color of the dominant texture.
func _make_preview(builder: TerrainBuilder, control_img: Image, scatter: VegetationScatter) -> Image:
	const COLORS: Array[Color] = [
		Color(0.42, 0.55, 0.25), Color(0.55, 0.53, 0.5), Color(0.6, 0.46, 0.3),
		Color(0.4, 0.3, 0.2), Color(0.45, 0.45, 0.42), Color(0.22, 0.32, 0.15), Color(0.5, 0.55, 0.3),
		Color(0.52, 0.5, 0.46), Color(0.45, 0.5, 0.3), Color(0.4, 0.45, 0.32)]
	var n := builder.n
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var control := control_img.get_data()
	var light := Vector3(-1.0, 1.4, -1.0).normalized()
	for iz in n:
		for ix in n:
			var i := iz * n + ix
			var h := builder.heights
			var gx := h[iz * n + mini(ix + 1, n - 1)] - h[iz * n + maxi(ix - 1, 0)]
			var gz := h[mini(iz + 1, n - 1) * n + ix] - h[maxi(iz - 1, 0) * n + ix]
			var normal := Vector3(-gx, 2.0, -gz).normalized()
			var shade := clampf(normal.dot(light), 0.0, 1.0) * 0.85 + 0.25
			var value := control.decode_u32(i * 4)
			var base := (value >> 27) & 0x1F
			var over := (value >> 22) & 0x1F
			var blend := ((value >> 14) & 0xFF) / 255.0
			var c := COLORS[base].lerp(COLORS[over], blend) * shade
			var depth := builder.water_depth(i)
			if depth > 0.0:
				c = c.lerp(Color(0.15, 0.3, 0.45), clampf(0.5 + depth * 0.3, 0.0, 0.9))
			if value & 4:
				c = Color(1, 0, 0)
			elif not (value & 2) and depth == 0.0:
				c = c.darkened(0.35)
			img.set_pixel(ix, iz, c)
	var half := builder.layout.half_size()
	for batch in scatter.batches:
		for t in batch.transforms:
			var px := Vector2i(roundi(t.origin.x + half), roundi(t.origin.z + half))
			if px.x >= 0 and px.y >= 0 and px.x < n and px.y < n:
				img.set_pixelv(px, Color(0.05, 0.16, 0.05))
	return img
