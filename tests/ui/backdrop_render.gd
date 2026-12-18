extends Node
## Renders the pictures behind the menus from the game itself (the kit leaves them to us: "ton rendu"): two armies of the real catalog on the real
## maps, in the mood of a time of day, seen from a camera placed by hand. One picture per shot, saved as PNG under `--out <dir>`
## (tools/make_menu_backdrops.py turns them into the JPG files of assets/ui/backdrops/). Nothing is played: the armies stand in their
## formation a second after the start.
##   RESOLUTION=1920x1080 tools/render_offscreen.sh run res://tests/ui/backdrop_render.tscn 3000 -- --out <dir> [--only name]
##
## A shot is: the map, the mood, the camera (position relative to the middle of the field, with the height above the ground; the point looked at, same
## frame; the field of view) and the armies (a template and a size each).

const MOODS: Dictionary = {
	# The sun low and warm behind the far army, a pink horizon, a light haze: the dawn of the title.
	"dawn": {
		"sun_pitch": -9.0, "sun_yaw": 200.0, "sun_color": Color(1.0, 0.72, 0.5), "sun_energy": 1.7,
		"zenith": Color(0.10, 0.17, 0.34), "mid": Color(0.42, 0.40, 0.55), "horizon": Color(0.96, 0.62, 0.42),
		"fog_color": Color(0.86, 0.62, 0.48), "fog_density": 0.0016, "cloud_coverage": 0.55,
	},
	# The last light of the day, red and low, for the menus.
	"dusk": {
		"sun_pitch": -5.0, "sun_yaw": 160.0, "sun_color": Color(1.0, 0.52, 0.30), "sun_energy": 1.5,
		"zenith": Color(0.07, 0.09, 0.21), "mid": Color(0.30, 0.25, 0.40), "horizon": Color(0.88, 0.42, 0.26),
		"fog_color": Color(0.62, 0.40, 0.33), "fog_density": 0.0020, "cloud_coverage": 0.6,
	},
	# A grey, wet morning with a thick mist, for the loading screen.
	"mist": {
		"sun_pitch": -24.0, "sun_yaw": 120.0, "sun_color": Color(0.82, 0.86, 0.92), "sun_energy": 0.85,
		"zenith": Color(0.34, 0.39, 0.48), "mid": Color(0.50, 0.55, 0.62), "horizon": Color(0.68, 0.72, 0.77),
		"fog_color": Color(0.68, 0.72, 0.77), "fog_density": 0.0065, "cloud_coverage": 0.92,
	},
	"day": {},
}

const SHOTS: Array[Dictionary] = [
	{
		"name": "title", "map": &"battle_01", "mood": "dawn", "fov": 58.0,
		"camera": Vector3(26.0, 3.8, 34.0), "target": Vector3(-6.0, 2.4, -14.0),
		"sizes": [75, 75], "templates": [&"balanced", &"balanced"],
	},
	{
		"name": "menus", "map": &"battle_01", "mood": "dusk", "fov": 55.0,
		"camera": Vector3(-34.0, 3.6, 36.0), "target": Vector3(4.0, 2.4, -14.0),
		"sizes": [75, 75], "templates": [&"heavy", &"balanced"],
	},
	{
		"name": "loading", "map": &"battle_01", "mood": "mist", "fov": 45.0,
		"camera": Vector3(50.0, 3.4, 12.0), "target": Vector3(-6.0, 2.2, -8.0),
		"sizes": [75, 75], "templates": [&"archers", &"balanced"],
	},
	{
		"name": "vignette_battle_01", "map": &"battle_01", "mood": "day", "fov": 50.0,
		"camera": Vector3(34.0, 3.2, 42.0), "target": Vector3(-4.0, 2.0, -14.0),
		"sizes": [50, 50], "templates": [&"balanced", &"balanced"],
	},
	{
		"name": "vignette_training_ground", "map": &"training_ground", "mood": "day", "fov": 50.0,
		"camera": Vector3(20.0, 3.4, 22.0), "target": Vector3(0.0, 1.6, -6.0),
		"sizes": [25, 25], "templates": [&"balanced", &"heavy"],
	},
]

var _out_dir: String = ""
var _only: String = ""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--out")
	_out_dir = args[at + 1] if at >= 0 and at + 1 < args.size() else "/tmp/backdrops"
	var one := args.find("--only")
	_only = args[one + 1] if one >= 0 and one + 1 < args.size() else ""
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_run()


func _run() -> void:
	for shot: Dictionary in SHOTS:
		if _only.is_empty() or _only == shot["name"]:
			await _render(shot)
	get_tree().quit()


func _render(shot: Dictionary) -> void:
	var catalog := MatchCatalog.current()
	var setup := catalog.default_setup(&"battle", 20261217)
	setup.map_id = shot["map"]
	setup.local_player_id = 0
	for i: int in setup.armies.size():
		var entry := setup.armies[i]
		entry.player_id = 0
		entry.size = (shot["sizes"] as Array)[i]
		entry.template_id = (shot["templates"] as Array)[i]
	var map := catalog.map(setup.map_id)
	var session := MatchSession.new()
	add_child(session)
	var scene := load(map.scene_path) as PackedScene
	var ok: bool = await session.build(setup, catalog, scene)
	if not ok:
		push_error("backdrop %s: %s" % [shot["name"], session.error])
		session.queue_free()
		return
	_apply_mood(session, shot["mood"] as String)
	session.start_play()
	var camera := Camera3D.new()
	camera.far = 3000.0
	camera.fov = float(shot["fov"])
	add_child(camera)
	var centre := Vector3(map.field_centre.x, 0.0, map.field_centre.y)
	var eye := _on_ground(session, centre + Vector3((shot["camera"] as Vector3).x, 0.0, (shot["camera"] as Vector3).z)) + Vector3(0.0, (shot["camera"] as Vector3).y, 0.0)
	var look := _on_ground(session, centre + Vector3((shot["target"] as Vector3).x, 0.0, (shot["target"] as Vector3).z)) + Vector3(0.0, (shot["target"] as Vector3).y, 0.0)
	camera.look_at_from_position(eye, look)
	camera.make_current()
	if session.spectator != null:
		session.spectator.current = false
		session.spectator.queue_free()
		session.spectator = null
	# A few frames for the light, the sky and the soldiers' first steps.
	for i: int in 45:
		await get_tree().physics_frame
	for i: int in 10:
		await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	image.save_png("%s/%s.png" % [_out_dir, shot["name"]])
	print("BACKDROP ", shot["name"], " ", image.get_size())
	camera.queue_free()
	session.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _on_ground(session: MatchSession, at: Vector3) -> Vector3:
	if session.terrain != null and session.terrain.data != null:
		return Vector3(at.x, session.terrain.data.get_height(at), at.z)
	var flat: float = session.map_data.flat_ground_y
	return Vector3(at.x, 0.0 if is_nan(flat) else flat, at.z)


func _apply_mood(session: MatchSession, mood: String) -> void:
	var values := MOODS[mood] as Dictionary
	if values.is_empty():
		return
	for node: Node in session.map_root.find_children("*", "DirectionalLight3D", true, false):
		var sun := node as DirectionalLight3D
		sun.rotation_degrees = Vector3(float(values["sun_pitch"]), float(values["sun_yaw"]), 0.0)
		sun.light_color = values["sun_color"]
		sun.light_energy = float(values["sun_energy"])
	for node: Node in session.map_root.find_children("*", "WorldEnvironment", true, false):
		var environment := (node as WorldEnvironment).environment
		environment.fog_light_color = values["fog_color"]
		environment.fog_density = float(values["fog_density"])
		var sky := environment.sky.sky_material.duplicate() as ShaderMaterial
		sky.set_shader_parameter("zenith_color", values["zenith"])
		sky.set_shader_parameter("mid_sky_color", values["mid"])
		sky.set_shader_parameter("horizon_color", values["horizon"])
		sky.set_shader_parameter("sun_color", values["sun_color"])
		sky.set_shader_parameter("cloud_coverage", float(values["cloud_coverage"]))
		environment.sky.sky_material = sky
