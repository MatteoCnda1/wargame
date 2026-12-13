extends SceneTree
## How much of the first person screen each shield covers, at rest and in parry, and where the sword
## and its hand are. Runs headless: the shield face (an ellipse of the ShieldData width and height) is
## projected through the real first person camera onto a 16:9 screen (the keep-height vertical field
## of view of the camera) and clipped to the screen.
##   godot --headless --path . --script res://tools/measure_shield_screen.gd
## Optional arguments after `--`: `--aspect 1.7778`, `--fov 85`, `--view res://game/data/visual/first_person_view_edge.tres`
## (the FirstPersonView to measure; the default one when absent).

const SHIELD_DIR: String = "res://game/data/combat/"
const SEGMENTS: int = 96

var _cover := ScreenCover.new()
var _aspect: float = 16.0 / 9.0
var _fov_override: float = 0.0
var _view_path: String = ""


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for i: int in args.size() - 1:
		if args[i] == "--aspect":
			_aspect = float(args[i + 1])
		elif args[i] == "--fov":
			_fov_override = float(args[i + 1])
		elif args[i] == "--view":
			_view_path = args[i + 1]
	_cover = ScreenCover.new(_aspect)
	_run()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100.0, 1.0, 100.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	world.add_child(floor_body)
	await physics_frame
	var shields: Array[ShieldData] = []
	for file: String in DirAccess.get_files_at(SHIELD_DIR):
		if file.ends_with(".tres"):
			var resource := load(SHIELD_DIR + file)
			if resource is ShieldData:
				shields.append(resource as ShieldData)
	print("camera: vertical fov %s, aspect %.3f" % [_fov_override if _fov_override > 0.0 else (load("res://game/data/camera/unit_camera.tres") as UnitCameraSettings).first_person_fov, _aspect])
	print("%-16s %6s x %-6s | %-10s | %-10s | sword tip (x, y)  | hand (x, y)" % ["shield", "width", "height", "rest", "parry"])
	var failures: int = 0
	var id: int = 0
	for data: ShieldData in shields:
		id += 1
		var unit: Unit = UnitSpawner.UNIT_SCENE.instantiate()
		unit.unit_id = id
		unit.position = Vector3(float(id) * 10.0, 0.0, 0.0)
		(unit.get_node("Equipment") as UnitEquipment).shield = data
		var script := ScriptedController.new().look(0, 0.0, 0.0).block(80, true).block(200, false)
		world.add_child(unit)
		if _view_path != "":
			(unit.visual as UnitVisual).first_person_view = load(_view_path) as FirstPersonView
		unit.set_controller(script)
		var rig := UnitCameraRig.new()
		rig.target = unit
		rig.mode = UnitCameraRig.Mode.FIRST_PERSON
		world.add_child(rig)
		if _fov_override > 0.0:
			rig.settings = rig.settings.duplicate()
			rig.settings.first_person_fov = _fov_override
		var rest := {}
		var parry := {}
		for tick: int in 150:
			await physics_frame
			if tick == 60:
				rest = _measure(unit, rig, data)
			if tick == 140:
				parry = _measure(unit, rig, data)
		print("%-16s %6.2f x %-6.2f | %9.1f%% | %9.1f%% | (%5.2f, %5.2f) / (%5.2f, %5.2f) | (%5.2f, %5.2f)" % [data.display_name, data.width, data.height,
				rest["fraction"] * 100.0, parry["fraction"] * 100.0, rest["tip"].x, rest["tip"].y, parry["tip"].x, parry["tip"].y, rest["hand"].x, rest["hand"].y])
		print("    shield centre at rest (%.2f, %.2f), in parry (%.2f, %.2f); top edge of the face: rest y %.2f, parry y %.2f   [screen: x -1 left .. 1 right, y -1 bottom .. 1 top; the eye line is y 0]" % [rest["centre"].x, rest["centre"].y, parry["centre"].x, parry["centre"].y, rest["top"], parry["top"]])
		rig.free()
		unit.free()
	quit(failures)


## Screen fraction of the shield face, plus the screen position of the sword tip and of the hand.
func _measure(unit: Unit, rig: UnitCameraRig, data: ShieldData) -> Dictionary:
	rig._process(0.0)
	var camera: Camera3D = rig.camera
	var visual := unit.visual as UnitVisual
	var shield_node: Node3D = visual.get_socket(&"shield_l").get_child(0) as Node3D
	var face: Transform3D = shield_node.global_transform
	var polygon: Array[Vector3] = []
	for i: int in SEGMENTS:
		var angle: float = TAU * float(i) / float(SEGMENTS)
		polygon.append(face * Vector3(cos(angle) * 0.5, sin(angle) * 0.5, 0.0))
	var fraction: float = _cover.fraction(polygon, camera)
	var top := -9.0
	for corner: Vector2 in _cover.project(polygon, camera):
		top = maxf(top, corner.y)
	var centre := Vector2.ZERO
	var projected: Array[Vector2] = _cover.project([face.origin], camera)
	if not projected.is_empty():
		centre = projected[0]
	var tip: Array[Vector2] = _cover.project([unit.weapon_trace_points()[1].global_position], camera)
	var hand: Array[Vector2] = _cover.project([visual.get_skeleton().global_transform * visual.get_skeleton().get_bone_global_pose(visual.get_skeleton().find_bone("RightHand")).origin], camera)
	return {"fraction": fraction, "top": top, "centre": centre, "tip": tip[0] if not tip.is_empty() else Vector2(9.0, 9.0), "hand": hand[0] if not hand.is_empty() else Vector2(9.0, 9.0)}
