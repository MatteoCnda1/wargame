class_name LookProfile
extends Resource
## The artistic side of the rendering of a map: tonemapper, grading, fog, sun, ambient
## light and the strength of every screen-space effect. A GraphicsPreset says what the
## machine can afford (which effects exist, at which quality); a LookProfile says how the
## image should look. The Graphics autoload applies both to the environment, the sun and
## the camera attributes of the scene.
##
## Two looks exist for each map: "play" (light: the enemies must stay readable) and
## "cinema" (strong: title screen, slow motion, free camera), see Graphics.set_look().
## Everything is data: no value lives in the code (docs/TECH.md §3, "Lumière et rendu").

@export var look_name := ""
## Which set of effects of the GraphicsPreset this look may use: false the in-match set
## (ssao, ssil, sdfgi, volumetric_fog, depth_of_field), true the out-of-match set
## (cinema_* fields), allowed to be heavier because nothing else runs on the screen.
@export var cinematic := false

@export_group("Tonemap and grading")
@export var tonemap_exposure := 1.0
## AgX white point and contrast (Environment.tonemap_agx_*).
@export var tonemap_agx_white := 16.29
@export var tonemap_agx_contrast := 1.25
@export var adjustment_brightness := 1.0
@export var adjustment_contrast := 1.03
@export var adjustment_saturation := 1.05
## 3D grading texture (LUT) of this look; empty keeps the scene's own.
@export var color_correction: Texture

@export_group("Glow")
@export var glow_intensity := 0.4
@export var glow_bloom := 0.03
@export var glow_strength := 1.0
@export var glow_hdr_threshold := 1.0
@export var glow_hdr_scale := 2.0

@export_group("Fog")
## Distance fog (aerial perspective): the haze of far hills.
@export var fog_density := 0.00055
@export var fog_light_color := Color(0.68, 0.74, 0.82)
@export var fog_light_energy := 1.0
@export var fog_sun_scatter := 0.16
@export_range(0.0, 1.0, 0.01) var fog_aerial_perspective := 0.85
@export_range(0.0, 1.0, 0.01) var fog_sky_affect := 0.2
## Ground mist: density below `fog_height` metres (0 density = off). `fog_height` is an
## altitude, the map's low ground being about 0 m.
@export var fog_height := 0.0
@export var fog_height_density := 0.0

@export_group("Volumetric fog and sun shafts")
@export var volumetric_fog_density := 0.0015
@export var volumetric_fog_albedo := Color(1.0, 1.0, 1.0)
## Forward scattering: the closer to 1, the stronger the glare toward the sun.
@export_range(-0.9, 0.9, 0.01) var volumetric_fog_anisotropy := 0.3
@export var volumetric_fog_length := 200.0
@export_range(0.0, 1.0, 0.01) var volumetric_fog_ambient_inject := 0.0
@export_range(0.0, 1.0, 0.01) var volumetric_fog_gi_inject := 1.0
@export_range(0.0, 1.0, 0.01) var volumetric_fog_sky_affect := 1.0
## How much of the sun is scattered by the volumetric fog (the sun shafts): the sun's
## `light_volumetric_fog_energy`.
@export var sun_shaft_energy := 1.0

@export_group("Sun and ambient")
@export var sun_energy := 1.2
@export var sun_color := Color(1.0, 0.96, 0.9)
## Angular size of the sun in degrees: widens the penumbra of the shadows with the
## distance from the caster (the real sun is 0.5).
@export_range(0.0, 5.0, 0.05) var sun_angular_distance := 0.0
@export var sun_shadow_blur := 1.5
@export var sun_shadow_bias := 0.1
@export var sun_shadow_normal_bias := 2.0
## Sun elevation above the horizon in degrees. The direction around the vertical axis
## stays the scene's own.
## Height of the sun above the horizon (degrees). Only the title screen may move it:
## see Graphics.sun_free; in a match the sun keeps the elevation of the play look.
@export_range(5.0, 89.0, 0.5) var sun_elevation := 38.0
@export var ambient_energy := 1.0
@export_range(0.0, 1.0, 0.01) var ambient_sky_contribution := 1.0

@export_group("Screen-space occlusion and light")
@export var ssao_radius := 1.5
@export var ssao_intensity := 1.6
@export var ssao_power := 1.5
@export var ssao_detail := 0.5
@export_range(0.0, 1.0, 0.01) var ssao_light_affect := 0.0
@export_range(0.0, 1.0, 0.01) var ssao_ao_channel_affect := 0.0
@export var ssil_radius := 5.0
@export var ssil_intensity := 1.0
@export var ssil_sharpness := 0.98
@export var ssil_normal_rejection := 1.0

@export_group("Global illumination")
@export var sdfgi_energy := 1.0
@export_range(0.0, 2.0, 0.05) var sdfgi_bounce_feedback := 0.5
@export var sdfgi_normal_bias := 1.1
@export var sdfgi_probe_bias := 1.1

@export_group("Depth of field")
## Blur of the far distance only (never the near field): the enemies must stay sharp.
@export var dof_far_distance := 150.0
@export var dof_far_transition := 100.0
@export var dof_amount := 0.1

@export_group("Light through leaves and grass")
## Gain of the light that crosses leaves and grass blades when the camera looks toward
## the sun (shader global `foliage_backlight_gain`); 0 leaves the plain transmission.
@export var foliage_backlight_gain := 2.0
## Sharpness of that gain around the sun direction (shader global
## `foliage_backlight_power`): higher is a narrower glare.
@export var foliage_backlight_power := 3.0


## A look between `a` and `b`: numbers and colours are interpolated, the rest switches
## halfway.
static func blend(a: LookProfile, b: LookProfile, weight: float) -> LookProfile:
	var result := a.duplicate() as LookProfile
	for property in a.get_property_list():
		if not (property["usage"] & PROPERTY_USAGE_STORAGE):
			continue
		var key: StringName = property["name"]
		if key == &"script" or key == &"resource_path" or key == &"resource_name":
			continue
		var from: Variant = a.get(key)
		var to: Variant = b.get(key)
		if key == &"cinematic":
			# The heavier effects stay on for the whole move, toward and away from cinema.
			result.set(key, bool(from) or bool(to))
			continue
		match typeof(from):
			TYPE_FLOAT:
				result.set(key, lerpf(from, to, weight))
			TYPE_COLOR:
				result.set(key, (from as Color).lerp(to, weight))
			_:
				result.set(key, to if weight >= 0.5 else from)
	return result
