extends Node3D
## Three mannequins die in front of the camera (standing, hit from the side, running): where the
## sword and the shield end up. Written only with what both the old and the new UnitVisual offer
## (FakeUnit, died signal), to film the same scene before and after the fix of the floating weapons.
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/visual/gear_fall_demo.tscn <dir> 330 30

const VISUAL_SCENE: PackedScene = preload("res://game/units/visual/unit_visual.tscn")
const DEATH_TICK: int = 70

var _units: Array[FakeUnit] = []
var _directions: Array[Vector3] = [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-0.3, 0, -1)]
var _tick: int = 0
var _camera: Camera3D
var _caption: Label


func _ready() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.62, 0.72, 0.85)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.78, 0.85)
	environment.ambient_light_energy = 0.7
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60.0, 1.0, 60.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	floor_body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.45, 0.5, 0.42)
	plane.material = material
	mesh.mesh = plane
	floor_body.add_child(mesh)
	add_child(floor_body)
	for i: int in 3:
		var unit := FakeUnit.new()
		unit.unit_id = i + 1
		unit.stats = FakeStats.new()
		unit.equipment = FakeEquipment.new()
		add_child(unit)
		unit.position = Vector3(float(i - 1) * 3.0, 0.02, 0.0)
		var visual: UnitVisual = VISUAL_SCENE.instantiate()
		visual.name = "Visual"
		unit.add_child(visual)
		visual.bind_unit(unit)
		_units.append(unit)
	_units[2].velocity = Vector3(0.0, 0.0, -3.0)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	add_child(_camera)
	_camera.current = true
	_camera.position = Vector3(0.0, 2.2, 7.5)
	_camera.look_at(Vector3(0.0, 0.5, -1.5), Vector3.UP)
	var layer := CanvasLayer.new()
	add_child(layer)
	_caption = Label.new()
	_caption.position = Vector2(24.0, 18.0)
	_caption.add_theme_font_size_override("font_size", 34)
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_caption.add_theme_constant_override("outline_size", 8)
	var args := OS.get_cmdline_user_args()
	if args.has("--label") and args.find("--label") + 1 < args.size():
		_caption.text = args[args.find("--label") + 1]
	layer.add_child(_caption)


func _physics_process(_delta: float) -> void:
	_tick += 1
	if _tick == DEATH_TICK - 30:
		_units[2].velocity = Vector3(0.0, 0.0, -3.0)
	if _tick == DEATH_TICK + 20:
		_units[2].velocity = Vector3.ZERO
	if _tick == DEATH_TICK:
		for i: int in 3:
			_units[i].set_combat_state(FakeUnit.CombatState.DEAD)
			_units[i].died.emit(FakeHitInfo.make(_directions[i]))
