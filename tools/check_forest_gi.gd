extends Node3D
## Guard for the forest floor lighting in the high preset. foliage.gdshader keeps
## the crowns out of the SDFGI voxelization by recognizing that pass; if a Godot
## update changes the pass, the forest floor turns black again, silently.
##
## Captures one forest view after a teleport and again after walking 250 m to
## it (SDFGI then only revoxelizes slices of its cascades), and fails when the
## walked view is much darker than the teleported one or than a floor value.
## Run offscreen, GPU locked:
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh run res://tools/check_forest_gi.tscn 100000 -- --graphics high [--out <dir>]
## Prints "FOREST GI CHECK: PASS" or "FOREST GI CHECK: FAIL" and exits 0 or 1.

## West forest, eye height, looking along the floor (battle_01_vegetation_tour view 6).
const VIEW_POSITION := Vector3(-412.0, 1.7, 22.0)
const VIEW_DIRECTION := Vector3(0.0, -0.9, -15.0)
## Walk to the view along +x, in steps small enough for SDFGI's partial updates.
const WALK_DISTANCE := 250.0
const WALK_STEP := 0.4
## Mean luminance (0-255) of the view: about 27 when the fix works, 14 when the
## crowns are voxelized again, 31 in the low preset.
const MIN_LUMINANCE := 20.0
const MIN_WALKED_RATIO := 0.85

var _camera := Camera3D.new()


func _ready() -> void:
	add_child((load("res://maps/battle_01/battle_01.tscn") as PackedScene).instantiate())
	_camera.far = 3000.0
	add_child(_camera)
	_camera.make_current()
	for f in 3:
		await get_tree().physics_frame
	var out := _arg("--out", "")
	_place(VIEW_POSITION)
	var teleported := await _luminance(out, "teleported.png", 60)
	_place(VIEW_POSITION + Vector3.RIGHT * WALK_DISTANCE)
	for f in 30:
		await get_tree().process_frame
	var steps := int(WALK_DISTANCE / WALK_STEP)
	for i in steps:
		_place(VIEW_POSITION + Vector3.RIGHT * (WALK_DISTANCE - WALK_STEP * float(i + 1)))
		await get_tree().process_frame
	_place(VIEW_POSITION)
	var walked := await _luminance(out, "walked.png", 90)
	var ok := walked >= MIN_LUMINANCE and walked >= teleported * MIN_WALKED_RATIO
	print("forest luminance: teleported %.1f, walked %.1f (minimum %.1f, ratio %.2f)" % [
		teleported, walked, MIN_LUMINANCE, MIN_WALKED_RATIO])
	print("FOREST GI CHECK: %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)


## Camera at `p` above the ground (y is the height over the terrain).
func _place(p: Vector3) -> void:
	var query := PhysicsRayQueryParameters3D.create(Vector3(p.x, 2000.0, p.z), Vector3(p.x, -500.0, p.z), 1)
	var hit := _camera.get_world_3d().direct_space_state.intersect_ray(query)
	var ground := (hit.position as Vector3).y if not hit.is_empty() else 0.0
	var at := Vector3(p.x, ground + p.y, p.z)
	_camera.look_at_from_position(at, at + VIEW_DIRECTION)


## Mean luminance of the frame after `settle` frames, saved under `out` if set.
func _luminance(out: String, file: String, settle: int) -> float:
	for f in settle:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
		image.save_png(out.path_join(file))
	image.resize(160, 90, Image.INTERPOLATE_BILINEAR)
	var total := 0.0
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			total += (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) * 255.0
	return total / float(image.get_width() * image.get_height())


func _arg(flag: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback
