extends Node
## Autoload "Graphics": applies the chosen GraphicsPreset (what the machine can afford)
## and the chosen LookProfile (how the image looks) to every scene as its nodes enter
## the tree (viewport, WorldEnvironment, sun, grass), so maps do not carry quality
## settings. The preset is chosen with --graphics low|high on the command line until the
## settings menu exists, the look with --look play|cinema (or by code, see set_look()).
## --graphics-set and --look-set override single fields, to measure or debug one feature:
##   --graphics-set sdfgi=false,ssao=false     --look-set volumetric_fog_density=0.004
##
## Which nodes the look drives: a WorldEnvironment in the group "look_managed" (its
## environment and camera attributes) and a DirectionalLight3D in the group "sun". Other
## environments (tests, showcases) get the preset's shadows, anti-aliasing, SSAO, SSIL, glow
## and SDFGI (with the look's SDFGI energy), but never the volumetric fog: its density and
## length belong to the look, and the engine's defaults make a milky fog.

signal preset_changed(preset: GraphicsPreset)
## Emitted when the look changes: at once, or when a timed transition has ended.
signal look_changed(look: LookProfile)

const PRESETS: Dictionary[String, String] = {
	"low": "res://game/data/graphics/low.tres",
	"high": "res://game/data/graphics/high.tres",
}
const DEFAULT_PRESET := "high"
## The two looks of the map, strong "cinema" for what is not a match.
const LOOKS: Dictionary[String, String] = {
	"play": "res://game/data/graphics/looks/spring_play.tres",
	"cinema": "res://game/data/graphics/looks/spring_cinema.tres",
}
const DEFAULT_LOOK := "play"
const GROUP_LOOK_MANAGED := &"look_managed"
const GROUP_SUN := &"sun"
## Frames between taking the volumetric fog off the sky and switching it off.
const FOG_OFF_FRAMES := 3

var preset: GraphicsPreset
## The look being shown (halfway between two while a transition runs).
var look: LookProfile
## Key (in LOOKS) of the last look asked for by name: what `set_look()` takes back.
var look_name := DEFAULT_LOOK
## True when the sun may take the elevation of the shown look. False (the default): the sun
## keeps the elevation of the play look, so that a slow motion or a free camera in a match
## never moves it. The title screen sets it before it moves to the cinema look (and unsets
## it when it leaves). Command line: --sun-free.
var sun_free := false

var _look_overrides := ""
var _transition_from: LookProfile
var _transition_to: LookProfile
var _transition_start_usec := 0
var _transition_length := 0.0
var _play_sun_elevation := -1.0
var _environments: Array[WorldEnvironment] = []
var _suns: Array[DirectionalLight3D] = []
var _dof_attributes := CameraAttributesPractical.new()
var _sun_direction := Vector3.ZERO
## 0 with the sun below the horizon, 1 above it: the extra glow of leaves seen against the sun
## (a lobe around the sun's direction, whatever light reaches the leaf) fades out at dusk, so
## that a torch does not make the foliage shine when the camera looks where the sun was.
var _sun_up := 1.0
## Environments whose volumetric fog is on its way out: environment -> process frame to switch it off at.
var _fog_off_due: Dictionary[Environment, int] = {}


func _enter_tree() -> void:
	# A look move runs on the system clock, not on the game's: through a pause and a slow motion
	# (Engine.time_scale), the case it is made for.
	process_mode = Node.PROCESS_MODE_ALWAYS
	sun_free = OS.get_cmdline_user_args().has("--sun-free")
	var wanted := _arg("--graphics", DEFAULT_PRESET)
	if not PRESETS.has(wanted):
		push_warning("unknown graphics preset '%s', using '%s'" % [wanted, DEFAULT_PRESET])
		wanted = DEFAULT_PRESET
	preset = load(PRESETS[wanted])
	preset = _with_overrides(preset, _arg("--graphics-set", "")) as GraphicsPreset
	var wanted_look := _arg("--look", DEFAULT_LOOK)
	if not LOOKS.has(wanted_look):
		push_warning("unknown look '%s', using '%s'" % [wanted_look, DEFAULT_LOOK])
		wanted_look = DEFAULT_LOOK
	look_name = wanted_look
	_look_overrides = _arg("--look-set", "")
	look = _load_look(look_name)
	_apply_global()
	_apply_shader_globals()
	get_tree().node_added.connect(_on_node_added)


func _process(_delta: float) -> void:
	_switch_off_due_fog()
	if _transition_to != null:
		var weight := transition_weight()
		if weight >= 1.0:
			look = _transition_to
			_transition_from = null
			_transition_to = null
			_apply_look_everywhere()
			look_changed.emit(look)
		else:
			var eased := smoothstep(0.0, 1.0, weight)
			look = LookProfile.blend(_transition_from, _transition_to, eased)
			_fade_effects(look, eased)
			_apply_look_everywhere()
	_follow_sun()


## How far the running look move is (0 to 1, on the system clock); 1 when none runs.
func transition_weight() -> float:
	if _transition_to == null:
		return 1.0
	var elapsed := float(Time.get_ticks_usec() - _transition_start_usec) / 1000000.0
	return clampf(elapsed / maxf(_transition_length, 0.001), 0.0, 1.0)


## During a move between a match look and a cinematic one, the effects that only one end
## uses stay on for the whole move (the blend is `cinematic` at either end), so their
## strength goes up from zero, or down to zero, with the move: nothing pops on or off.
func effect_fade(effect: StringName, from_cinematic: bool, to_cinematic: bool, weight: float) -> float:
	var on_from := preset.wants(effect, from_cinematic)
	var on_to := preset.wants(effect, to_cinematic)
	if on_from and not on_to:
		return 1.0 - weight
	if on_to and not on_from:
		return weight
	return 1.0


func _fade_effects(blended: LookProfile, weight: float) -> void:
	var from_c := _transition_from.cinematic
	var to_c := _transition_to.cinematic
	if from_c == to_c:
		return
	blended.ssao_intensity *= effect_fade(&"ssao", from_c, to_c, weight)
	blended.ssil_intensity *= effect_fade(&"ssil", from_c, to_c, weight)
	blended.sdfgi_energy *= effect_fade(&"sdfgi", from_c, to_c, weight)
	var fog := effect_fade(&"volumetric_fog", from_c, to_c, weight)
	blended.volumetric_fog_density *= fog
	blended.volumetric_fog_sky_affect *= fog
	blended.sun_shaft_energy *= fog
	blended.dof_amount *= effect_fade(&"dof_far", from_c, to_c, weight)


## Turning the volumetric fog off while it still touches the sky shows one frame of a brighter
## sky (measured: +30 levels for one frame). Its effect on the sky is taken to zero first, and
## the fog goes off a few frames later.
func _set_volumetric_fog(env: Environment, on: bool) -> void:
	if on:
		_fog_off_due.erase(env)
		env.volumetric_fog_enabled = true
	elif env.volumetric_fog_enabled and not _fog_off_due.has(env):
		env.volumetric_fog_sky_affect = 0.0
		_fog_off_due[env] = Engine.get_process_frames() + FOG_OFF_FRAMES


func _switch_off_due_fog() -> void:
	if _fog_off_due.is_empty():
		return
	for env in _fog_off_due.keys():
		if Engine.get_process_frames() >= _fog_off_due[env]:
			env.volumetric_fog_enabled = false
			_fog_off_due.erase(env)


## Switches preset and reconfigures what is already in the tree.
func use(preset_name: String) -> void:
	if not PRESETS.has(preset_name):
		push_error("unknown graphics preset '%s'" % preset_name)
		return
	preset = load(PRESETS[preset_name])
	_reapply_preset()


## Changes single fields of the current preset ("sdfgi=false,ssao=false") and reconfigures
## the scene, as --graphics-set does at start: for a bench that measures one effect at a
## time without restarting. `use()` goes back to the stock preset.
func override_preset(spec: String) -> void:
	preset = _with_overrides(preset, spec) as GraphicsPreset
	_reapply_preset()


## Same for the fields of the look being shown ("fog_density=0.002").
func override_look(spec: String) -> void:
	show_look(_with_overrides(look, spec) as LookProfile)


func _reapply_preset() -> void:
	_apply_global()
	for node in get_tree().root.find_children("*", "", true, false):
		_configure(node)
	_apply_look_everywhere()
	preset_changed.emit(preset)


## Switches to the look `key` ("play", "cinema"): at once, or over `seconds` of real time (the
## numbers and colours are blended, the effects of the preset switch on at the start of
## a move toward a cinematic look and off at the end of a move away from it).
## This is the call for the title screen, a slow motion or a free camera.
func set_look(key: String, seconds := 0.0) -> void:
	if not LOOKS.has(key):
		push_error("unknown look '%s'" % key)
		return
	var target := _load_look(key)
	look_name = key
	if seconds <= 0.0:
		_transition_from = null
		_transition_to = null
		look = target
		_apply_look_everywhere()
		look_changed.emit(look)
		return
	_transition_from = look
	_transition_to = target
	_transition_start_usec = Time.get_ticks_usec()
	_transition_length = seconds


## Shows `profile` as the look (a look made in code, or a copy being tuned), at once. Its
## `cinematic` flag selects the set of effects of the preset, as for the named looks.
func show_look(profile: LookProfile) -> void:
	_transition_from = null
	_transition_to = null
	look = profile
	_apply_look_everywhere()
	look_changed.emit(look)


## True while the look shown (or the one being reached) uses the out-of-match effects.
func is_cinematic() -> bool:
	return look != null and look.cinematic


func _load_look(key: String) -> LookProfile:
	var loaded := load(LOOKS[key]) as LookProfile
	return _with_overrides(loaded, _look_overrides) as LookProfile


## `resource` itself, or a copy with the fields of `spec` ("field=value,field=value") set.
func _with_overrides(resource: Resource, spec: String) -> Resource:
	if spec.is_empty():
		return resource
	var copy := resource.duplicate()
	for pair in spec.split(",", false):
		var field := pair.get_slice("=", 0)
		if pair.get_slice_count("=") != 2 or not field in copy:
			push_warning("ignored override '%s'" % pair)
			continue
		copy.set(field, str_to_var(pair.get_slice("=", 1)))
		print("override: %s = %s" % [field, copy.get(field)])
	return copy


## Settings of the rendering server that are global, not per environment.
func _apply_global() -> void:
	RenderingServer.directional_shadow_atlas_set_size(preset.directional_shadow_size, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(preset.soft_shadow_quality)
	RenderingServer.environment_set_ssao_quality(preset.ssao_quality, preset.ssao_half_size, preset.ssao_adaptive_target, preset.ssao_blur_passes, preset.ssao_fadeout_from, preset.ssao_fadeout_to)
	RenderingServer.environment_set_ssil_quality(preset.ssil_quality, preset.ssil_half_size, preset.ssil_adaptive_target, preset.ssil_blur_passes, preset.ssil_fadeout_from, preset.ssil_fadeout_to)
	RenderingServer.environment_set_sdfgi_ray_count(preset.sdfgi_ray_count)
	RenderingServer.environment_set_sdfgi_frames_to_converge(preset.sdfgi_frames_to_converge)
	RenderingServer.environment_set_sdfgi_frames_to_update_light(preset.sdfgi_frames_to_update_light)
	RenderingServer.environment_set_volumetric_fog_volume_size(preset.volumetric_fog_volume_size, preset.volumetric_fog_volume_depth)
	RenderingServer.environment_set_volumetric_fog_filter_active(preset.volumetric_fog_filter)
	RenderingServer.camera_attributes_set_dof_blur_quality(preset.dof_quality, preset.dof_use_jitter)


## Shader globals of the plants: the gain of the light crossing leaves and blades.
func _apply_shader_globals() -> void:
	RenderingServer.global_shader_parameter_set(&"foliage_backlight_gain", look.foliage_backlight_gain * _sun_up)
	RenderingServer.global_shader_parameter_set(&"foliage_backlight_power", look.foliage_backlight_power)


func _on_node_added(node: Node) -> void:
	if node is WorldEnvironment:
		var world_env := node as WorldEnvironment
		_environments.append(world_env)
		world_env.tree_exiting.connect(_forget_environment.bind(world_env), CONNECT_ONE_SHOT)
	elif node is DirectionalLight3D:
		var sun := node as DirectionalLight3D
		_suns.append(sun)
		sun.tree_exiting.connect(_forget_sun.bind(sun), CONNECT_ONE_SHOT)
	_configure(node)


func _configure(node: Node) -> void:
	if node is WorldEnvironment:
		_configure_world_environment(node as WorldEnvironment)
	elif node is DirectionalLight3D:
		_configure_sun(node as DirectionalLight3D)
	elif node is Terrain3D:
		var material := (node as Terrain3D).material
		if material != null and material.dual_scaling_enabled != preset.terrain_dual_scaling:
			material.dual_scaling_enabled = preset.terrain_dual_scaling
	elif node is GrassField:
		var grass := node as GrassField
		grass.set_density(preset.grass_spacing, preset.grass_grid)


func _forget_environment(world_env: WorldEnvironment) -> void:
	_environments.erase(world_env)


func _forget_sun(sun: DirectionalLight3D) -> void:
	_suns.erase(sun)


func _apply_look_everywhere() -> void:
	for world_env in _environments:
		_configure_world_environment(world_env)
	for sun in _suns:
		_configure_sun(sun)
	_apply_shader_globals()
	_follow_sun(true)


func _configure_world_environment(world_env: WorldEnvironment) -> void:
	if world_env.environment != null:
		_configure_environment(world_env.environment, world_env.is_in_group(GROUP_LOOK_MANAGED))
	if world_env.is_in_group(GROUP_LOOK_MANAGED):
		_configure_camera_attributes(world_env)
	_configure_viewport(world_env.get_viewport())


func _configure_sun(sun: DirectionalLight3D) -> void:
	sun.directional_shadow_max_distance = preset.sun_shadow_distance
	sun.directional_shadow_mode = preset.sun_shadow_mode
	sun.directional_shadow_split_1 = preset.sun_shadow_split_1
	sun.directional_shadow_split_2 = preset.sun_shadow_split_2
	sun.directional_shadow_split_3 = preset.sun_shadow_split_3
	if not sun.is_in_group(GROUP_SUN):
		return
	sun.light_energy = look.sun_energy
	sun.light_color = look.sun_color
	sun.light_angular_distance = look.sun_angular_distance * preset.sun_penumbra_scale
	sun.shadow_blur = look.sun_shadow_blur
	sun.shadow_bias = look.sun_shadow_bias
	sun.shadow_normal_bias = look.sun_shadow_normal_bias
	sun.light_volumetric_fog_energy = look.sun_shaft_energy
	sun.rotation_degrees.x = -(look.sun_elevation if sun_free else _play_elevation())


## Elevation of the sun in a match: the one of the play look.
func _play_elevation() -> float:
	if _play_sun_elevation < 0.0:
		_play_sun_elevation = (load(LOOKS["play"]) as LookProfile).sun_elevation
	return _play_sun_elevation


func _configure_environment(env: Environment, managed: bool) -> void:
	var cinematic := look.cinematic
	env.ssao_enabled = preset.wants(&"ssao", cinematic)
	env.ssil_enabled = preset.wants(&"ssil", cinematic)
	env.glow_enabled = preset.glow
	var gi := preset.wants(&"sdfgi", cinematic)
	env.sdfgi_enabled = gi
	if gi:
		env.sdfgi_cascades = preset.sdfgi_cascades
		env.sdfgi_min_cell_size = preset.sdfgi_min_cell_size
		env.sdfgi_use_occlusion = preset.sdfgi_use_occlusion
		env.sdfgi_y_scale = preset.sdfgi_y_scale
		if not managed:
			env.sdfgi_energy = look.sdfgi_energy
	# Volumetric fog only where the look sets its density and length.
	var fog := managed and preset.wants(&"volumetric_fog", cinematic)
	if managed:
		_set_volumetric_fog(env, fog)
	if fog:
		env.volumetric_fog_temporal_reprojection_enabled = preset.volumetric_fog_reprojection
		env.volumetric_fog_temporal_reprojection_amount = preset.volumetric_fog_reprojection_amount
	if env.sky != null:
		env.sky.radiance_size = preset.sky_radiance_size
		env.sky.process_mode = preset.sky_process_mode
		if env.sky.sky_material is ShaderMaterial:
			var sky_mat := env.sky.sky_material as ShaderMaterial
			sky_mat.set_shader_parameter(&"cloud_steps", preset.sky_cloud_steps)
			sky_mat.set_shader_parameter(&"cloud_octaves", preset.sky_cloud_octaves)
	if env.adjustment_color_correction != null and not env.has_meta(&"_base_lut"):
		env.set_meta(&"_base_lut", env.adjustment_color_correction)
	if not preset.color_grading:
		env.adjustment_color_correction = null
	elif managed and look.color_correction != null:
		env.adjustment_color_correction = look.color_correction
	elif env.has_meta(&"_base_lut"):
		env.adjustment_color_correction = env.get_meta(&"_base_lut") as Texture
	if managed:
		_apply_look_to_environment(env, gi, fog)


func _apply_look_to_environment(env: Environment, gi: bool, fog: bool) -> void:
	env.adjustment_enabled = true
	env.tonemap_exposure = look.tonemap_exposure
	env.tonemap_agx_white = look.tonemap_agx_white
	env.tonemap_agx_contrast = look.tonemap_agx_contrast
	env.adjustment_brightness = look.adjustment_brightness
	env.adjustment_contrast = look.adjustment_contrast
	env.adjustment_saturation = look.adjustment_saturation
	env.glow_intensity = look.glow_intensity
	env.glow_bloom = look.glow_bloom
	env.glow_strength = look.glow_strength
	env.glow_hdr_threshold = look.glow_hdr_threshold
	env.glow_hdr_scale = look.glow_hdr_scale
	env.fog_density = look.fog_density
	env.fog_light_color = look.fog_light_color
	env.fog_light_energy = look.fog_light_energy
	env.fog_sun_scatter = look.fog_sun_scatter
	env.fog_aerial_perspective = look.fog_aerial_perspective
	env.fog_sky_affect = look.fog_sky_affect
	env.fog_height = look.fog_height
	env.fog_height_density = look.fog_height_density
	env.ambient_light_energy = look.ambient_energy
	env.ambient_light_sky_contribution = look.ambient_sky_contribution
	env.ssao_radius = look.ssao_radius
	env.ssao_intensity = look.ssao_intensity
	env.ssao_power = look.ssao_power
	env.ssao_detail = look.ssao_detail
	env.ssao_light_affect = look.ssao_light_affect
	env.ssao_ao_channel_affect = look.ssao_ao_channel_affect
	env.ssil_radius = look.ssil_radius
	env.ssil_intensity = look.ssil_intensity
	env.ssil_sharpness = look.ssil_sharpness
	env.ssil_normal_rejection = look.ssil_normal_rejection
	if gi:
		env.sdfgi_energy = look.sdfgi_energy
		env.sdfgi_bounce_feedback = look.sdfgi_bounce_feedback
		env.sdfgi_normal_bias = look.sdfgi_normal_bias
		env.sdfgi_probe_bias = look.sdfgi_probe_bias
	if fog:
		env.volumetric_fog_density = look.volumetric_fog_density
		env.volumetric_fog_albedo = look.volumetric_fog_albedo
		env.volumetric_fog_anisotropy = look.volumetric_fog_anisotropy
		env.volumetric_fog_length = look.volumetric_fog_length
		env.volumetric_fog_ambient_inject = look.volumetric_fog_ambient_inject
		env.volumetric_fog_gi_inject = look.volumetric_fog_gi_inject
		env.volumetric_fog_sky_affect = look.volumetric_fog_sky_affect


## Far-field blur of the camera, only when the preset allows it for this look. The
## scene's own camera attributes, if it has any, are left alone.
func _configure_camera_attributes(world_env: WorldEnvironment) -> void:
	var existing := world_env.camera_attributes
	if existing != null and existing != _dof_attributes:
		return
	if not preset.wants(&"dof_far", look.cinematic):
		world_env.camera_attributes = null
		return
	_dof_attributes.dof_blur_far_enabled = true
	_dof_attributes.dof_blur_far_distance = look.dof_far_distance
	_dof_attributes.dof_blur_far_transition = look.dof_far_transition
	_dof_attributes.dof_blur_amount = look.dof_amount
	world_env.camera_attributes = _dof_attributes


func _configure_viewport(viewport: Viewport) -> void:
	if viewport == null:
		return
	# FSR 2 (a render scale below 1) brings its own temporal anti-aliasing: TAA and FXAA stay off.
	var upscaled := preset.render_scale < 1.0
	var temporal := preset.wants(&"taa", look.cinematic) and not upscaled
	viewport.use_taa = temporal
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if preset.fxaa and not temporal and not upscaled else Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_debanding = preset.debanding
	viewport.mesh_lod_threshold = preset.mesh_lod_threshold
	viewport.scaling_3d_scale = preset.render_scale
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if upscaled else Viewport.SCALING_3D_MODE_BILINEAR


## Tells the plant shaders where the sun is (global `sun_direction`, pointing toward it)
## when it moved. `force` sends it anyway.
func _follow_sun(force := false) -> void:
	for sun in _suns:
		if not sun.is_in_group(GROUP_SUN) or not sun.is_inside_tree():
			continue
		var toward_sun := sun.global_basis.z
		if force or not toward_sun.is_equal_approx(_sun_direction):
			_sun_direction = toward_sun
			_sun_up = smoothstep(0.0, 0.12, toward_sun.y)
			RenderingServer.global_shader_parameter_set(&"sun_direction", toward_sun)
			RenderingServer.global_shader_parameter_set(&"foliage_backlight_gain", look.foliage_backlight_gain * _sun_up)
		return


func _arg(flag: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback
