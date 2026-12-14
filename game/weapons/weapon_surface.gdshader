shader_type spatial;
#include "weapon_wear.gdshaderinc"
#include "weapon_fade.gdshaderinc"
// PBR surface of the modelled weapons (phase 2b): albedo, OpenGL normal map and an ORM map (G roughness, B metalness; the
// occlusion comes from the vertices), plus the wear baked per vertex (weapon_wear.gdshaderinc). One shared material
// (.tres in assets/models/weapons/materials/) per kind of material, tuned by the parameters below.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float roughness_scale : hint_range(0.0, 2.0) = 1.0;
uniform float metallic_scale : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb * tint.rgb;
	vec3 orm = texture(orm_tex, UV).rgb;
	float rough = clamp(orm.g * roughness_scale, 0.03, 1.0);
	float metal = orm.b * metallic_scale;
	float breakup = texture(orm_tex, UV * 3.7 + vec2(0.31, 0.17)).g;
	wear_apply(base, rough, metal, COLOR.rgb, breakup);
	ALBEDO = base;
	ROUGHNESS = rough;
	METALLIC = metal;
	AO = mix(1.0, COLOR.r, ao_strength);
	AO_LIGHT_AFFECT = 0.45;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	// Proximity fade and the opacity of this weapon (weapon_fade.gdshaderinc): hashed alpha, opaque pass.
	ALPHA = fade_alpha(length(VERTEX));
	ALPHA_HASH_SCALE = 1.0;
}
