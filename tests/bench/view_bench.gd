extends Node3D
## Measures rendering cost in-engine at fixed viewpoints of a map, then quits.
## The map renders in a SubViewport at the bench resolution while the window
## stays tiny: the copy to the virtual display then costs nothing, the frame
## rate is not capped and the GPU runs at its real clocks (a capped, half idle
## GPU drops to low clocks and inflates the timings).
##   RESOLUTION=320x180 tools/render_offscreen.sh run <bench.tscn> 100000 -- [--size 1920x1080] [--only 0,3]
## Prints one BENCH line per viewpoint and a summary.

@export var map_scene: PackedScene
## Pairs of points: camera position, then the point it looks at.
@export var viewpoints := PackedVector3Array()
@export var settle_frames := 60
@export var measure_frames := 120

var _camera := Camera3D.new()
var _view := SubViewport.new()


func _ready() -> void:
	var size := _arg("--size", "1920x1080").split("x")
	_view.size = Vector2i(int(size[0]), int(size[1]))
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.own_world_3d = true
	add_child(_view)
	_view.add_child(map_scene.instantiate())
	_camera.far = 3000.0
	_view.add_child(_camera)
	_camera.make_current()
	var viewport := _view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	print("BENCH adapter %s, %s" % [RenderingServer.get_video_adapter_name(), _view.size])
	var only := _arg("--only", "")
	var worst_gpu := 0.0
	var sum_gpu := 0.0
	var count := 0
	for k in viewpoints.size() / 2:
		if not only.is_empty() and not (str(k) in only.split(",")):
			continue
		_camera.look_at_from_position(viewpoints[k * 2], viewpoints[k * 2 + 1])
		for f in settle_frames:
			await get_tree().process_frame
		var gpu := PackedFloat32Array()
		var cpu := PackedFloat32Array()
		var draws := 0
		var prims := 0
		for f in measure_frames:
			await RenderingServer.frame_post_draw
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu())
			draws = maxi(draws, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			prims = maxi(prims, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		var g := _stats(gpu)
		var c := _stats(cpu)
		print("BENCH view %02d: gpu avg %.2f ms p95 %.2f | render cpu avg %.2f ms p95 %.2f | draw calls %d | primitives %.2f M" % [
			k, g.x, g.y, c.x, c.y, draws, prims / 1.0e6])
		worst_gpu = maxf(worst_gpu, g.y)
		sum_gpu += g.x
		count += 1
	if count > 0:
		print("BENCH summary: mean gpu %.2f ms, worst p95 gpu %.2f ms over %d views" % [sum_gpu / count, worst_gpu, count])
	get_tree().quit()


## Mean and 95th percentile.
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
