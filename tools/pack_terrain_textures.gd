extends SceneTree
## Packs raw PBR maps into Terrain3D texture sets and writes their import settings.
##
## Usage (headless):
##   godot --headless --path . --script res://tools/pack_terrain_textures.gd -- <raw_dir> [name,name...]
##   godot --headless --path . --import
##
## Output per set, in res://assets/textures/terrain/<name>/:
##   <name>_alb_ht.png   RGB albedo, A height (normalized)
##   <name>_nrm_rgh.png  RGB OpenGL normal with AO baked in, A roughness

const OUT_DIR := "res://assets/textures/terrain"
const SIZE := 2048

## Order matters: the index is the Terrain3D texture id (TerrainBuilder.Tex).
## "source" is a Poly Haven asset id (polyhaven) or an ambientCG asset id (ambientcg).
const SETS: Array[Dictionary] = [
	{"name": "grass", "source": "Grass004", "provider": "ambientcg"},
	{"name": "rock", "source": "rock_face_04", "provider": "polyhaven"},
	{"name": "dirt", "source": "muddy_tracks", "provider": "polyhaven"},
	{"name": "mud", "source": "brown_mud_02", "provider": "polyhaven"},
	{"name": "riverbed", "source": "river_small_rocks", "provider": "polyhaven"},
	{"name": "forest_floor", "source": "forrest_ground_01", "provider": "polyhaven"},
	{"name": "worn_grass", "source": "Ground037", "provider": "ambientcg"},
	{"name": "scree", "source": "rocky_trail", "provider": "polyhaven"},
	{"name": "rocky_grass", "source": "rocky_terrain_02", "provider": "polyhaven"},
	{"name": "mossy_rock", "source": "aerial_rocks_02", "provider": "polyhaven"},
]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 1 or args.size() > 2:
		push_error("usage: -- <raw_dir> [name,name...]")
		quit(2)
		return
	var raw_dir: String = args[0].path_join("textures")
	# Packing again an unchanged set rewrites the same image: pick the new ones.
	var only := args[1].split(",") if args.size() == 2 else PackedStringArray()
	var failed := 0
	var packed := 0
	for set_info: Dictionary in SETS:
		if not only.is_empty() and not only.has(set_info.name):
			continue
		packed += 1
		if not _pack_set(raw_dir, set_info):
			failed += 1
	print("packed %d/%d sets" % [packed - failed, packed])
	quit(1 if failed > 0 else 0)


func _pack_set(raw_dir: String, set_info: Dictionary) -> bool:
	var source: String = set_info.source
	var maps := _map_paths(raw_dir, source, set_info.provider)
	var albedo := _load(maps.albedo)
	var height := _load(maps.height)
	var normal := _load(maps.normal)
	var rough := _load(maps.rough)
	var ao := _load(maps.ao, false)
	if albedo == null or height == null or normal == null or rough == null:
		push_error("missing maps for " + source)
		return false

	# pack_image(rgb, alpha, ao, invert_green, invert_alpha, normalize_alpha, alpha_channel, ao_channel)
	var alb_ht: Image = Terrain3DUtil.pack_image(albedo, height, null, false, false, true, 0, 0)
	var nrm_rgh: Image = Terrain3DUtil.pack_image(normal, rough, ao, false, false, false, 0, 0)
	if alb_ht == null or nrm_rgh == null:
		push_error("pack_image failed for " + source)
		return false

	var dir := OUT_DIR.path_join(set_info.name)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var ok := true
	for pair: Array in [[alb_ht, "_alb_ht.png"], [nrm_rgh, "_nrm_rgh.png"]]:
		var path: String = dir.path_join(set_info.name + pair[1])
		var img: Image = pair[0]
		if img.get_size() != Vector2i(SIZE, SIZE):
			img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
		if img.save_png(path) != OK:
			push_error("cannot write " + path)
			ok = false
			continue
		_write_import_settings(path)
		print("  ", path)
	return ok


func _map_paths(raw_dir: String, source: String, provider: String) -> Dictionary:
	if provider == "ambientcg":
		var prefix := raw_dir.path_join(source + "_2K-JPG").path_join(source + "_2K-JPG")
		return {
			"albedo": prefix + "_Color.jpg", "height": prefix + "_Displacement.jpg",
			"normal": prefix + "_NormalGL.jpg", "rough": prefix + "_Roughness.jpg",
			"ao": prefix + "_AmbientOcclusion.jpg"}
	var prefix := raw_dir.path_join(source).path_join(source)
	return {
		"albedo": prefix + "_Diffuse_2k.jpg", "height": prefix + "_Displacement_2k.jpg",
		"normal": prefix + "_nor_gl_2k.jpg", "rough": prefix + "_Rough_2k.jpg",
		"ao": prefix + "_AO_2k.jpg"}


func _load(path: String, required: bool = true) -> Image:
	if not FileAccess.file_exists(path):
		if required:
			push_error("not found: " + path)
		return null
	return Image.load_from_file(path)


## Terrain3D needs VRAM compressed, high quality (BPTC), no normal-map
## conversion and generated mipmaps. Godot keeps these params on import.
func _write_import_settings(png_path: String) -> void:
	var cfg := ConfigFile.new()
	var import_path := png_path + ".import"
	if FileAccess.file_exists(import_path):
		cfg.load(import_path)
	cfg.set_value("remap", "importer", "texture")
	cfg.set_value("remap", "type", "CompressedTexture2D")
	cfg.set_value("params", "compress/mode", 2)
	cfg.set_value("params", "compress/high_quality", true)
	cfg.set_value("params", "compress/normal_map", 2)
	cfg.set_value("params", "mipmaps/generate", true)
	cfg.set_value("params", "detect_3d/compress_to", 0)
	cfg.save(import_path)
