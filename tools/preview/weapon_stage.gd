extends Node3D
## Studio for the renders of the modelled weapons (phase 2b). Dev tool, run through tools/render_offscreen.sh or
## tools/render_video.sh (never on the user's screen); tools/render_weapon_reports.sh drives it.
##
## Configuration by environment variables (the capture scripts pass no user arguments):
##   WEAPON_MODE   turn    one weapon, turntable: 8 views of 45 degrees (WEAPON_IDS = the id)
##                 row     every weapon in a line beside the mannequin (still)
##                 dolly   the same row, a camera travelling along it while each weapon turns (video)
##                 bow     the longbow braced and drawn at 71 cm with an arrow, side, 3/4 and detail views
##                 crossbow  the crossbow relaxed and spanned with a bolt, side, top and 3/4 views
##                 shields  the heater and the round shield in two army colours, front and 3/4
##                 close   macro views, WEAPON_FOCUS = "id:Marker:distance:yaw:pitch;..." (angles in degrees)
##   WEAPON_IDS    comma-separated ids (turn)
## Each view is held for HOLD frames: the capture keeps one frame per view (the last of the hold).

const CATALOG: String = "res://assets/models/weapons/weapons_catalog.json"
const MANNEQUIN: PackedScene = preload("res://assets/models/characters/mannequin/mannequin.glb")
const HOLD: int = 6
const WARMUP: int = 6
const ROW_ORDER: PackedStringArray = ["arming_sword", "longsword", "mace", "axe", "shield_heater", "shield_round", "pavise", "longbow", "crossbow",
		"cranequin", "arrow_bodkin", "arrow_barbed", "bolt", "arrow_bag", "spear", "halberd"]
const ARMIES: Array[Color] = [Color(0.16, 0.34, 0.74), Color(0.78, 0.16, 0.14)]

var _catalog: Dictionary = {}
var _mode: String = ""
var _camera: Camera3D
var _views: Array[Dictionary] = []
var _frame: int = 0
var _spinners: Array[Node3D] = []
var _dolly_frames: int = 600
var _row_width: float = 0.0


func _ready() -> void:
	_mode = OS.get_environment("WEAPON_MODE")
	_catalog = (JSON.parse_string(FileAccess.get_file_as_string(CATALOG)) as Dictionary)["weapons"]
	get_viewport().msaa_3d = Viewport.MSAA_4X
	_build_studio()
	_camera = Camera3D.new()
	_camera.fov = 28.0
	_camera.far = 80.0
	add_child(_camera)
	_camera.make_current()
	match _mode:
		"turn": _setup_turn(OS.get_environment("WEAPON_IDS"))
		"row", "dolly": _setup_row(_mode == "dolly")
		"bow": _setup_bow()
		"crossbow": _setup_crossbow()
		"shields": _setup_shields()
		"close": _setup_close(OS.get_environment("WEAPON_FOCUS"))
		_: push_error("unknown WEAPON_MODE '%s'" % _mode)
	print("WEAPON_STAGE mode=%s views=%d frames=%d" % [_mode, _views.size(), WARMUP + _views.size() * HOLD])


func _process(delta: float) -> void:
	_frame += 1
	for node in _spinners:
		node.rotation.y += delta * TAU / 12.0
	if _mode == "dolly":
		_move_dolly()
		return
	var index: int = (_frame - WARMUP) / HOLD
	if _frame >= WARMUP and index < _views.size():
		_apply_view(_views[index])


# --- Studio ------------------------------------------------------------------------------------------------------------------

func _build_studio() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.40, 0.41, 0.43)
	env.fog_enabled = true
	env.fog_light_color = Color(0.40, 0.41, 0.43)
	env.fog_density = 0.035
	env.fog_sky_affect = 0.0
	var sky := Sky.new()
	var sky_material := PanoramaSkyMaterial.new()
	sky_material.panorama = _studio_panorama()
	sky.sky_material = sky_material
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 0.35
	env.ssao_intensity = 1.6
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.glow_bloom = 0.03
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-42, -35, 0)
	key.light_energy = 1.7
	key.light_color = Color(1.0, 0.96, 0.9)
	key.shadow_enabled = true
	key.shadow_blur = 1.6
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 30.0
	add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-25, 150, 0)
	rim.light_energy = 0.8
	rim.light_color = Color(0.85, 0.92, 1.0)
	add_child(rim)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	floor_mesh.mesh = plane
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.33, 0.325, 0.32)
	floor_material.roughness = 0.9
	floor_mesh.material_override = floor_material
	add_child(floor_mesh)


## Equirectangular HDR sky: a dim gradient and three soft boxes (key from the front left, fill, rim from behind).
func _studio_panorama() -> Texture2D:
	var width: int = 512
	var height: int = 256
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBAH)
	var boxes: Array[Dictionary] = [
		{"az": -40.0, "el": 38.0, "w": 55.0, "h": 40.0, "c": Color(1.0, 0.95, 0.85) * 7.0},
		{"az": 70.0, "el": 15.0, "w": 40.0, "h": 30.0, "c": Color(0.75, 0.85, 1.0) * 2.2},
		{"az": 165.0, "el": 28.0, "w": 60.0, "h": 24.0, "c": Color(0.9, 0.95, 1.0) * 4.0},
	]
	for y in height:
		var elevation: float = 90.0 - 180.0 * (float(y) + 0.5) / height
		var base: Color
		if elevation > 0.0:
			base = Color(0.85, 0.85, 0.86).lerp(Color(0.5, 0.56, 0.68), clampf(elevation / 70.0, 0.0, 1.0))
		else:
			base = Color(0.32, 0.31, 0.3)
		for x in width:
			var azimuth: float = -180.0 + 360.0 * (float(x) + 0.5) / width
			var color: Color = base
			for box: Dictionary in boxes:
				var daz: float = absf(wrapf(azimuth - float(box["az"]), -180.0, 180.0))
				var delev: float = absf(elevation - float(box["el"]))
				var fade: float = clampf(1.0 - maxf(daz / float(box["w"]) * 2.0, delev / float(box["h"]) * 2.0), 0.0, 1.0)
				fade = smoothstep(0.0, 0.35, fade)
				color = color.lerp(box["c"], fade)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


# --- Content -------------------------------------------------------------------------------------------------------------

func _load_weapon(weapon_id: String) -> Node3D:
	var scene := load("res://assets/models/weapons/%s/%s.tscn" % [weapon_id, weapon_id]) as PackedScene
	var weapon := scene.instantiate() as Node3D
	# The stage shows the finest level whatever the distance: an object that appears with the camera inside the hysteresis
	# margin of two levels (7.6 to 8.4 m for a polearm) is hidden by both until the camera moves.
	if weapon is WeaponModel:
		var model := weapon as WeaponModel
		model.lod(0).visibility_range_end = 0.0
		model.lod(1).visible = false
		model.lod(2).visible = false
	return weapon


## Pose of display of a weapon (rotation of the model so that it stands or lies as it would on a rack).
func _display_basis(weapon_id: String) -> Basis:
	if weapon_id == "crossbow" or weapon_id == "cranequin" or weapon_id.begins_with("arrow_") and weapon_id != "arrow_bag" or weapon_id == "bolt":
		return Basis(Vector3.RIGHT, deg_to_rad(-90.0))
	return Basis.IDENTITY


## Adds a weapon in a holder node standing on the floor at `at`; returns the holder (turn it to turn the weapon).
func _place(weapon_id: String, at: Vector3, label: bool = false) -> Node3D:
	var holder := Node3D.new()
	add_child(holder)
	var weapon := _load_weapon(weapon_id)
	weapon.basis = _display_basis(weapon_id)
	holder.add_child(weapon)
	var box: AABB = _bounds(weapon)
	# Stand on the floor, centred on the vertical axis.
	weapon.position = -Vector3(box.get_center().x, box.position.y, box.get_center().z)
	holder.position = at
	if label:
		var text := Label3D.new()
		text.text = String(_catalog[weapon_id]["title"]).split(" (")[0].split(",")[0]
		text.pixel_size = 0.0035
		text.font_size = 28
		text.modulate = Color(0.92, 0.92, 0.9)
		text.outline_size = 6
		text.position = Vector3(0, -0.07, 0.35)
		text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		holder.add_child(text)
		text.position = Vector3(0, 0.0, 0.0)
		text.position.y = -0.09
	return holder


func _bounds(node: Node3D) -> AABB:
	var out := AABB()
	var first: bool = true
	for found in node.find_children("LOD0", "MeshInstance3D", true, false):
		var mesh_node := found as MeshInstance3D
		var local: Transform3D = node.global_transform.affine_inverse() * mesh_node.global_transform
		var box: AABB = (node.transform * local) * mesh_node.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


func _world_bounds(holder: Node3D) -> AABB:
	var out := AABB()
	var first: bool = true
	for found in holder.find_children("LOD0", "MeshInstance3D", true, false):
		var mesh_node := found as MeshInstance3D
		var box: AABB = holder.global_transform.affine_inverse() * mesh_node.global_transform * mesh_node.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


func _add_mannequin(at: Vector3) -> Node3D:
	var figure: Node3D = MANNEQUIN.instantiate()
	figure.position = at
	add_child(figure)
	return figure


