extends Node3D
## Visits a list of viewpoints on a map and saves one screenshot per viewpoint, then quits.
## Run offscreen: tools/render_offscreen.sh run <tour.tscn> 5000 -- --out <dir> [--only 3,7]

@export var map_scene: PackedScene
## Pairs of points: camera position, then the point it looks at.
@export var viewpoints := PackedVector3Array()
## Frames to wait at each viewpoint so terrain LODs and shadows settle.
@export var settle_frames := 45

var _camera := Camera3D.new()


func _ready() -> void:
	add_child(map_scene.instantiate())
	_camera.far = 3000.0
	add_child(_camera)
	_camera.make_current()
	var out_dir := _arg("--out", "user://tour")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var only := _arg("--only", "")
	for k in viewpoints.size() / 2:
		if not only.is_empty() and not (str(k) in only.split(",")):
			continue
		_camera.look_at_from_position(viewpoints[k * 2], viewpoints[k * 2 + 1])
		for f in settle_frames:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var path := out_dir.path_join("view_%02d.png" % k)
		get_viewport().get_texture().get_image().save_png(path)
		print("saved ", path)
	get_tree().quit()


func _arg(flag: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback
