extends TestSuite
## Phase 1b, light and atmosphere (lot nature-light): the graphics presets and the look
## profiles load, the low preset keeps the heavy effects off in a match, the look drives the
## environment and the sun, the cinema look can be called (at once or over time) and brings
## the out-of-match effects, and the plant shaders read the shared light-through-leaves gain.

const PRESET_NAMES: Array[String] = ["low", "high"]
const LOOK_NAMES: Array[String] = ["play", "cinema"]
const DAY_ENVIRONMENT := "res://game/world/environment/day_environment.tscn"
const GLOBALS: Array[StringName] = [&"sun_direction", &"foliage_backlight_gain", &"foliage_backlight_power"]
const PLANT_SHADERS: Array[String] = [
	"res://game/world/vegetation/foliage.gdshader",
	"res://game/world/vegetation/wind_plant.gdshader",
	"res://game/world/vegetation/grass/grass_blade.gdshader",
]
const HEAVY: Array[StringName] = [&"ssao", &"ssil", &"sdfgi", &"volumetric_fog", &"dof_far"]

var _graphics: Node
var _saved_preset := "high"
var _saved_look := "play"
var _day: Node3D


func before_all() -> void:
	_graphics = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Graphics")
	if _graphics != null:
		_saved_preset = _preset_key(_graphics.get(&"preset") as GraphicsPreset)
		_saved_look = String(_graphics.get(&"look_name"))
	_day = (load(DAY_ENVIRONMENT) as PackedScene).instantiate() as Node3D
	tree.root.add_child(_day)


func after_all() -> void:
	if _graphics != null:
		_graphics.call(&"use", _saved_preset)
		_graphics.call(&"set_look", _saved_look)
	if _day != null:
		_day.queue_free()


func _preset_key(preset: GraphicsPreset) -> String:
	for key in PRESET_NAMES:
		if preset != null and preset.preset_name == key:
			return key
	return "high"


func _environment() -> Environment:
	return (_day.get_node("WorldEnvironment") as WorldEnvironment).environment


func _sun() -> DirectionalLight3D:
	return _day.get_node("Sun") as DirectionalLight3D


func test_presets_and_looks_load() -> bool:
	for key in PRESET_NAMES:
		var preset := load("res://game/data/graphics/%s.tres" % key) as GraphicsPreset
		check(preset != null, "preset %s loads as a GraphicsPreset" % key)
		if preset != null:
			check_eq(preset.preset_name, key, "preset %s carries its name" % key)
	for key in LOOK_NAMES:
		var path: String = (Graphics.LOOKS as Dictionary)[key]
		var look := load(path) as LookProfile
		check(look != null, "look %s loads as a LookProfile (%s)" % [key, path])
	check_eq((load((Graphics.LOOKS as Dictionary)["play"]) as LookProfile).cinematic, false, "the play look is not cinematic")
	check_eq((load((Graphics.LOOKS as Dictionary)["cinema"]) as LookProfile).cinematic, true, "the cinema look is cinematic")
	return true


func test_low_keeps_the_heavy_effects_off_in_a_match() -> bool:
	var low := load("res://game/data/graphics/low.tres") as GraphicsPreset
	for effect in HEAVY:
		check(not low.wants(effect, false), "low: %s is off in a match" % effect)
	check(low.fxaa or low.taa, "low keeps an anti-aliasing")
	check(is_zero_approx(low.sun_penumbra_scale), "low: shadows of fixed softness (no contact-hardening penumbra)")
	check(low.sun_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "low: two shadow cascades")
	check(low.render_scale <= 1.0 and low.directional_shadow_size <= 2048, "low: a small shadow atlas")
	var high := load("res://game/data/graphics/high.tres") as GraphicsPreset
	for effect in [&"ssao", &"ssil", &"sdfgi", &"volumetric_fog"]:
		check(high.wants(effect, false), "high: %s is on in a match" % effect)
	check(high.taa, "high: temporal anti-aliasing in a match")
	check(not high.wants(&"dof_far", false), "high: no far-field blur in a match (units 320 m away stay sharp in the tactical view)")
	check(high.wants(&"dof_far", true), "high: far-field blur out of match")
	var play := load((Graphics.LOOKS as Dictionary)["play"]) as LookProfile
	return true


func test_play_look_is_lighter_than_cinema() -> bool:
	var play := load((Graphics.LOOKS as Dictionary)["play"]) as LookProfile
	var cinema := load((Graphics.LOOKS as Dictionary)["cinema"]) as LookProfile
	check(cinema.volumetric_fog_density > play.volumetric_fog_density, "cinema: denser volumetric fog")
	check(cinema.volumetric_fog_density * cinema.sun_shaft_energy > play.volumetric_fog_density * play.sun_shaft_energy, "cinema: stronger sun shafts (density times sun energy in the fog)")
	check(cinema.glow_intensity >= play.glow_intensity, "cinema: at least as much glow")
	check(cinema.foliage_backlight_gain > play.foliage_backlight_gain, "cinema: stronger light through the leaves")
	check(cinema.sun_elevation < play.sun_elevation, "cinema: a lower sun")
	check(cinema.fog_density <= play.fog_density * 4.0, "cinema: no milky distance fog (at most four times the play one)")
	return true


func test_blend_interpolates_numbers_and_keeps_the_heavier_effects() -> bool:
	var play := load((Graphics.LOOKS as Dictionary)["play"]) as LookProfile
	var cinema := load((Graphics.LOOKS as Dictionary)["cinema"]) as LookProfile
	var half := LookProfile.blend(play, cinema, 0.5)
	check(is_equal_approx(half.sun_energy, (play.sun_energy + cinema.sun_energy) * 0.5), "blend: the sun energy is halfway")
	check(is_equal_approx(half.sun_elevation, (play.sun_elevation + cinema.sun_elevation) * 0.5), "blend: the sun elevation is halfway")
	check(half.sun_color.is_equal_approx(play.sun_color.lerp(cinema.sun_color, 0.5)), "blend: the sun colour is halfway")
	check(LookProfile.blend(play, cinema, 0.0).cinematic and LookProfile.blend(play, cinema, 0.2).cinematic, "blend: the cinematic effects stay on during the whole move")
	check(is_equal_approx(LookProfile.blend(play, cinema, 0.0).sun_energy, play.sun_energy), "blend: weight 0 is the first look")
	check(is_equal_approx(LookProfile.blend(play, cinema, 1.0).sun_energy, cinema.sun_energy), "blend: weight 1 is the second look")
	check(is_equal_approx(play.sun_energy, (load((Graphics.LOOKS as Dictionary)["play"]) as LookProfile).sun_energy), "blend leaves its inputs alone")
	return true


func test_the_look_drives_the_environment_and_the_sun() -> bool:
	if _graphics == null:
		check(false, "the Graphics autoload is registered")
		return true
	var env := _environment()
	var sun := _sun()
	for preset_name in PRESET_NAMES:
		_graphics.call(&"use", preset_name)
		_graphics.call(&"set_look", "play")
		for frame in 5:
			await tree.process_frame # the volumetric fog of the previous look goes off a few frames later
		var preset := _graphics.get(&"preset") as GraphicsPreset
		var play := _graphics.get(&"look") as LookProfile
		check_eq(env.ssao_enabled, preset.ssao, "%s/play: SSAO follows the preset" % preset_name)
		check_eq(env.sdfgi_enabled, preset.sdfgi, "%s/play: SDFGI follows the preset" % preset_name)
		check_eq(env.volumetric_fog_enabled, preset.volumetric_fog, "%s/play: volumetric fog follows the preset" % preset_name)
		check(is_equal_approx(env.fog_density, play.fog_density), "%s/play: the distance fog is the look's" % preset_name)
		check(is_equal_approx(env.tonemap_exposure, play.tonemap_exposure), "%s/play: the exposure is the look's" % preset_name)
		check_eq(env.tonemap_mode, Environment.TONE_MAPPER_AGX, "%s/play: AgX tonemapping" % preset_name)
		check(is_equal_approx(sun.light_energy, play.sun_energy), "%s/play: the sun energy is the look's" % preset_name)
		check(is_equal_approx(sun.light_volumetric_fog_energy, play.sun_shaft_energy), "%s/play: the sun shafts are the look's" % preset_name)
		check(is_equal_approx(sun.rotation_degrees.x, -play.sun_elevation), "%s/play: the sun elevation is the look's" % preset_name)
		check_eq(sun.directional_shadow_mode, preset.sun_shadow_mode, "%s: cascades follow the preset" % preset_name)
		check(is_equal_approx(sun.directional_shadow_split_1, preset.sun_shadow_split_1), "%s: the first cascade follows the preset" % preset_name)
	return true


