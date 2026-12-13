extends TestSuite
## Phase 1b, common wind: the global shader parameters exist and carry the values of
## the WindSettings resource, and every plant shader reads them from the shared
## include instead of keeping a wind of its own.

const PARAMETERS: Array[StringName] = [
	&"wind_direction", &"wind_strength", &"wind_gust_strength", &"wind_gust_speed",
	&"wind_gust_scale", &"wind_sway_speed", &"wind_flutter",
]
const SETTINGS := "res://game/data/environment/wind_temperate.tres"
const INCLUDE := "res://game/world/vegetation/wind.gdshaderinc"
## Shaders that must bend with the common wind.
const WIND_SHADERS: Array[String] = [
	"res://game/world/vegetation/foliage.gdshader",
	"res://game/world/vegetation/wind_plant.gdshader",
	"res://game/world/vegetation/grass/grass_blade.gdshader",
	"res://game/world/vegetation/grass/grass_process.gdshader",
]
## Uniforms that would make a plant ignore the common wind.
const LOCAL_WIND_UNIFORMS: Array[String] = ["wind_direction", "wind_speed", "wind_strength"]


func test_time_does_not_roll_over_within_a_battle() -> bool:
	# The gust front jumps when TIME wraps to 0 (it is a function of TIME).
	var rollover := float(ProjectSettings.get_setting("rendering/limits/time/time_rollover_secs", 3600.0))
	check(rollover >= 86400.0, "TIME rolls over once a day, not every hour (%.0f s)" % rollover)
	return true


func test_global_parameters_exist() -> bool:
	var declared := RenderingServer.global_shader_parameter_get_list()
	for parameter in PARAMETERS:
		check(declared.has(parameter), "global shader parameter %s is declared" % parameter)
	return true


func test_settings_resource_matches_the_project_defaults() -> bool:
	var settings := load(SETTINGS) as WindSettings
	check(settings != null, "wind settings .tres loads")
	var values := settings.shader_values()
	for parameter in PARAMETERS:
		check(values.has(parameter), "settings give a value for %s" % parameter)
		var project_value: Variant = ProjectSettings.get_setting("shader_globals/%s" % parameter).get("value")
		if project_value is Vector2:
			check((project_value as Vector2).is_equal_approx(values[parameter] as Vector2), "%s: project default and settings agree" % parameter)
		else:
			check(is_equal_approx(float(project_value), float(values[parameter])), "%s: project default and settings agree" % parameter)
	check(is_equal_approx(settings.direction().length(), 1.0), "wind direction is a unit vector")
	return true


func test_autoload_applies_the_settings() -> bool:
	var wind: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Wind")
	check(wind != null, "the Wind autoload is registered")
	if wind == null:
		return true
	var settings := WindSettings.new()
	settings.strength = 0.5
	settings.heading = 180.0
	wind.call(&"apply", settings)
	check(wind.get(&"settings") == settings, "the autoload keeps the settings it applied")
	# The headless (dummy) rendering server does not store global values: only check
	# them when it does.
	var stored: Variant = RenderingServer.global_shader_parameter_get(&"wind_strength")
	if stored != null:
		check(is_equal_approx(float(stored), 0.5), "applying settings changes the global strength")
		var direction: Vector2 = RenderingServer.global_shader_parameter_get(&"wind_direction")
		check(direction.is_equal_approx(Vector2(0.0, 1.0)), "heading 180 blows toward +Z")
	check(settings.direction().is_equal_approx(Vector2(0.0, 1.0)), "heading 180 blows toward +Z")
	wind.call(&"apply", load(SETTINGS) as WindSettings)
	return true


func test_plant_shaders_use_the_shared_wind() -> bool:
	for path in WIND_SHADERS:
		var code := FileAccess.get_file_as_string(path)
		check(code.contains(INCLUDE), "%s includes the shared wind" % path.get_file())
		for uniform_name in LOCAL_WIND_UNIFORMS:
			check(not code.contains("uniform float %s" % uniform_name) and not code.contains("uniform vec2 %s" % uniform_name),
					"%s has no wind uniform of its own (%s)" % [path.get_file(), uniform_name])
	return true


func test_shaders_compile_with_the_globals() -> bool:
	for path in WIND_SHADERS:
		var shader := load(path) as Shader
		check(shader != null, "%s loads" % path.get_file())
		if shader == null:
			continue
		var rid := shader.get_rid()
		var uniforms := shader.get_shader_uniform_list()
		check(uniforms != null, "%s lists its uniforms" % path.get_file())
		var names: Array[String] = []
		for entry in uniforms:
			names.append(entry["name"])
		for uniform_name in LOCAL_WIND_UNIFORMS:
			check(not names.has(uniform_name), "%s: no local %s" % [path.get_file(), uniform_name])
		check(rid.is_valid(), "%s has a valid RID" % path.get_file())
	return true
