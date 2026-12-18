extends Node3D
## Stills of the map at named viewpoints, in every graphics configuration asked, for the
## before/after sheets of the light and atmosphere work (lot nature-light). One run renders
## every (preset, look) pair on every viewpoint, switching the Graphics autoload at run time,
## so the map loads once.
##   RESOLUTION=1920x1080 flock /tmp/wargame-gpu.lock tools/render_offscreen.sh run res://tests/map_view/nature_light_shots.tscn 100000 -- --out <dir> [--configs high:play,low:play,high:cinema] [--only name,name] [--flicker]
## Files: <out>/<config with ':' as '_'>/<name>.png (a config is preset:look or preset:look:field=value+field=value).
## `--variants <file>`: instead of the configs, one look per line, "name|base look|look field=value,...|preset
## field=value,..." (the last two optional; a `#` starts a comment), rendered on the preset given by --graphics (or the
## current one) into <out>/<name>/.
## With --flicker nothing is saved: for each viewpoint the wind is frozen, the camera is moved by
## a few millimetres between 8 frames and the mean temporal standard deviation of the pixels is
## printed (FLICKER config name value, 0..1 of the colour range). Lower is a calmer image.

@export var map_scene: PackedScene
## Optional file names, one per viewpoint pair.
@export var names := PackedStringArray()
## Pairs of points: camera position, then the point it looks at. The Y of every point is a height
## above the ground.
@export var viewpoints := PackedVector3Array()
@export var settle_frames := 70
@export var fov := 72.0

var _camera := Camera3D.new()


func _ready() -> void:
	add_child(map_scene.instantiate())
	_camera.far = 3000.0
	_camera.fov = fov
	add_child(_camera)
	_camera.make_current()
	for f in 3:
		await get_tree().physics_frame
	var out_dir := _arg("--out", "user://shots")
	var configs := _arg("--configs", "").split(",", false)
	var only := _arg("--only", "").split(",", false)
	var flicker := OS.get_cmdline_user_args().has("--flicker")
	var graphics := get_node("/root/Graphics")
	var variants := _read_variants(_arg("--variants", ""))
	var base_preset := (graphics.get(&"preset") as GraphicsPreset).preset_name
	if not variants.is_empty():
		configs = PackedStringArray(variants.keys())
	elif configs.is_empty():
		configs = PackedStringArray([_current_config(graphics)])
	for config in configs:
		if variants.has(config):
			graphics.call(&"use", base_preset)
			if not str(variants[config].get_meta(&"preset_spec", "")).is_empty():
				graphics.call(&"override_preset", variants[config].get_meta(&"preset_spec"))
			graphics.call(&"show_look", variants[config])
		else:
			var parts := config.split(":")
			graphics.call(&"use", parts[0])
			# A tree from before the looks existed (the "before" pictures) has no set_look.
			if graphics.has_method(&"set_look"):
				# The cinema stills are the title-screen ones: the sun is free to take its low elevation.
				graphics.set(&"sun_free", parts.size() > 1 and parts[1] == "cinema")
				graphics.call(&"set_look", parts[1] if parts.size() > 1 else "play")
			# A third part overrides preset fields, "+" between fields: low:play:taa=true+fxaa=false
			if parts.size() > 2:
				graphics.call(&"override_preset", parts[2].replace("+", ","))
		var dir := out_dir.path_join(config.replace(":", "_").replace("=", "-").replace("+", "_"))
		DirAccess.make_dir_recursive_absolute(dir)
		for k in viewpoints.size() / 2:
			var shot := names[k] if k < names.size() else "view_%02d" % k
			if not only.is_empty() and not only.has(shot):
				continue
			var from := _resolve(viewpoints[k * 2])
			var to := _resolve(viewpoints[k * 2 + 1])
			_camera.look_at_from_position(from, to)
			for f in settle_frames:
				await get_tree().process_frame
			if flicker:
				var value := await _flicker(from, to)
				print("FLICKER %s %s %.5f" % [config, shot, value])
				continue
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(dir.path_join(shot + ".png"))
			print("saved ", dir.path_join(shot + ".png"))
	get_tree().quit()


## Mean over the pixels of the standard deviation, through 8 frames, of the luminance, with the
## camera moved by 2 mm steps (sub-pixel motion at any distance of a few metres).
func _flicker(from: Vector3, to: Vector3) -> float:
	var frames: Array[PackedFloat32Array] = []
	var step := (to - from).cross(Vector3.UP).normalized() * 0.002
	var saved_scale := Engine.time_scale
	Engine.time_scale = 0.0001
	for k in 8:
		_camera.look_at_from_position(from + step * k, to)
		for f in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.convert(Image.FORMAT_L8)
		image.resize(image.get_width() / 2, image.get_height() / 2, Image.INTERPOLATE_NEAREST)
		var data := image.get_data()
		var lum := PackedFloat32Array()
		lum.resize(data.size())
		for i in data.size():
			lum[i] = float(data[i]) / 255.0
		frames.append(lum)
	Engine.time_scale = saved_scale
	var count := frames[0].size()
	var total := 0.0
	for i in count:
		var mean := 0.0
		for k in 8:
			mean += frames[k][i]
		mean /= 8.0
		var variance := 0.0
		for k in 8:
			variance += (frames[k][i] - mean) * (frames[k][i] - mean)
		total += sqrt(variance / 8.0)
	return total / count


func _read_variants(path: String) -> Dictionary:
	var result := {}
	if path.is_empty():
		return result
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		if line.strip_edges().begins_with("#"):
			continue
		var parts := line.split("|")
		if parts.size() < 2:
			continue
		var base := load((Graphics.LOOKS as Dictionary)[parts[1].strip_edges()]) as LookProfile
		var profile := base.duplicate() as LookProfile
		if parts.size() > 2:
			for pair in parts[2].split(",", false):
				var field := pair.get_slice("=", 0).strip_edges()
				if field in profile:
					var raw := pair.get_slice("=", 1).strip_edges()
					profile.set(field, load(raw) if raw.begins_with("res://") else str_to_var(raw))
				else:
					push_warning("variant %s: unknown field %s" % [parts[0], field])
		if parts.size() > 3:
			profile.set_meta(&"preset_spec", parts[3].strip_edges())
		profile.look_name = parts[0].strip_edges()
		result[parts[0].strip_edges()] = profile
	return result


func _current_config(graphics: Node) -> String:
	return "%s:%s" % [(graphics.get(&"preset") as GraphicsPreset).preset_name, graphics.get(&"look_name") if graphics.has_method(&"set_look") else "play"]


func _resolve(point: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(Vector3(point.x, 2000.0, point.z), Vector3(point.x, -500.0, point.z), 1)
	var hit := _camera.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		push_error("No ground under %s" % point)
		return point
	return Vector3(point.x, (hit.position as Vector3).y + point.y, point.z)


func _arg(flag: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback
