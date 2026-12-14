shader_type spatial;
#include "weapon_wear.gdshaderinc"
// First of the instance uniforms (see weapon_fade.gdshaderinc): dither_opacity is the first of this shader and of weapon_surface.
#include "weapon_fade.gdshaderinc"
// Painted face of the shields and of the pavise (phase 2b). The colours of an army and its blazon are parameters of
// the material: `army_color` (the field), `blazon_color` and `blazon_cell` (which of the 8 charges of the atlas) are
// INSTANCE uniforms, so that every shield of an army can have its own without a copy of the material
// (GeometryInstance3D.set_instance_shader_parameter; WeaponModel.set_army does it for the three levels of detail).
// The paint is thin: the wood grain and its relief show through, and it chips off the worn edges.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D blazon_atlas : hint_default_black, filter_linear_mipmap;
instance uniform vec4 army_color : source_color = vec4(0.2, 0.42, 0.9, 1.0);
instance uniform vec4 blazon_color : source_color = vec4(0.92, 0.9, 0.82, 1.0);
instance uniform float blazon_cell = 0.0;
uniform float paint_cover : hint_range(0.0, 1.0) = 0.9;
uniform float blazon_size : hint_range(0.1, 1.5) = 0.58;
uniform vec2 blazon_offset = vec2(0.0, 0.05);
uniform float blazon_strength : hint_range(0.0, 1.0) = 1.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.7;

void fragment() {
	vec3 wood = texture(albedo_tex, UV).rgb;
	vec3 orm = texture(orm_tex, UV).rgb;
	float luma = dot(wood, vec3(0.3, 0.59, 0.11));
	vec3 paint = army_color.rgb * mix(1.0, clamp(luma * 1.7, 0.5, 1.3), 0.4);
	// Charge: the atlas cell, centred on the face (UV2 spans the silhouette of the shield).
	vec2 local = (UV2 - vec2(0.5) - blazon_offset) / blazon_size + vec2(0.5);
	float inside = step(0.0, local.x) * step(local.x, 1.0) * step(0.0, local.y) * step(local.y, 1.0);
	vec2 cell = vec2(mod(floor(blazon_cell + 0.5), 4.0), floor((floor(blazon_cell + 0.5)) / 4.0));
	vec2 atlas_uv = (cell + clamp(local, vec2(0.004), vec2(0.996))) / vec2(4.0, 2.0);
	float mask = texture(blazon_atlas, atlas_uv).r * inside * blazon_strength;
	vec3 charge = blazon_color.rgb * mix(1.0, clamp(luma * 1.7, 0.6, 1.2), 0.4);
	vec3 col = mix(paint, charge, mask);
	float rough = clamp(orm.g * 0.7 + 0.25, 0.2, 1.0);
	float metal = 0.0;
	float breakup = texture(orm_tex, UV * 3.1 + vec2(0.13, 0.41)).g;
	// Chipped paint: the bare wood shows where the edge wear is strong and the noise agrees.
	float chip = smoothstep(0.45, 0.7, COLOR.g * (0.5 + 1.2 * breakup)) * (1.0 - paint_cover * 0.5);
	col = mix(col, wood * vec3(0.9, 0.85, 0.75), clamp(chip, 0.0, 1.0));
	wear_apply(col, rough, metal, vec3(COLOR.r, COLOR.g * 0.45, COLOR.b), breakup);
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	AO = mix(1.0, COLOR.r, ao_strength);
	AO_LIGHT_AFFECT = 0.45;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	// Proximity fade and the opacity of this shield (weapon_fade.gdshaderinc): hashed alpha, opaque pass.
	ALPHA = fade_alpha(length(VERTEX));
	ALPHA_HASH_SCALE = 1.0;
}
