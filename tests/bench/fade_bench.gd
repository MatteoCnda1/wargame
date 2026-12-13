extends Node3D
## GPU cost of the proximity fade (pixel dither on every material) with 150 mannequins in view:
## the same frames are measured with the fade on (the tuning's numbers) and off (the source materials).
## The map renders in a SubViewport and the window stays tiny, as in view_bench.gd (the copy to the
## virtual display costs nothing, the GPU runs at its real clocks).
##   RESOLUTION=320x180 tools/render_offscreen.sh run res://tests/bench/fade_bench.tscn 100000 -- [--size 1920x1080]
## Prints one BENCH line per (view, fade) and the difference.

const COLUMNS := 15
const COUNT := 150
@export var settle_frames := 30
@export var measure_frames := 60
@export var warmup_frames := 300
@export var rounds := 14

var _view := SubViewport.new()
var _camera := Camera3D.new()
var _units: Array[Unit] = []


func _ready() -> void:
	var size := _arg("--size", "1920x1080").split("x")
	_view.size = Vector2i(int(size[0]), int(size[1]))
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	add_child(_view)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.shadow_enabled = true
	_view.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
	ground.mesh = plane
	_view.add_child(ground)
	for i in COUNT:
		var position := Vector3((i % COLUMNS) * 2.0 - 14.0, 0.0, (i / COLUMNS) * 2.0 - 10.0)
		_units.append(UnitSpawner.spawn(_view, position, 0.0, i + 1, i % 2))
	_camera.far = 500.0
	_view.add_child(_camera)
	_camera.make_current()
	var viewport := _view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	print("BENCH adapter %s, %s, %d units" % [RenderingServer.get_video_adapter_name(), _view.size, COUNT])
	# A far view of the whole crowd, a mid view, a close view where the bodies fill the screen.
	var views: Array = [
		["far (whole crowd)", Vector3(0, 28, 28), Vector3(0, 0, 0)],
		["mid", Vector3(0, 6, 10), Vector3(0, 1, 0)],
		["close (bodies fill the screen)", Vector3(0, 2.0, -12), Vector3(0, 1.0, -8)],
	]
	for view: Array in views:
		_camera.look_at_from_position(view[1], view[2])
		var results: Dictionary = {true: [], false: []}
		# Warm the GPU up first (a half idle GPU runs at low clocks and inflates the first numbers).
		for f in warmup_frames:
			await get_tree().process_frame
		for round in rounds:
			for fade_on: bool in [true, false]:
				_set_fade(fade_on)
				for f in settle_frames:
					await get_tree().process_frame
				var gpu := PackedFloat32Array()
				for f in measure_frames:
					await RenderingServer.frame_post_draw
					gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
				results[fade_on].append(_stats(gpu).x)
		var on_med := _median(results[true])
		var off_med := _median(results[false])
		var on_min: float = results[true].min()
		var off_min: float = results[false].min()
		print("BENCH %s: gpu over %d rounds | median: on %.3f off %.3f cost %.3f ms (%.1f %%) | best: on %.3f off %.3f cost %.3f ms (%.1f %%) | on %s off %s" % [
			view[0], rounds, on_med, off_med, on_med - off_med, (on_med / off_med - 1.0) * 100.0,
			on_min, off_min, on_min - off_min, (on_min / off_min - 1.0) * 100.0,
			_fmt(results[true]), _fmt(results[false])])
	get_tree().quit()


## On: the tuning's distances on every unit. Off: the source materials.
func _set_fade(on: bool) -> void:
	for unit: Unit in _units:
		if on:
			ProximityFade.apply(unit, 0.25, 0.6)
		else:
			ProximityFade.apply(unit, 0.0, 0.0)


func _median(values: Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


func _fmt(values: Array) -> String:
	return ",".join(values.map(func(v: float) -> String: return "%.2f" % v))


func _stats(values: PackedFloat32Array) -> Vector2:
	var sorted := values.duplicate()
	sorted.sort()
	var total := 0.0
	for v in sorted:
		total += v
	return Vector2(total / sorted.size(), sorted[int(sorted.size() * 0.95) - 1])


func _arg(flag: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback
