extends Node3D
## The heavy overhead blow from the front against a raised shield (the guard covers the head, docs/TECH.md 5.10): three duels side by side,
## the target 0.8, 1.1 and 1.4 m from the attacker, at animation level 0, with what the
## simulation uses drawn on top: the hit volumes (capsules, green = head, yellow = trunk, orange = arms, blue = legs), the baked blade
## of the active blow (red segment guard-tip at each sub-step of the tick, fading trail), the solid shield (cyan disc) and every hit
## (white sphere on a body, cyan on a shield). A blade that hits on screen hits in the simulation, one that passes beside misses, at
## either level: the simulation does not read the animation (docs/TECH.md 5.10).
##   tools/render_offscreen.sh capture res://tests/visual/heavy_guard_demo.tscn <out_dir> 240 30

const TICK := 1.0 / 60.0

var _pairs: Array[Dictionary] = []
var _markers: Array[Dictionary] = []
var _trail: Array[Dictionary] = []
var _lines: MeshInstance3D
var _lines_mesh: ImmediateMesh = ImmediateMesh.new()


func _ready() -> void:
	Unit.report_setup_errors = false
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.18, 0.2, 0.24)
	env.environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	add_child(sun)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60.0, 1.0, 60.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	add_child(floor_body)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	floor_mesh.mesh = plane
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.32, 0.3, 0.26)
	floor_mesh.material_override = floor_material
	add_child(floor_mesh)
	var camera := Camera3D.new()
	camera.fov = 40.0
	camera.position = Vector3(0.0, 1.5, 11.0)
	add_child(camera)
	camera.look_at(Vector3(0.0, 1.05, 0.0))
	_lines = MeshInstance3D.new()
	_lines.mesh = _lines_mesh
	var line_material := StandardMaterial3D.new()
	line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_material.vertex_color_use_as_albedo = true
	line_material.no_depth_test = true
	_lines.material_override = line_material
	add_child(_lines)
	_make_pair(-4.2, 0, "0.8 m", 0.8)
	_make_pair(0.0, 0, "1.1 m", 1.1)
	_make_pair(4.2, 0, "1.4 m", 1.4)