func _view(position: Vector3, target: Vector3, fov: float = 28.0) -> Dictionary:
	return {"pos": position, "target": target, "fov": fov}


func _apply_view(view: Dictionary) -> void:
	_camera.fov = view["fov"]
	_camera.position = view["pos"]
	_camera.look_at(view["target"], Vector3.UP)
	var spin: Variant = view.get("on_apply")
	if spin is Callable:
		(spin as Callable).call()


## A camera at distance `distance` from `target` around a yaw and a pitch (degrees; yaw 0 looks from +Z, 90 from +X).
func _orbit(target: Vector3, distance: float, yaw: float, pitch: float, fov: float = 28.0) -> Dictionary:
	var direction := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)), sin(deg_to_rad(pitch)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)))
	return _view(target + direction * distance, target, fov)


func _fit_distance(size: Vector3, fov: float = 28.0) -> float:
	# The movie keeps the size of the project's viewport (16:9); make_sheet.py crops the centre to WEAPON_ASPECT (w / h).
	var aspect: float = float(OS.get_environment("WEAPON_ASPECT")) if OS.get_environment("WEAPON_ASPECT") != "" else 16.0 / 9.0
	var half_h: float = tan(deg_to_rad(fov) * 0.5)
	var width: float = maxf(size.x, size.z)
	return maxf(size.y * 0.56 / half_h, width * 0.6 / (half_h * aspect)) + width * 0.5


# --- Modes ---------------------------------------------------------------------------------------------------------------

func _setup_turn(weapon_id: String) -> void:
	var holder := _place(weapon_id, Vector3.ZERO)
	var box: AABB = _world_bounds(holder)
	var centre: Vector3 = box.get_center()
	var distance: float = _fit_distance(box.size)
	for k in 8:
		var angle: float = k * 45.0
		var view := _orbit(centre, distance, 0.0, 8.0)
		view["on_apply"] = func() -> void: holder.rotation_degrees.y = angle
		_views.append(view)


func _row_items() -> Array[String]:
	var items: Array[String] = []
	for weapon_id in ROW_ORDER:
		items.append(weapon_id)
	return items


func _setup_row(moving: bool) -> void:
	_add_mannequin(Vector3.ZERO)
	var cursor: float = 1.45
	var items: Array[String] = _row_items()
	for weapon_id in items:
		var holder := _place(weapon_id, Vector3.ZERO, not moving)
		var width: float = maxf(_world_bounds(holder).size.x, _world_bounds(holder).size.z) + 0.34
		holder.position = Vector3(cursor + width * 0.5, 0, 0)
		cursor += width
		print("WEAPON_ROW %s x=%.2f height=%.2f" % [weapon_id, holder.position.x, _world_bounds(holder).size.y])
		if moving:
			_spinners.append(holder)
	_row_width = cursor
	if not moving:
		# Two stills, the left half (mannequin first) and the right half, a little overlapping: a single one would make the
		# weapons too small to read at the width of a sheet.
		var left: float = -0.6
		var right: float = cursor + 0.2
		var mid: float = (left + right) * 0.5
		var tan_half: float = tan(deg_to_rad(28.0) * 0.5)
		for span: Vector2 in [Vector2(left, mid + 0.25), Vector2(mid - 0.25, right)]:
			var centre := Vector3((span.x + span.y) * 0.5, 0.95, 0)
			var distance: float = (span.y - span.x) * 0.5 / (tan_half * 16.0 / 9.0)
			_views.append(_view(Vector3(centre.x, 1.1, distance), centre, 28.0))


func _move_dolly() -> void:
	var t: float = clampf(float(_frame) / float(_dolly_frames), 0.0, 1.0)
	var eased: float = t * t * (3.0 - 2.0 * t)
	var x: float = lerpf(-0.6, _row_width - 0.6, eased)
	var back: float = lerpf(3.0, 3.8, sin(t * PI))
	_camera.fov = 32.0
	_camera.position = Vector3(x, 1.25, back)
	_camera.look_at(Vector3(x + 0.5, 1.0, 0.0), Vector3.UP)