func test_cinema_look_switches_the_out_of_match_effects_on_and_back() -> bool:
	if _graphics == null:
		check(false, "the Graphics autoload is registered")
		return true
	var env := _environment()
	var sun := _sun()
	for preset_name in PRESET_NAMES:
		_graphics.call(&"use", preset_name)
		_graphics.call(&"set_look", "play")
		var preset := _graphics.get(&"preset") as GraphicsPreset
		var before_energy := sun.light_energy
		_graphics.call(&"set_look", "cinema")
		var cinema := _graphics.get(&"look") as LookProfile
		check(_graphics.call(&"is_cinematic"), "%s: is_cinematic after set_look(cinema)" % preset_name)
		check_eq(env.volumetric_fog_enabled, preset.cinema_volumetric_fog, "%s/cinema: volumetric fog follows the cinema switch" % preset_name)
		check_eq(env.ssao_enabled, preset.cinema_ssao, "%s/cinema: SSAO follows the cinema switch" % preset_name)
		check_eq(env.sdfgi_enabled, preset.cinema_sdfgi, "%s/cinema: SDFGI follows the cinema switch" % preset_name)
		check(is_equal_approx(sun.light_energy, cinema.sun_energy), "%s/cinema: the sun takes the cinema energy" % preset_name)
		if preset.cinema_volumetric_fog:
			check(is_equal_approx(env.volumetric_fog_density, cinema.volumetric_fog_density), "%s/cinema: volumetric fog density is the cinema look's" % preset_name)
		check(is_equal_approx(sun.rotation_degrees.x, -(load((Graphics.LOOKS as Dictionary)["play"]) as LookProfile).sun_elevation), "%s/cinema: in a match the sun keeps the play elevation" % preset_name)
		_graphics.set(&"sun_free", true)
		_graphics.call(&"set_look", "cinema")
		check(is_equal_approx(sun.rotation_degrees.x, -cinema.sun_elevation), "%s/cinema: on the title screen (sun_free) the sun takes the cinema elevation" % preset_name)
		_graphics.set(&"sun_free", false)
		_graphics.call(&"set_look", "cinema")
		var world_env := _day.get_node("WorldEnvironment") as WorldEnvironment
		check_eq(world_env.camera_attributes != null, preset.cinema_dof_far, "%s/cinema: far-field blur follows the cinema switch" % preset_name)
		_graphics.call(&"set_look", "play")
		check(not _graphics.call(&"is_cinematic"), "%s: back to the play look" % preset_name)
		check(is_equal_approx(sun.light_energy, before_energy), "%s: the sun energy comes back" % preset_name)
		check(env.volumetric_fog_enabled == preset.volumetric_fog or is_zero_approx(env.volumetric_fog_sky_affect), "%s: the volumetric fog is already off the sky when it goes off" % preset_name)
		for frame in 5:
			await tree.process_frame
		check_eq(env.volumetric_fog_enabled, preset.volumetric_fog, "%s: volumetric fog comes back to the play switch" % preset_name)
		check_eq(world_env.camera_attributes != null, preset.dof_far, "%s: the far-field blur is the preset's again in play" % preset_name)
	return true


func test_timed_transition_reaches_the_cinema_look() -> bool:
	if _graphics == null:
		check(false, "the Graphics autoload is registered")
		return true
	_graphics.call(&"use", "high")
	_graphics.call(&"set_look", "play")
	var sun := _sun()
	var cinema := load((Graphics.LOOKS as Dictionary)["cinema"]) as LookProfile
	# A long move has not arrived after a couple of frames, and already holds the cinematic effects.
	_graphics.call(&"set_look", "cinema", 600.0)
	await tree.process_frame
	await tree.process_frame
	check(not is_equal_approx(sun.light_energy, cinema.sun_energy) or is_equal_approx((load((Graphics.LOOKS as Dictionary)["play"]) as LookProfile).sun_energy, cinema.sun_energy), "a timed transition does not jump at once")
	check(_graphics.call(&"is_cinematic"), "a move toward cinema already holds the out-of-match effects")
	# A short one ends on the cinema look.
	_graphics.call(&"set_look", "play")
	_graphics.call(&"set_look", "cinema", 0.2)
	var arrived: bool = await wait_until(func() -> bool: return is_equal_approx(sun.light_energy, cinema.sun_energy), 10.0)
	check(arrived, "the timed transition ends on the cinema look")
	_graphics.call(&"set_look", "play")
	return true


func test_plant_shaders_share_the_light_through_leaves() -> bool:
	var declared := RenderingServer.global_shader_parameter_get_list()
	for parameter in GLOBALS:
		check(declared.has(parameter), "global shader parameter %s is declared" % parameter)
	for path in PLANT_SHADERS:
		var code := FileAccess.get_file_as_string(path)
		check(code.contains("foliage_light.gdshaderinc"), "%s includes the shared light-through-leaves code" % path.get_file())
		check(code.contains("foliage_backlight("), "%s computes its BACKLIGHT with the view-dependent gain" % path.get_file())
		check(not code.contains("BACKLIGHT = transmission;"), "%s no longer sets a view-independent BACKLIGHT" % path.get_file())
	return true


func test_the_scene_marks_what_the_look_drives() -> bool:
	check(_day.get_node("WorldEnvironment").is_in_group(&"look_managed"), "the day environment is look_managed")
	check(_day.get_node("Sun").is_in_group(&"sun"), "the day sun is in the sun group")
	return true


func test_an_environment_the_look_does_not_manage_gets_no_volumetric_fog() -> bool:
	if _graphics == null:
		check(false, "the Graphics autoload is registered")
		return true
	for preset_name in PRESET_NAMES:
		for look_key in LOOK_NAMES:
			_graphics.call(&"use", preset_name)
			_graphics.call(&"set_look", look_key)
			var bare := WorldEnvironment.new()
			bare.environment = Environment.new()
			tree.root.add_child(bare)
			var preset := _graphics.get(&"preset") as GraphicsPreset
			var look := _graphics.get(&"look") as LookProfile
			check(not bare.environment.volumetric_fog_enabled, "%s/%s: a bare environment gets no volumetric fog (engine defaults make it milky)" % [preset_name, look_key])
			if preset.wants(&"sdfgi", look.cinematic):
				check(is_equal_approx(bare.environment.sdfgi_energy, look.sdfgi_energy), "%s/%s: a bare environment gets the look's SDFGI energy" % [preset_name, look_key])
			bare.queue_free()
	_graphics.call(&"use", "high")
	_graphics.call(&"set_look", "play")
	return true


func test_the_grading_lut_keeps_gold_brass_and_straw() -> bool:
	var image := Image.load_from_file(ProjectSettings.globalize_path("res://game/world/environment/spring_lut.png"))
	check(image != null, "the LUT strip loads")
	if image == null:
		return true
	var size := 32
	var checked := 0
	var worst := 0.0
	for z in size:
		for y in size:
			for x in size:
				var c := Color(float(x) / 31.0, float(y) / 31.0, float(z) / 31.0)
				if c.s < 0.3 or c.v < 0.35:
					continue
				var degrees := c.h * 360.0
				if degrees < 35.0 or degrees > 60.0:
					continue
				var out := image.get_pixel(z * size + x, y)
				var shift := absf(out.h * 360.0 - degrees)
				worst = maxf(worst, shift)
				checked += 1
	check(checked > 40, "the LUT check covers the golds (%d lattice colours)" % checked)
	check(worst <= 4.0, "the LUT moves the hue of golds, brass and straw (35 to 60 degrees) by %.1f degrees at most" % worst)
	var olive := Color.from_hsv(75.0 / 360.0, 0.6, 0.6)
	var strip_pixel := image.get_pixel(int(round(olive.b * 31.0)) * size + int(round(olive.r * 31.0)), int(round(olive.g * 31.0)))
	check(strip_pixel.h * 360.0 > 75.0 + 4.0, "the LUT still pushes olive (75 degrees) toward green")
	return true


func test_the_transition_runs_on_the_system_clock() -> bool:
	if _graphics == null:
		check(false, "the Graphics autoload is registered")
		return true
	_graphics.call(&"use", "high")
	_graphics.call(&"set_look", "play")
	var saved_scale := Engine.time_scale
	# Game time stopped: the move still goes on.
	Engine.time_scale = 0.0
	_graphics.call(&"set_look", "cinema", 0.4)
	check(float(_graphics.call(&"transition_weight")) < 0.5, "time_scale 0: a move that just started is not done")
	var done: bool = await wait_until(func() -> bool: return float(_graphics.call(&"transition_weight")) >= 1.0, 5.0)
	check(done, "time_scale 0: the move still arrives (real time)")
	# A slow motion changing in the middle of a move does not stretch or cut it short.
	_graphics.call(&"set_look", "play")
	Engine.time_scale = 1.0
	_graphics.call(&"set_look", "cinema", 600.0)
	await tree.process_frame
	Engine.time_scale = 0.2
	await tree.process_frame
	Engine.time_scale = 1.0
	await tree.process_frame
	check(float(_graphics.call(&"transition_weight")) < 0.01, "a time_scale change in the middle of a long move does not push it forward")
	Engine.time_scale = saved_scale
	_graphics.call(&"set_look", "play")
	return true


func test_effects_absent_from_one_end_fade_with_the_move() -> bool:
	if _graphics == null:
		check(false, "the Graphics autoload is registered")
		return true
	_graphics.call(&"use", "low")
	_graphics.call(&"set_look", "play")
	var preset := _graphics.get(&"preset") as GraphicsPreset
	# Low: SSAO and volumetric fog exist only in the cinematic set.
	check(preset.wants(&"ssao", true) and not preset.wants(&"ssao", false), "low: SSAO is a cinema-only effect (the test premise)")
	check(is_zero_approx(float(_graphics.call(&"effect_fade", &"ssao", false, true, 0.0))), "toward cinema, a cinema-only effect starts at zero strength")
	check(is_equal_approx(float(_graphics.call(&"effect_fade", &"ssao", false, true, 1.0)), 1.0), "toward cinema, it ends at full strength")
	check(is_equal_approx(float(_graphics.call(&"effect_fade", &"ssao", true, false, 0.0)), 1.0), "away from cinema, it starts at full strength")
	check(is_zero_approx(float(_graphics.call(&"effect_fade", &"ssao", true, false, 1.0))), "away from cinema, it ends at zero, before it is switched off")
	_graphics.call(&"use", "high")
	check(is_equal_approx(float(_graphics.call(&"effect_fade", &"ssao", false, true, 0.3)), 1.0), "high: an effect both ends share is not faded")
	_graphics.call(&"use", "low")
	# And through the real move: halfway through, the environment holds half the strength.
	var env := _environment()
	var cinema := load((Graphics.LOOKS as Dictionary)["cinema"]) as LookProfile
	_graphics.call(&"set_look", "cinema", 600.0)
	await tree.process_frame
	await tree.process_frame
	check(env.ssao_enabled, "low: the move toward cinema already runs SSAO")
	check(env.ssao_intensity < cinema.ssao_intensity * 0.05, "low: ... at almost no strength at the start of the move (%.3f)" % env.ssao_intensity)
	_graphics.call(&"set_look", "play")
	_graphics.call(&"use", "high")
	return true


func test_look_name_stays_a_key_after_a_look_made_in_code() -> bool:
	if _graphics == null:
		check(false, "the Graphics autoload is registered")
		return true
	_graphics.call(&"set_look", "play")
	var custom := (_graphics.get(&"look") as LookProfile).duplicate() as LookProfile
	custom.look_name = "made_in_code"
	_graphics.call(&"show_look", custom)
	check((Graphics.LOOKS as Dictionary).has(String(_graphics.get(&"look_name"))), "look_name is still a key of LOOKS after show_look")
	_graphics.call(&"set_look", String(_graphics.get(&"look_name")))
	check(not _graphics.call(&"is_cinematic"), "set_look(look_name) works after show_look")
	return true
