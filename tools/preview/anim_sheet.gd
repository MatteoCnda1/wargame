extends Node3D
## Contact sheet of animation clips: each row is one clip sampled at 6 times.
## Dev tool, run through tools/render_offscreen.sh (never on the user's screen):
##   tools/render_offscreen.sh run res://tools/preview/anim_sheet.tscn 8 -- --clips u1:Walk,u2:Sword_Block --out /tmp/x --yaw 35
## The raw sources (u1/u2) are not in Git: run tools/fetch_animation_assets.py first, then import (docs/ASSET_PIPELINE.md section 4).
## Clip names are "<source>:<clip>" with source u1/u2 (raw sources) or "v1" (the built library).

const MANNEQUIN: PackedScene = preload("res://assets/models/characters/mannequin/mannequin.glb")
const SOURCES: Dictionary = {
	"u1": "res://assets/animations/source/ual1.glb",
	"u2": "res://assets/animations/source/ual2.glb",
}
const COLS: int = 7

var _clips: Array[String] = []
var _out: String = ""
var _yaw: float = 35.0
var _cols: int = COLS
## Last sampled time (seconds); the clip's own end by default. The sheet then spans 0 .. _end.
var _end: float = -1.0
var _spacing: float = 1.3


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		match args[i]:
			"--clips": _clips.assign(args[i + 1].split(","))
			"--out": _out = args[i + 1]
			"--yaw": _yaw = float(args[i + 1])
			"--cols": _cols = int(args[i + 1])
			"--end": _end = float(args[i + 1])
			"--spacing": _spacing = float(args[i + 1])
		i += 2
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.62, 0.7)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	add_child(sun)
	var rows: int = _clips.size()
	var spacing: float = _spacing
	for r in rows:
		var parts: PackedStringArray = _clips[r].split(":")
		var anim: Animation = _load_clip(parts[0], parts[1])
		for c in _cols:
			var inst: Node3D = MANNEQUIN.instantiate()
			add_child(inst)
			inst.position = Vector3((c - (_cols - 1) * 0.5) * spacing, -r * 2.2, 0)
			inst.rotation_degrees.y = _yaw
			var slab := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(spacing - 0.05, 0.04, 2.6)
			slab.mesh = box
			slab.position = inst.position + Vector3(0.0, -0.02, 0.0)
			add_child(slab)
			if anim == null:
				continue
			var ap := AnimationPlayer.new()
			inst.add_child(ap)
			ap.root_node = ap.get_path_to(inst)
			var lib := AnimationLibrary.new()
			lib.add_animation("c", anim)
			ap.add_animation_library("", lib)
			ap.play("c")
			var span: float = anim.length if _end < 0.0 else minf(_end, anim.length)
			ap.seek(span * float(c) / float(maxi(_cols - 1, 1)), true)
			ap.pause()
	var cam := Camera3D.new()
	add_child(cam)
	var width: float = _cols * spacing
	cam.position = Vector3(0, -(rows - 1) * 1.1 + 0.9, maxf(float(rows) * 2.2 / 0.728 * 1.1, width * 0.9))
	cam.fov = 40.0
	cam.size = 1.0
	for r in rows:
		var label := Label3D.new()
		label.text = _clips[r]
		label.position = Vector3(-(_cols * spacing) * 0.5 - 0.2, -r * 2.2 + 1.9, 0)
		label.pixel_size = 0.006
		label.modulate = Color.BLACK
		label.no_depth_test = true
		add_child(label)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	if _out != "":
		DirAccess.make_dir_recursive_absolute(_out)
		get_viewport().get_texture().get_image().save_png(_out + "/sheet.png")
		print("saved ", _out)
	get_tree().quit()


func _load_clip(source: String, clip: String) -> Animation:
	if source == "v1":
		var lib: AnimationLibrary = load("res://assets/animations/humanoid_v1.res")
		return lib.get_animation(clip)
	var scn: Node = (load(SOURCES[source]) as PackedScene).instantiate()
	var ap: AnimationPlayer = scn.find_children("*", "AnimationPlayer", true, false)[0]
	var name: String = clip
	if not ap.has_animation(name):
		push_error("no clip %s in %s: %s" % [clip, source, ap.get_animation_list()])
		return null
	var a: Animation = ap.get_animation(name).duplicate()
	scn.free()
	return a
