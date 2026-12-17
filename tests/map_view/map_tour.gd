extends Node3D
## Visits a list of viewpoints on a map and saves one screenshot per viewpoint, then quits.
## Run offscreen: tools/render_offscreen.sh run <tour.tscn> 5000 -- --out <dir> [--only 3,7]

@export var map_scene: PackedScene
## Pairs of points: camera position, then the point it looks at.
@export var viewpoints := PackedVector3Array()
## When set, the Y of every point is a height above the ground (found with a ray on
## the terrain collision) instead of an absolute altitude: close views stay at eye
## level whatever the relief.
@export var ground_relative := false
## When set, the aimed points (the second of each pair) are absolute altitudes
## even if `ground_relative` is: a point inside a hill has the hill surface, not
## its own floor, under it.
@export var aim_absolute := false
## Frames to wait at each viewpoint so terrain LODs and shadows settle.
@export var settle_frames := 45
## Optional file names, one per viewpoint (view_NN when empty).
@export var names := PackedStringArray()

var _camera := Camera3D.new()


func _ready() -> void:
	var map := map_scene.instantiate()
	add_child(map)
	_prepare(map)
	_camera.far = 3000.0
	add_child(_camera)
	_camera.make_current()
	if ground_relative:
		# The terrain collision is created in the physics server on the first frames.
		for f in 3:
			await get_tree().physics_frame
	var out_dir := _arg("--out", "user://tour")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var only := _arg("--only", "")
	for k in viewpoints.size() / 2:
		if not only.is_empty() and not (str(k) in only.split(",")):
			continue
		_camera.look_at_from_position(_resolve(viewpoints[k * 2]), viewpoints[k * 2 + 1] if aim_absolute else _resolve(viewpoints[k * 2 + 1]))
		for f in settle_frames:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var path := out_dir.path_join(names[k] + ".png" if k < names.size() else "view_%02d.png" % k)
		var image := get_viewport().get_texture().get_image()
		_on_view(k, image)
		image.save_png(path)
		print("saved ", path)
	_on_done()


## For tours that look at each picture: called with the image of view `index`
## before it is saved.
func _on_view(_index: int, _image: Image) -> void:
	pass


## Called after the last view; quits by default.
func _on_done() -> void:
	get_tree().quit()


## For tours that work out their viewpoints from the map: called once the map
## is in the tree, before the first viewpoint.
func _prepare(_map: Node) -> void:
	pass


## `point` with its Y turned into an altitude when `ground_relative` is set.
func _resolve(point: Vector3) -> Vector3:
	if not ground_relative:
		return point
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