func _setup_bow() -> void:
	# Side by side along the shooting direction, so that the side view (from +X) does not stack them.
	var rest := _place("longbow", Vector3(0, 0, -1.15))
	var drawn := _place("longbow", Vector3(0, 0, 0.35))
	var bow := drawn.get_child(0) as WeaponModel
	bow.set_blend(&"drawn_71cm", 1.0)
	# The arrow of the drawn bow: its nock on the drawn string, pointing at the arrow rest on the hand (the arrow flies along its +Z).
	var arrow := _load_weapon("arrow_bodkin")
	drawn.add_child(arrow)
	var nock: Marker3D = bow.marker(&"NockingPointDrawn")
	var rest_point: Marker3D = bow.marker(&"ArrowRest")
	var direction: Vector3 = (rest_point.global_position - nock.global_position).normalized()
	arrow.global_transform = Transform3D(Basis.looking_at(-direction, Vector3.UP), nock.global_position)
	var rest_grip: Vector3 = ((rest.get_child(0) as WeaponModel).marker(&"Grip") as Marker3D).global_position
	var centre: Vector3 = Vector3(0.0, rest_grip.y, (rest_grip.z + (bow.marker(&"Grip") as Marker3D).global_position.z) * 0.5 - 0.25)
	_views.append(_orbit(centre, 5.4, 90.0, 3.0, 30.0))
	_views.append(_orbit(centre, 5.4, 55.0, 10.0, 30.0))
	_views.append(_orbit(centre, 5.4, -40.0, 8.0, 30.0))
	var grip_at: Vector3 = (bow.marker(&"Grip") as Marker3D).global_position
	_views.append(_orbit(grip_at + Vector3(0.0, 0.0, -0.35), 1.7, 135.0, 12.0, 30.0))


func _setup_crossbow() -> void:
	var relaxed := _place("crossbow", Vector3(-0.55, 0, 0))
	var spanned := _place("crossbow", Vector3(0.55, 0, 0))
	var lift: float = 0.9
	for holder: Node3D in [relaxed, spanned]:
		holder.get_child(0).basis = Basis.IDENTITY  # lying, shooting along +Z (the display pose stands it on its butt)
		var box: AABB = _bounds(holder.get_child(0) as Node3D)
		holder.get_child(0).position = -Vector3(box.get_center().x, box.position.y - lift, box.get_center().z)
	var model := spanned.get_child(0) as WeaponModel
	model.set_blend(&"string_spanned", 1.0)
	var bolt := _load_weapon("bolt")
	spanned.add_child(bolt)
	var rest_marker: Marker3D = model.marker(&"BoltRest")
	bolt.global_transform = Transform3D(model.global_basis, rest_marker.global_position + model.global_basis * Vector3(0, 0.0052, 0))
	var centre := Vector3(0, lift, 0.0)
	_views.append(_orbit(centre, 3.4, 180.0, 22.0, 30.0))
	_views.append(_orbit(centre, 3.2, 180.0, 82.0, 30.0))
	_views.append(_orbit(centre, 3.2, 35.0, 24.0, 30.0))
	var nut_at: Vector3 = (model.marker(&"Nut") as Marker3D).global_position
	_views.append(_orbit(nut_at + Vector3(0.0, 0.0, 0.05), 0.9, 150.0, 28.0, 30.0))


func _setup_shields() -> void:
	var items: Array[Dictionary] = [
		{"id": "shield_heater", "x": -1.7, "army": 0, "cell": 0},
		{"id": "shield_round", "x": -0.55, "army": 0, "cell": 7},
		{"id": "shield_heater", "x": 0.55, "army": 1, "cell": 2},
		{"id": "shield_round", "x": 1.7, "army": 1, "cell": 1},
	]
	for item in items:
		var holder := _place(String(item["id"]), Vector3(float(item["x"]), 0.0, 0.0))
		var model := holder.get_child(0) as WeaponModel
		model.position.y += 0.15
		model.set_army(ARMIES[int(item["army"])], Color(0.93, 0.9, 0.8) if int(item["army"]) == 0 else Color(0.96, 0.8, 0.22), int(item["cell"]))
	var centre := Vector3(0, 0.55, 0)
	_views.append(_orbit(centre, 5.0, 0.0, 6.0, 28.0))
	_views.append(_orbit(centre, 5.2, 28.0, 16.0, 28.0))
	_views.append(_orbit(centre, 5.0, 180.0, 8.0, 28.0))


func _setup_close(spec: String) -> void:
	var shown: Dictionary = {}
	for entry in spec.split(";", false):
		var parts: PackedStringArray = entry.split(":")
		var weapon_id: String = parts[0]
		if not shown.has(weapon_id):
			shown[weapon_id] = _place(weapon_id, Vector3(shown.size() * 6.0, 0, 0))
		var holder: Node3D = shown[weapon_id]
		var marker := holder.get_child(0).get_node_or_null(NodePath(parts[1])) as Node3D
		var yaw: float = float(parts[3]) if parts.size() > 3 else 25.0
		var pitch: float = float(parts[4]) if parts.size() > 4 else 15.0
		var view := _orbit(marker.global_position if marker != null else holder.global_position, float(parts[2]), yaw, pitch, 28.0)
		_views.append(view)
