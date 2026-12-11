extends SceneTree
## Builds a map from its MapLayout, headless.
##
## Usage:
##   godot --headless --path . --script res://tools/build_map.gd -- <layout.tres> [--preview <dir>] [--preview-only]
##
## Writes next to the layout: terrain/ (Terrain3D regions), terrain_assets.tres,
## terrain_material.tres. With --preview, also writes a shaded top view PNG.

const TERRAIN_TEXTURES := "res://assets/textures/terrain"
const ENVIRONMENT_SCENE := "res://game/world/environment/day_environment.tscn"
const WATER_MATERIAL := "res://game/world/water/river_water.tres"
const CAVE_ROCK_MATERIAL := "res://game/world/map/materials/cave_rock.tres"
const CAVE_FLOOR_MATERIAL := "res://game/world/map/materials/cave_floor.tres"
const TEXTURE_NAMES: Array[String] = ["grass", "rock", "dirt", "mud", "riverbed", "forest_floor", "worn_grass"]
## Per texture: uv_scale, detiling rotation, detiling shift, normal depth, ao strength.
const TEXTURE_SETTINGS: Array[Array] = [
	[0.12, 0.6, 0.3, 1.0, 0.5],
	[0.06, 0.25, 0.2, 1.2, 0.6],
	[0.15, 0.4, 0.3, 1.0, 0.5],
	[0.15, 0.4, 0.3, 1.0, 0.5],
	[0.2, 0.5, 0.3, 1.0, 0.6],
	[0.12, 0.6, 0.3, 1.0, 0.5],
	[0.12, 0.6, 0.3, 1.0, 0.5],
]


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
	var preview_dir := ""
	var idx := args.find("--preview")
	if idx >= 0 and idx + 1 < args.size():
		preview_dir = args[idx + 1]
	var preview_only := args.has("--preview-only")
	var map_dir := args[0].get_base_dir()

	var t0 := Time.get_ticks_msec()
	var builder := TerrainBuilder.new(layout)
	builder.build()
	var height_img := builder.make_height_image()
	var control_img := builder.make_control_image()
	var color_img := builder.make_color_image()
	print("terrain built in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	_report(builder)
	for w in builder.warnings:
		print("WARNING: ", w)

	if not preview_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(preview_dir)
		var path := preview_dir.path_join(layout.map_name + "_top.png")
		_make_preview(builder, control_img).save_png(path)
		print("preview: ", path)
	if preview_only:
		quit(0)
		return

	var ok := await _save_terrain(layout, map_dir, height_img, control_img, color_img)
	ok = ok and _save_scene(builder, map_dir)
	quit(0 if ok else 1)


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


func _save_terrain(layout: MapLayout, map_dir: String, height_img: Image, control_img: Image, color_img: Image) -> bool:
	var data_dir := map_dir.path_join("terrain")
	_clear_dir(data_dir)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(data_dir))

	var terrain := Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.region_size = layout.region_size as Terrain3D.RegionSize
	terrain.vertex_spacing = 1.0
	terrain.assets = _make_assets()
	terrain.material = _make_material()
	root.add_child(terrain)
	await process_frame
	var half := layout.half_size()
	terrain.data.import_images([height_img, control_img, color_img], Vector3(-half, 0.0, -half), 0.0, 1.0)
	terrain.data.save_directory(data_dir)

	var assets_path := map_dir.path_join("terrain_assets.tres")
	var material_path := map_dir.path_join("terrain_material.tres")
	var err := ResourceSaver.save(terrain.assets, assets_path)
	err = maxi(err, ResourceSaver.save(terrain.material, material_path))
	print("terrain saved: ", data_dir, " (", DirAccess.get_files_at(data_dir).size(), " regions)")
	terrain.queue_free()
	await process_frame
	return err == OK


## The map scene: environment, terrain and the generated world pieces.
func _save_scene(builder: TerrainBuilder, map_dir: String) -> bool:
	var layout := builder.layout
	var generated_dir := map_dir.path_join("generated")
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
	for c in builder.caves.size():
		var mesh := cave_builder.build(builder.caves[c])
		mesh = _save_resource(mesh, generated_dir.path_join("cave_%d.res" % c))
		var cave := MeshInstance3D.new()
		cave.name = "Cave%d" % c
		cave.mesh = mesh
		cave.set_surface_override_material(0, load(CAVE_FLOOR_MATERIAL))
		cave.set_surface_override_material(1, load(CAVE_ROCK_MATERIAL))
		caves.add_child(cave)
		cave.owner = world
		var shape := mesh.create_trimesh_shape()
		shape.backface_collision = true
		var body := StaticBody3D.new()
		body.name = "Collision"
		var collision := CollisionShape3D.new()
		collision.name = "Shape"
		collision.shape = _save_resource(shape, generated_dir.path_join("cave_%d_shape.res" % c))
		body.add_child(collision)
		cave.add_child(body)
		body.owner = world
		collision.owner = world

	var scene := PackedScene.new()
	var err := scene.pack(world)
	if err == OK:
		err = ResourceSaver.save(scene, map_dir.path_join(layout.map_name + ".tscn"))
	world.free()
	print("scene saved: ", map_dir.path_join(layout.map_name + ".tscn"), " (", error_string(err), ")")
	return err == OK


## Saves a generated resource and returns it loaded from disk, so the scene
## references the file instead of embedding a copy.
func _save_resource(resource: Resource, path: String) -> Resource:
	var err := ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("cannot save %s: %s" % [path, error_string(err)])
		return resource
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)


func _make_assets() -> Terrain3DAssets:
	var assets := Terrain3DAssets.new()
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


func _make_material() -> Terrain3DMaterial:
	var material := Terrain3DMaterial.new()
	# Noise hills beyond the map edges so the horizon is not empty (no collision there).
	material.world_background = Terrain3DMaterial.NOISE
	material.auto_shader_enabled = false
	material.macro_variation_enabled = true
	material.projection_enabled = true
	material.set_shader_param("blend_sharpness", 0.6)
	material.set_shader_param("world_noise_height", 70.0)
	material.set_shader_param("world_noise_scale", 4.0)
	return material


func _clear_dir(dir: String) -> void:
	var abs_dir := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	for f in DirAccess.get_files_at(abs_dir):
		DirAccess.remove_absolute(abs_dir.path_join(f))


## Shaded top view: hillshade times the color of the dominant texture.
func _make_preview(builder: TerrainBuilder, control_img: Image) -> Image:
	const COLORS: Array[Color] = [
		Color(0.42, 0.55, 0.25), Color(0.55, 0.53, 0.5), Color(0.6, 0.46, 0.3),
		Color(0.4, 0.3, 0.2), Color(0.45, 0.45, 0.42), Color(0.22, 0.32, 0.15), Color(0.5, 0.55, 0.3)]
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
	return img