func _make_pair(centre_x: float, lod: int, caption: String, distance: float) -> void:
	# Attacker on the left looking along +x, target on the right looking back; 1.1 m apart, no shield on the target.
	var script := ScriptedController.new().look(0, -PI / 2.0)
	script.attack(20, 45)
	script.attack(200, 45)
	var attacker := UnitSpawner.spawn(self, Vector3(centre_x - distance * 0.5, 0.0, 0.0), -PI / 2.0, 1 + _pairs.size() * 2, 0, script, 0, true)
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	var target := UnitSpawner.spawn(self, Vector3(centre_x + distance * 0.5, 0.0, 0.0), PI / 2.0, 2 + _pairs.size() * 2, 1, ScriptedController.new().look(0, PI / 2.0).block(0, true), 0, true, stats)
	for unit: Unit in [attacker, target]:
		(unit.visual as UnitVisual).set_animation_lod(lod)
	var label := Label3D.new()
	label.text = caption
	label.font_size = 56
	label.pixel_size = 0.004
	label.position = Vector3(centre_x, 2.35, 0.0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	add_child(label)
	var pair := {"attacker": attacker, "target": target, "parts": [], "ticks": 0}
	var parts: Array = pair["parts"]
	for index: int in 6:
		var mesh := MeshInstance3D.new()
		mesh.mesh = CapsuleMesh.new()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(0.2, 0.9, 0.3, 0.45)
		mesh.material_override = material
		add_child(mesh)
		parts.append(mesh)
	target.hit_received.connect(func(info: HitInfo) -> void: _add_marker(info.point, Color(0.3, 0.9, 1.0) if info.blocked else Color(1.0, 1.0, 1.0)))
	_pairs.append(pair)


func _add_marker(point: Vector3, color: Color) -> void:
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.08
	sphere.height = 0.16
	mesh.mesh = sphere
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.no_depth_test = true
	mesh.material_override = material
	mesh.position = point
	add_child(mesh)
	_markers.append({"node": mesh, "life": 40})


func _physics_process(_delta: float) -> void:
	for pair: Dictionary in _pairs:
		var attacker: Unit = pair["attacker"]
		var weapon := attacker.equipment.weapon
		if attacker.combat.state == Unit.CombatState.ACTIVE and weapon != null:
			var blow := weapon.baked_blows.blow(attacker.combat.attack_kind, attacker.combat.combo_index)
			if blow != null and attacker.combat.state_ticks < blow.active_ticks:
				var samples := blow.samples_per_tick
				for j: int in range(1, samples + 1):
					var i := attacker.combat.state_ticks * samples + j
					var place := attacker.global_transform
					_trail.append({"guard": place * (blow.grip[i] + blow.axis[i] * weapon.grip_length),
						"tip": place * (blow.grip[i] + blow.axis[i] * (weapon.grip_length + weapon.blade_length)), "life": 14})
	for marker: Dictionary in _markers:
		marker["life"] = int(marker["life"]) - 1
	for index: int in range(_markers.size() - 1, -1, -1):
		if int(_markers[index]["life"]) <= 0:
			(_markers[index]["node"] as Node).queue_free()
			_markers.remove_at(index)


func _process(_delta: float) -> void:
	_lines_mesh.clear_surfaces()
	_lines_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for index: int in range(_trail.size() - 1, -1, -1):
		var item := _trail[index]
		item["life"] = int(item["life"]) - 1
		var fade := clampf(float(item["life"]) / 14.0, 0.0, 1.0)
		var color := Color(1.0, 0.15, 0.1, fade)
		_lines_mesh.surface_set_color(color)
		_lines_mesh.surface_add_vertex(item["guard"] as Vector3)
		_lines_mesh.surface_set_color(color)
		_lines_mesh.surface_add_vertex(item["tip"] as Vector3)
		if int(item["life"]) <= 0:
			_trail.remove_at(index)
	for pair: Dictionary in _pairs:
		for unit_key: String in ["attacker", "target"]:
			var unit: Unit = pair[unit_key]
			_draw_shield(unit)
	_lines_mesh.surface_end()
	for pair: Dictionary in _pairs:
		var parts: Array = pair["parts"]
		var volumes := HitVolumes.volumes_of(pair["target"] as Unit).duplicate(true)
		var target: Unit = pair["target"]
		for index: int in volumes.size():
			_place_capsule(parts[index] as MeshInstance3D, target.global_transform, volumes[index])


func _draw_shield(unit: Unit) -> void:
	if not unit.solid.has_shield:
		return
	var frame: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	ProjectileSystem.shield_frame(unit.solid, frame)
	var points := 24
	for k: int in points:
		var a := TAU * float(k) / float(points)
		var b := TAU * float(k + 1) / float(points)
		var p0: Vector3 = unit.global_transform * (frame[0] + frame[1] * cos(a) * unit.solid.half_width + frame[2] * sin(a) * unit.solid.half_height)
		var p1: Vector3 = unit.global_transform * (frame[0] + frame[1] * cos(b) * unit.solid.half_width + frame[2] * sin(b) * unit.solid.half_height)
		_lines_mesh.surface_set_color(Color(0.2, 0.9, 1.0))
		_lines_mesh.surface_add_vertex(p0)
		_lines_mesh.surface_set_color(Color(0.2, 0.9, 1.0))
		_lines_mesh.surface_add_vertex(p1)


func _place_capsule(mesh: MeshInstance3D, frame: Transform3D, volume: Array) -> void:
	var a: Vector3 = volume[1]
	var b: Vector3 = volume[2]
	var radius: float = volume[3]
	var capsule := mesh.mesh as CapsuleMesh
	capsule.radius = radius
	capsule.height = maxf(a.distance_to(b) + radius * 2.0, radius * 2.0 + 0.001)
	var up := (b - a).normalized() if a.distance_to(b) > 0.0001 else Vector3.UP
	var side := up.cross(Vector3.RIGHT) if absf(up.dot(Vector3.RIGHT)) < 0.95 else up.cross(Vector3.FORWARD)
	side = side.normalized()
	var basis := Basis(side.cross(up).normalized(), up, side)
	mesh.global_transform = frame * Transform3D(basis, a.lerp(b, 0.5))
	var color := [Color(0.3, 1.0, 0.3), Color(1.0, 0.9, 0.2), Color(1.0, 0.55, 0.15), Color(0.3, 0.55, 1.0)][int(volume[0])] as Color
	color.a = 0.4
	(mesh.material_override as StandardMaterial3D).albedo_color = color
