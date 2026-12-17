extends Node3D
## Map + fighting units bench: AI duels between real units (default visual, their sound, the duel AI) on the
## central plain of a map, measured in-engine at a few viewpoints over the melee, then quits. A preview of the
## phase 3 "150 soldiers" bench before the soldier AI exists: 75 duels by default, so 150 units.
## The scene renders in a SubViewport at the bench resolution while the window stays tiny, as in
## view_bench.gd (the copy to the virtual display then costs nothing and the GPU runs at its real clocks).
## A duel that ended gets up again after a pause, so the melee lasts through every viewpoint.
##   RESOLUTION=320x180 tools/render_offscreen.sh run res://tests/bench/battle_01_fight_bench.tscn 100000 -- [--graphics low|high] [--pairs 75] [--only 0,2] [--size 1920x1080]
##   WINDOWS_PC=n4 WIN_BENCH_SCENE=res://tests/bench/battle_01_fight_bench.tscn tools/windows_pc.sh bench low high
## `--pairs 0` measures the same viewpoints without units (the map alone), to read the cost of the units.
## `--lods` spreads the animation levels of detail by distance to the camera, as phase 3 will: the 30 nearest
## units at LOD 0, the next 70 at LOD 1, the rest at LOD 2 (the reference mix of duel_ai_bench `lods`).
## With `film` set (battle_01_fight_film.tscn) nothing is measured: the view slowly circles the melee in the
## window, for a video:
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/bench/battle_01_fight_film.tscn <dir> 600 30
## One BENCH line per viewpoint: frame time (wall clock between two drawn frames, so the real frame rate
## with nothing capped), GPU and render CPU time, the simulation per 60 Hz tick (Unit.simulate_tick of every
## unit plus the end-of-tick resolver), draw calls, and how many duels were still fighting. Each viewpoint is
## measured over a fixed number of simulation ticks, not frames, so a fast machine (or the map alone) is
## measured over the same stretch of the fight as a slow one. The engine's physics-process monitor is not
## used: it reports the longest step of the previous second, not a time per tick.

@export var map_scene: PackedScene
## Centre of the melee on the map's ground plane (x, z); the height comes from the terrain.
@export var field_centre := Vector2(-20.0, 80.0)
@export var columns: int = 15
## Distance between two duels: across the lines (x) and between rows (z).
@export var spacing := Vector2(5.2, 6.4)
## Half the distance between the two fighters of a duel at the start.
@export var gap: float = 1.7
## Viewpoints relative to the field centre on the ground: pairs of points, camera position then target.
@export var viewpoints := PackedVector3Array()
## Ticks of simulation (60 per second) to let a viewpoint settle, then to measure it.
@export var settle_ticks: int = 120
@export var measure_ticks: int = 300
@export var reset_pause_ticks: int = 150
@export var rng_seed: int = 31
## Stills mode (--stills <dir>): a picture per viewpoint (and per matrix entry) instead of a measurement.
var stills_dir := ""
## Film mode: no measurement, the camera circles the melee and the view fills the window.
@export var film: bool = false
@export var film_radius: float = 34.0
@export var film_height: float = 10.0
## Radians per second.
@export var film_speed: float = 0.06

var _camera := Camera3D.new()
var _view := SubViewport.new()
var _terrain: Terrain3D
var _centre := Vector3.ZERO
var _pairs: Array[Dictionary] = [] # {units: [Unit, Unit], controllers: [DuelAIController, DuelAIController], at: [Vector3, Vector3], dead_ticks, round}
var _ticks: int = 0
var _film_angle: float = 0.6
var _lods: bool = false
var _lod_frames: int = 0


