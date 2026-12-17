extends Node3D
## GPU and draw cost of the weapons in hand: 150 standing soldiers (rondaches and ecus half and half), measured in the engine
## (frame GPU time, draw calls, objects and triangles of the frame) with four kinds of equipment: `models_no_shadow` is `models` with no shadow cast by the weapons; `none` (no sword, no shield drawn: the
## cost of the bodies), `grey` (the greybox sword and disc the game had before `weapons-in-hand`) and `models` (the modelled sword and shields,
## three levels of detail each). Three viewpoints: the line seen from low and near (the 30 nearest soldiers at LOD 0 of the weapons), from the
## height of a commander, and from the sky. Each is measured over `FRAMES` drawn frames after a settling pause.
## The scene renders in a SubViewport at the bench resolution while the window stays tiny, as in fight_bench.gd.
##   RESOLUTION=320x180 flock /tmp/wargame-gpu.lock tools/render_offscreen.sh run res://tests/bench/weapons_gpu_bench.tscn 100000
const COLUMNS: int = 15
const ROWS: int = 10
const SPACING: Vector2 = Vector2(2.2, 3.0)
const SETTLE_FRAMES: int = 40
const FRAMES: int = 120
const SIZE := Vector2i(1920, 1080)
const KINDS: Array[String] = ["none", "grey", "models", "models_no_shadow"]
## Camera position then target, relative to the middle of the formation.
const VIEWPOINTS: Array[Vector3] = [Vector3(0, 1.7, 14), Vector3(0, 0.9, -4), Vector3(0, 12, 30), Vector3(0, 0.5, -8), Vector3(0, 70, 40), Vector3(0, 0, -6)]

var _view := SubViewport.new()
var _camera := Camera3D.new()
var _units: Array[Unit] = []


func _ready() -> void:
	CombatResolver.new_game()
	_view.size = SIZE
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	add_child(_view)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	sun.shadow_enabled = true
	_view.add_child(sun)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.6, 0.7, 0.85)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.7, 0.75, 0.85)
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	_view.add_child(world_environment)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 1.0, 400.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	floor_body.add_child(shape)
	_view.add_child(floor_body)
	_camera.far = 600.0
	_view.add_child(_camera)
	_camera.make_current()
	_run.call_deferred()


func _build(kind: String) -> void:
	for unit: Unit in _units:
		unit.queue_free()
	_units.clear()
	await get_tree().process_frame
	var heater := load("res://game/data/units/infantry_scutcheon_stats.tres") as UnitStats
	var round_stats := load("res://game/data/units/infantry_stats.tres") as UnitStats
	var index: int = 0
	for row: int in ROWS:
		for column: int in COLUMNS:
			var stats := (heater if (row + column) % 2 == 0 else round_stats).duplicate() as UnitStats
			stats.max_health = 1.0e9
			if kind == "grey":
				stats.shield = Phase2Fixture.grey_shield_data()
			var at := Vector3((float(column) - float(COLUMNS - 1) * 0.5) * SPACING.x, 0.0, (float(row) - float(ROWS - 1) * 0.5) * SPACING.y)
			var unit := UnitSpawner.spawn(_view, at, 0.0, 1000 + index, index % 2, null, 0, true, stats)
			var visual := unit.visual as UnitVisual
			if kind == "grey":
				visual._use_sword(&"") # the greybox sword of the phase 2
			elif kind == "models_no_shadow":
				for piece: Node in visual._sword.find_children("*", "MeshInstance3D", true, false) + visual._shield_node.find_children("*", "MeshInstance3D", true, false):
					(piece as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif kind == "none":
				visual._sword.visible = false
				visual._shield_node.visible = false
			_units.append(unit)
			index += 1
	await get_tree().process_frame


func _run() -> void:
	var viewport := _view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	print("BENCH adapter %s, %s, 150 soldiers" % [RenderingServer.get_video_adapter_name(), _view.size])
	for pass_number: int in int(OS.get_environment("BENCH_PASSES")) if OS.get_environment("BENCH_PASSES") != "" else 2: # the second pass repeats the kinds in the other order: the first frames of a run are not the others
		var kinds: Array[String] = KINDS.duplicate()
		if pass_number == 1:
			kinds.reverse()
		for kind: String in kinds:
			await _build(kind)
			for k: int in VIEWPOINTS.size() / 2:
				_camera.look_at_from_position(VIEWPOINTS[k * 2], VIEWPOINTS[k * 2 + 1])
				for i: int in SETTLE_FRAMES:
					await RenderingServer.frame_post_draw
				var gpu := PackedFloat32Array()
				var cpu := PackedFloat32Array()
				var draws: int = 0
				var objects: int = 0
				var primitives: int = 0
				for i: int in FRAMES:
					await RenderingServer.frame_post_draw
					gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
					cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu())
					draws = maxi(draws, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
					objects = maxi(objects, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)))
					primitives = maxi(primitives, int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)))
				print("BENCH pass %d %-6s view %d: gpu avg %.3f ms p95 %.3f | render cpu avg %.3f ms | draw calls %d | objects %d | triangles %d" % [
					pass_number, kind, k, _mean(gpu), _p95(gpu), _mean(cpu), draws, objects, primitives])
	get_tree().quit()


func _mean(values: PackedFloat32Array) -> float:
	var total: float = 0.0
	for v: float in values:
		total += v
	return total / maxf(float(values.size()), 1.0)


func _p95(values: PackedFloat32Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[maxi(int(float(sorted.size()) * 0.95) - 1, 0)]
