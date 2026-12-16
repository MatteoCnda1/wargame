extends Node3D
## Studio that sets the current mannequin beside a body glb that lives OUTSIDE the project (BODY_GLB, absolute path), at the same
## scale, in orthographic front, side and three-quarter views, with a ruler (a mark every 0.25 m, a red one at 1.72 m).
## Dev tool, run through tools/render_offscreen.sh (never on the developer's screen), under the GPU lock:
##   BODY_GLB=/abs/body.glb flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tools/preview/body_stage.tscn <dir> 25 30
##   python3 -I tools/preview/make_sheet.py <dir> <out.jpg> --views 3 --cols 3
## The glb is read at run time (GLTFDocument), so nothing is imported and nothing enters the repository.
## Prints the bounding box and the bone count of each body: that is the measurement, the pictures are for the eye.

const MANNEQUIN: PackedScene = preload("res://assets/models/characters/mannequin/mannequin.glb")
const HOLD: int = 6
const WARMUP: int = 6
const SPACING: float = 0.45
const VIEWS: Array[Dictionary] = [
	{"yaw": 0.0, "pitch": 0.0},
	{"yaw": 90.0, "pitch": 0.0},
	{"yaw": 35.0, "pitch": 8.0},
]

var _camera: Camera3D
var _frame: int = 0


func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.40, 0.41, 0.43)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.64, 0.68)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, -30, 0)
	key.light_energy = 1.6
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, 140, 0)
	fill.light_energy = 0.6
	add_child(fill)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(20, 20)
	floor_mesh.mesh = plane
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.33, 0.325, 0.32)
	floor_mesh.material_override = floor_material
	add_child(floor_mesh)

	var mannequin: Node3D = MANNEQUIN.instantiate()
	mannequin.position.x = -SPACING
	add_child(mannequin)
	_report("mannequin", mannequin)
	var path: String = OS.get_environment("BODY_GLB")
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) == OK:
		var body: Node3D = document.generate_scene(state) as Node3D
		body.position.x = SPACING
		add_child(body)
		_report("body", body)
	else:
		push_error("cannot read BODY_GLB '%s'" % path)
	_add_ruler()
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 2.1
	_camera.far = 40.0
	add_child(_camera)
	_camera.make_current()
	_apply_view(0)


func _process(_delta: float) -> void:
	_frame += 1
	var index: int = (_frame - WARMUP) / HOLD
	if _frame >= WARMUP and index < VIEWS.size():
		_apply_view(index)


func _apply_view(index: int) -> void:
	var view: Dictionary = VIEWS[index]
	var target := Vector3(0.0, 0.9, 0.0)
	var basis := Basis.from_euler(Vector3(deg_to_rad(-float(view["pitch"])), deg_to_rad(float(view["yaw"])), 0.0))
	_camera.global_transform = Transform3D(basis, target + basis * Vector3(0.0, 0.0, 6.0))


func _report(label: String, root: Node3D) -> void:
	var box := AABB()
	var first := true
	var bones: int = 0
	for node in root.find_children("*", "", true, false):
		if node is MeshInstance3D:
			var instance := node as MeshInstance3D
			var world_box: AABB = instance.global_transform * instance.get_aabb()
			box = world_box if first else box.merge(world_box)
			first = false
		elif node is Skeleton3D:
			bones += (node as Skeleton3D).get_bone_count()
	print("BODY_STAGE %s: height %.3f m, width %.3f m, depth %.3f m, y min %.3f, bones %d" % [label, box.size.y, box.size.x, box.size.z, box.position.y, bones])


## A thin vertical bar between the two bodies, a tick every 0.25 m, the 1.72 m tick (the project average) in red.
func _add_ruler() -> void:
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	white.albedo_color = Color(0.95, 0.95, 0.95)
	var red := StandardMaterial3D.new()
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red.albedo_color = Color(0.9, 0.1, 0.1)
	var bar := MeshInstance3D.new()
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(0.004, 1.72, 0.004)
	bar.mesh = bar_mesh
	bar.material_override = white
	bar.position = Vector3(0.0, 0.86, 0.0)
	add_child(bar)
	for i in 8:
		var tick := MeshInstance3D.new()
		var tick_mesh := BoxMesh.new()
		tick_mesh.size = Vector3(0.14, 0.006, 0.006)
		tick.mesh = tick_mesh
		tick.material_override = white
		tick.position = Vector3(0.0, 0.25 * float(i), 0.0)
		add_child(tick)
	var top := MeshInstance3D.new()
	var top_mesh := BoxMesh.new()
	top_mesh.size = Vector3(0.5, 0.008, 0.008)
	top.mesh = top_mesh
	top.material_override = red
	top.position = Vector3(0.0, 1.72, 0.0)
	add_child(top)