func _ready() -> void:
	CombatResolver.new_game()
	var size := _arg("--size", "1920x1080").split("x")
	_view.size = Vector2i(int(size[0]), int(size[1]))
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	if film:
		var container := SubViewportContainer.new()
		container.stretch = true
		container.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(container)
		container.add_child(_view)
	else:
		add_child(_view)
	var map := map_scene.instantiate()
	_view.add_child(map)
	_terrain = map.find_children("*", "Terrain3D", true, false).front() as Terrain3D
	_centre = _ground(Vector3(field_centre.x, 0.0, field_centre.y))
	_camera.far = 3000.0
	_view.add_child(_camera)
	_camera.make_current()
	stills_dir = _arg("--stills", "")
	var pair_count := int(_arg("--pairs", "75"))
	_lods = OS.get_cmdline_user_args().has("--lods")
	_spawn_duels(pair_count)
	if film:
		_place_film_camera()
		_apply_lods()
		return
	Unit.profiling = true
	var viewport := _view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	print("BENCH adapter %s, %s, %d units (%d duels) at %s%s" % [RenderingServer.get_video_adapter_name(), _view.size, pair_count * 2, pair_count, _centre,
		", animation LODs 30/70/50 by distance" if _lods else ", every unit at LOD 0"])
	var matrix := _arg("--matrix", "")
	if matrix.is_empty():
		await _measure_views("")
	else:
		# One run, several graphics configurations: "label=field=value,field=value;label=..." (see Graphics.override_preset),
		# `look:cinema` switches the look, `preset:low` the preset, `lk:field=value` changes a field of the look. Each entry starts from the stock preset and the play look.
		var graphics := get_node("/root/Graphics")
		var base_preset := (graphics.get(&"preset") as GraphicsPreset).preset_name
		for entry in matrix.split(";", false):
			var label := entry.get_slice("=", 0)
			var spec := entry.trim_prefix(label + "=") if entry.contains("=") else ""
			graphics.call(&"use", base_preset)
			graphics.call(&"set_look", "play")
			for item in spec.split(",", false):
				if item.begins_with("look:"):
					graphics.call(&"set_look", item.substr(5))
				elif item.begins_with("preset:"):
					graphics.call(&"use", item.substr(7))
				elif item.begins_with("lk:"):
					graphics.call(&"override_look", item.substr(3))
				else:
					graphics.call(&"override_preset", item)
			await _measure_views(label)
	get_tree().quit()


