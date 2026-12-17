shader_type spatial;
// Foliage cards: alpha-scissored leaves with light transmission and wind sway.
// Normals come from the mesh (spherical around the crown), kept the same on both
// faces so the crown is lit as a volume.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://game/world/vegetation/wind.gdshaderinc"
#include "res://game/world/vegetation/foliage_light.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.45;
uniform float mip_alpha_boost : hint_range(0.0, 1.0) = 0.25;
uniform vec3 transmission : source_color = vec3(0.32, 0.4, 0.12);
uniform float roughness : hint_range(0.0, 1.0) = 0.78;
// Lean of the whole plant in the strongest wind (1 = steady wind and gust at their
// maximum), in meters at `wind_reference_height` above its base. The wind itself
// (direction, strength, gusts, sway speed) is global: see wind.gdshaderinc.
uniform float wind_sway = 0.5;
// Leaf flutter in meters, scaled by the global `wind_flutter` and by the wind.
uniform float leaf_flutter = 0.025;
// Defaults (10 m, 0) give the original tree behavior. Low plants set the height
// at which `wind_sway` applies (their own height) and a height ramp for the leaf
// flutter, so that thin stems near the ground do not swell and shrink.
uniform float wind_reference_height = 10.0;
uniform float leaf_flutter_height = 0.0;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float phase = dot(origin.xz, vec2(0.13, 0.17));
	float h = max(VERTEX.y, 0.0) * 0.1 * (10.0 / wind_reference_height);
	// The gust over the plant's base: the same one the grass and the reeds feel.
	float force = wind_force(origin.xz, TIME);
	float sway = force * 0.9 + wind_oscillation(TIME, phase) * (0.15 + 0.55 * force);
	vec2 dir = wind_dir();
	vec3 local_dir = normalize(inverse(mat3(MODEL_MATRIX)) * vec3(dir.x, 0.0, dir.y));
	VERTEX += local_dir * sway * wind_sway * h * h;
	float flutter_weight = leaf_flutter_height > 0.0 ? clamp(VERTEX.y / leaf_flutter_height, 0.0, 1.0) : 1.0;
	float flutter = leaf_flutter * wind_flutter * 2.0 * (0.6 + force);
	VERTEX += NORMAL * sin(TIME * 4.3 + dot(VERTEX, vec3(3.1, 2.3, 1.7)) + phase) * flutter * flutter_weight;

	// Leave the foliage out of the SDFGI voxelization. On SDFGI's coarse target
	// the leaf texture is sampled at a very high mip, where mip_alpha_boost fills
	// the alpha in, and the voxels are large: the crowns become a solid roof and
	// the forest floor gets no ambient light. That pass renders with an
	// orthographic camera aligned on a world axis, into a target of 128x128 for a
	// full cascade, or a slice of it (8x128, 128x8) when the camera moves. Sending
	// the vertices far outside the voxelized volume in that pass only (trunks stay
	// in it) leaves the sky visible through the crowns. Side effect: a game
	// viewport with an axis-aligned orthographic camera and a side of 128 px or
	// less loses the crowns too (docs/TECH.md §3). Check: tools/check_forest_gi.
	vec3 view_axis = abs(INV_VIEW_MATRIX[2].xyz);
	if (all(lessThanEqual(VIEWPORT_SIZE, vec2(128.0))) && PROJECTION_MATRIX[3][3] == 1.0 && max(view_axis.x, max(view_axis.y, view_axis.z)) > 0.9999) {
		VERTEX = vec3(1.0e6);
	}
}

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	ALBEDO = tex.rgb * albedo_tint.rgb * COLOR.rgb;
	// Mipmaps average the alpha down, so alpha-tested crowns thin out with
	// distance: boost it with the mip level (Golus, "Anti-aliased Alpha Test").
	vec2 texel = UV * vec2(textureSize(albedo_texture, 0));
	vec2 dx = dFdx(texel);
	vec2 dy = dFdy(texel);
	float mip = max(0.5 * log2(max(dot(dx, dx), dot(dy, dy))), 0.0);
	ALPHA = tex.a * (1.0 + mip * mip_alpha_boost);
	// Cards seen edge-on smear into streaks: thin them out to their densest leaves.
	vec3 face_normal = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	float facing = abs(dot(face_normal, normalize(-VERTEX)));
	ALPHA_SCISSOR_THRESHOLD = mix(alpha_cut, 0.97, 1.0 - smoothstep(0.15, 0.6, facing));
	// Godot flips normals on back faces when culling is off: undo it.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = roughness;
	SPECULAR = 0.3;
	BACKLIGHT = foliage_backlight(transmission, VIEW, VIEW_MATRIX);
}
