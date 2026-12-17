class_name DemoStage
extends Node3D
## Shared base of the review videos: sky, sun, a grid floor, a caption, one camera, and helpers to
## spawn mannequins (real `Unit`s with the default UnitVisual) and to add a ramp or a wall.
## Film a scene with:
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/<scene>.tscn <dir> <frames> 30

var camera: Camera3D
var _caption: Label
var _tick: int = 0


func _ready() -> void:
	CombatResolver.new_game() # a demo is a new game: the global tick starts again from zero
	_build_environment()
	camera = Camera3D.new()
	camera.fov = 55.0
	camera.far = 600.0
	add_child(camera)
	camera.current = true
	var layer := CanvasLayer.new()
	add_child(layer)
	_caption = Label.new()
	_caption.position = Vector2(24.0, 18.0)
	_caption.add_theme_font_size_override("font_size", 34)
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_caption.add_theme_constant_override("outline_size", 8)
	layer.add_child(_caption)


func _physics_process(_delta: float) -> void:
	_tick += 1


func tick() -> int:
	return _tick


func caption(text: String) -> void:
	if _caption != null and _caption.text != text:
		_caption.text = text


func _build_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.38, 0.55, 0.8)
	sky_material.sky_horizon_color = Color(0.72, 0.78, 0.84)
	sky_material.ground_horizon_color = Color(0.72, 0.78, 0.84)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.7, 0.75, 0.85)
	environment.ambient_light_energy = 0.6
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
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
	box.size = Vector3(400.0, 1.0, 400.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	floor_body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400.0, 400.0)
	var material := ShaderMaterial.new()
	material.shader = load("res://tests/duel/grid_floor.gdshader") as Shader
	plane.material = material
	mesh.mesh = plane
	floor_body.add_child(mesh)
	add_child(floor_body)


## A mannequin with the default visual, ticking by itself.
func spawn(at: Vector3, yaw: float, unit_id: int, army_id: int = 0, controller: UnitController = null, health: float = 100.0, base_stats: UnitStats = null) -> Unit:
	var stats: UnitStats = base_stats.duplicate() as UnitStats if base_stats != null else UnitStats.new()
	stats.max_health = health
	var unit := UnitSpawner.spawn(self, at, yaw, unit_id, army_id, controller, 0, true, stats)
	return unit


## The yaw that makes a unit at `from` face `to`.
static func yaw_towards(from: Vector3, to: Vector3) -> float:
	return atan2(-(to.x - from.x), -(to.z - from.z))


func look_camera(from: Vector3, at: Vector3) -> void:
	camera.global_position = from
	camera.look_at(at, Vector3.UP)


## A box obstacle on the world layer.
func add_box(center: Vector3, size: Vector3, rotation_degrees_value: Vector3 = Vector3.ZERO, color: Color = Color(0.55, 0.5, 0.42)) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	box_mesh.material = material
	mesh.mesh = box_mesh
	body.add_child(mesh)
	add_child(body)
	body.position = center
	body.rotation_degrees = rotation_degrees_value
	return body