## Measures every viewpoint (the loop of the bench) and prints one BENCH line per viewpoint and a summary, prefixed
## with `[label] ` when a graphics matrix runs.
func _measure_views(label: String) -> void:
	var label_prefix := "[%s] " % label if not label.is_empty() else ""
	var viewport := _view.get_viewport_rid()
	var only := _arg("--only", "")
	var sums := Vector4.ZERO # frame, gpu, sim, worst p95 frame
	var count: int = 0
	for k: int in viewpoints.size() / 2:
		if not only.is_empty() and not (str(k) in only.split(",")):
			continue
		_camera.look_at_from_position(_centre + viewpoints[k * 2], _centre + viewpoints[k * 2 + 1])
		_apply_lods()
		var settle_until := _ticks + settle_ticks
		while _ticks < settle_until:
			await get_tree().process_frame
		if not stills_dir.is_empty():
			# Stills mode: one picture per viewpoint, in <dir>/<label>/view_NN.png, nothing measured.
			for f in 20:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var still_dir := stills_dir.path_join(label if not label.is_empty() else "default")
			DirAccess.make_dir_recursive_absolute(still_dir)
			_view.get_texture().get_image().save_png(still_dir.path_join("view_%02d.png" % k))
			print("saved ", still_dir.path_join("view_%02d.png" % k))
			continue
		var frame := PackedFloat32Array()
		var gpu := PackedFloat32Array()
		var cpu := PackedFloat32Array()
		var draws: int = 0
		var fighting_sum: int = 0
		var ticks_before := _ticks
		var sim_before := Unit.profile_usec + CombatResolver.profile_usec
		await RenderingServer.frame_post_draw
		var last_usec := Time.get_ticks_usec()
		while _ticks - ticks_before < measure_ticks:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			frame.append(float(now - last_usec) / 1000.0)
			last_usec = now
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu())
			draws = maxi(draws, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			fighting_sum += _fighting_pairs()
		var ticks := maxi(_ticks - ticks_before, 1)
		var sim_ms := float(Unit.profile_usec + CombatResolver.profile_usec - sim_before) / 1000.0 / ticks
		var fr := _stats(frame)
		var g := _stats(gpu)
		var c := _stats(cpu)
		print("BENCH %sview %02d: frame avg %.2f ms p95 %.2f (%.0f fps) | gpu avg %.2f p95 %.2f | render cpu avg %.2f | sim %.2f ms/tick (%d ticks, %d frames) | draw calls %d | fighting %.1f/%d" % [
			label_prefix, k, fr.x, fr.y, 1000.0 / fr.x, g.x, g.y, c.x, sim_ms, ticks, frame.size(), draws, float(fighting_sum) / maxi(frame.size(), 1), _pairs.size()])
		sums += Vector4(fr.x, g.x, sim_ms, 0.0)
		sums.w = maxf(sums.w, fr.y)
		count += 1
	if count > 0:
		print("BENCH %ssummary: mean frame %.2f ms (%.0f fps), mean gpu %.2f ms, mean sim %.2f ms/tick, worst p95 frame %.2f ms over %d views" % [
			label_prefix, sums.x / count, 1000.0 / (sums.x / count), sums.y / count, sums.z / count, sums.w, count])


func _physics_process(_delta: float) -> void:
	_ticks += 1
	for i: int in _pairs.size():
		var pair: Dictionary = _pairs[i]
		var units: Array = pair["units"]
		if not ((units[0] as Unit).is_dead or (units[1] as Unit).is_dead):
			continue
		pair["dead_ticks"] += 1
		if pair["dead_ticks"] < reset_pause_ticks:
			continue
		pair["dead_ticks"] = 0
		pair["round"] += 1
		for side: int in 2:
			var at: Vector3 = pair["at"][side]
			(units[side] as Unit).respawn(Transform3D(Basis(Vector3.UP, 0.0 if side == 0 else PI), at))
			(pair["controllers"][side] as DuelAIController).reseed(rng_seed * 1000 + i * 2 + side + int(pair["round"]) * 100003)


func _process(delta: float) -> void:
	if film:
		_film_angle += film_speed * delta
		_place_film_camera()
		_lod_frames += 1
		if _lod_frames % 30 == 0:
			_apply_lods()


## With `--lods`: LOD 0 for the 30 units nearest the camera, LOD 1 for the next 70, LOD 2 for the rest.
func _apply_lods() -> void:
	if not _lods:
		return
	var units: Array[Unit] = []
	for pair: Dictionary in _pairs:
		for unit: Unit in pair["units"]:
			units.append(unit)
	var eye := _camera.global_position
	units.sort_custom(func(a: Unit, b: Unit) -> bool: return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	for i: int in units.size():
		if units[i].visual is UnitVisual:
			(units[i].visual as UnitVisual).set_animation_lod(0 if i < 30 else (1 if i < 100 else 2))


func _spawn_duels(count: int) -> void:
	var rows := ceili(float(count) / columns)
	for i: int in count:
		var column := i % columns
		var row := i / columns
		var offset := Vector3((float(column) - float(columns - 1) * 0.5) * spacing.x, 0.0, (float(row) - float(rows - 1) * 0.5) * spacing.y)
		var pair := {"units": [], "controllers": [], "at": [], "dead_ticks": 0, "round": 0}
		for side: int in 2:
			var controller := DuelAIController.new()
			var level: String = ["hard", "normal"][(side + i) % 2]
			controller.difficulty = load("res://game/data/ai/duel_ai_%s.tres" % level) as DuelAIDifficulty
			controller.rng_seed = rng_seed * 1000 + i * 2 + side
			var at := _ground(_centre + offset + Vector3(0.0, 0.0, gap if side == 0 else -gap))
			var stats := UnitStats.new()
			stats.max_health = 100.0
			var unit := UnitSpawner.spawn(_view, at, 0.0 if side == 0 else PI, 10 + i * 2 + side, side, controller, 0, true, stats)
			pair["units"].append(unit)
			pair["controllers"].append(controller)
			pair["at"].append(at)
		for side: int in 2:
			(pair["controllers"][side] as DuelAIController).set_target(pair["units"][1 - side])
		_pairs.append(pair)


## The point of the terrain under `at` (x, z), a few centimetres up so the unit lands on it.
func _ground(at: Vector3) -> Vector3:
	var height: float = _terrain.data.get_height(Vector3(at.x, 0.0, at.z)) if _terrain != null else 0.0
	if is_nan(height):
		push_warning("fight bench: no terrain under %s (hole or outside the regions), unit placed at y = 0" % at)
		height = 0.0
	return Vector3(at.x, height + 0.05, at.z)


func _fighting_pairs() -> int:
	var alive: int = 0
	for pair: Dictionary in _pairs:
		var units: Array = pair["units"]
		if not ((units[0] as Unit).is_dead or (units[1] as Unit).is_dead):
			alive += 1
	return alive


func _place_film_camera() -> void:
	var from := _centre + Vector3(sin(_film_angle) * film_radius, film_height, cos(_film_angle) * film_radius)
	_camera.look_at_from_position(from, _centre + Vector3(0.0, 1.0, 0.0))


## Mean and 95th percentile.
func _stats(values: PackedFloat32Array) -> Vector2:
	var sorted := values.duplicate()
	sorted.sort()
	var total: float = 0.0
	for v: float in sorted:
		total += v
	return Vector2(total / sorted.size(), sorted[int(sorted.size() * 0.95) - 1])


func _arg(flag: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback
