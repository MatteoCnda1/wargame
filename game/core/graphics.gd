extends Node
## Autoload "Graphics": applies the chosen GraphicsPreset to every scene as its
## nodes enter the tree (viewport, WorldEnvironment, sun, grass), so maps do not
## carry quality settings. Chosen with --graphics low|high on the command line
## until the settings menu exists. --graphics-set overrides single fields, to
## measure or debug one feature: --graphics-set sdfgi=false,ssao=false

signal preset_changed(preset: GraphicsPreset)

const PRESETS: Dictionary[String, String] = {
	"low": "res://game/data/graphics/low.tres",
	"high": "res://game/data/graphics/high.tres",
}
const DEFAULT_PRESET := "high"

## SDFGI indirect light multiplier. The coarse cascades (up to 12.8 m cells) turn
## thin trunks and branches into solid columns, which over-darkens forest floors
## even with the foliage left out of the voxelization (see foliage.gdshader).
## Measured on battle_01: forest floor +1.2 luminance, open ground +0.6, caves 0.
const SDFGI_ENERGY := 1.25

var preset: GraphicsPreset


func _enter_tree() -> void:
	var wanted := _arg("--graphics", DEFAULT_PRESET)
	if not PRESETS.has(wanted):
		push_warning("unknown graphics preset '%s', using '%s'" % [wanted, DEFAULT_PRESET])
		wanted = DEFAULT_PRESET
	preset = load(PRESETS[wanted])
	_apply_overrides(_arg("--graphics-set", ""))
	_apply_global()
	get_tree().node_added.connect(_configure)


## Switches preset and reconfigures what is already in the tree.
func use(preset_name: String) -> void:
	if not PRESETS.has(preset_name):
		push_error("unknown graphics preset '%s'" % preset_name)
		return
	preset = load(PRESETS[preset_name])
	_apply_global()
	for node in get_tree().root.find_children("*", "", true, false):
		_configure(node)
	preset_changed.emit(preset)


func _apply_overrides(spec: String) -> void:
	if spec.is_empty():
		return
	preset = preset.duplicate()
	for pair in spec.split(",", false):
		var field := pair.get_slice("=", 0)
		if pair.get_slice_count("=") != 2 or not field in preset:
			push_warning("ignored graphics override '%s'" % pair)
			continue
		preset.set(field, str_to_var(pair.get_slice("=", 1)))
		print("graphics override: %s = %s" % [field, preset.get(field)])


func _apply_global() -> void:
	RenderingServer.directional_shadow_atlas_set_size(preset.directional_shadow_size, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(preset.soft_shadow_quality)


func _configure(node: Node) -> void:
	if node is WorldEnvironment:
		var world_env := node as WorldEnvironment
		if world_env.environment != null:
			_configure_environment(world_env.environment)
		_configure_viewport(world_env.get_viewport())
	elif node is DirectionalLight3D:
		var sun := node as DirectionalLight3D
		sun.directional_shadow_max_distance = preset.sun_shadow_distance
		sun.directional_shadow_mode = preset.sun_shadow_mode
	elif node is GrassField:
		var grass := node as GrassField
		grass.instance_spacing = preset.grass_spacing
		grass.grid_width = preset.grass_grid


func _configure_environment(env: Environment) -> void:
	env.ssao_enabled = preset.ssao
	env.ssil_enabled = preset.ssil
	env.glow_enabled = preset.glow
	env.sdfgi_enabled = preset.sdfgi
	if preset.sdfgi:
		# The map is 1 km wide: larger cells and more cascades than the default
		# reach the far hills; occlusion limits light leaking into the caves.
		env.sdfgi_cascades = 6
		env.sdfgi_min_cell_size = 0.4
		env.sdfgi_use_occlusion = true
		env.sdfgi_energy = SDFGI_ENERGY
	env.volumetric_fog_enabled = preset.volumetric_fog
	if preset.volumetric_fog:
		env.volumetric_fog_density = preset.volumetric_fog_density
		env.volumetric_fog_length = 200.0
		env.volumetric_fog_anisotropy = 0.3
	if env.sky != null:
		env.sky.radiance_size = preset.sky_radiance_size
		env.sky.process_mode = preset.sky_process_mode
		if env.sky.sky_material is ShaderMaterial:
			var sky_mat := env.sky.sky_material as ShaderMaterial
			sky_mat.set_shader_parameter(&"cloud_steps", preset.sky_cloud_steps)
			sky_mat.set_shader_parameter(&"cloud_octaves", preset.sky_cloud_octaves)
	if env.adjustment_color_correction != null and not env.has_meta(&"_base_lut"):
		env.set_meta(&"_base_lut", env.adjustment_color_correction)
	if preset.color_grading and env.has_meta(&"_base_lut"):
		env.adjustment_color_correction = env.get_meta(&"_base_lut") as Texture
	elif not preset.color_grading:
		env.adjustment_color_correction = null


func _configure_viewport(viewport: Viewport) -> void:
	if viewport == null:
		return
	viewport.use_taa = preset.taa
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if preset.fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.mesh_lod_threshold = preset.mesh_lod_threshold
	viewport.scaling_3d_scale = preset.render_scale
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if preset.render_scale < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR


func _arg(flag: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else fallback
