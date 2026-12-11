shader_type spatial;
// RiverMeshBuilder stores UV.x across the river and UV.y downstream, both in meters.
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.28, 0.39, 0.34);
uniform vec3 deep_color : source_color = vec3(0.035, 0.12, 0.14);
uniform vec3 foam_color : source_color = vec3(0.72, 0.79, 0.73);
// Water thickness in meters at which the bed tint reaches its deep-water color.
uniform float depth_fade = 3.2;
uniform float refraction = 0.012;
// With 0.08 tiles per meter, these speeds wrap to integer UV cycles at TIME's 3600 s reset.
uniform float flow_speed = 0.4166667;
uniform float shallow_flow_speed = 1.1111111;
// Normal texture tiles per meter of river UV.
uniform float normal_tiling = 0.08;
uniform float normal_strength = 0.24;
uniform float shallow_normal_strength = 0.42;
uniform float shallow_depth_start = 0.12;
uniform float foam_width = 0.025;
uniform float foam_fade = 0.035;
uniform float foam_strength = 0.58;
uniform float foam_breakup = 0.78;
uniform vec2 foam_noise_threshold = vec2(0.28, 0.72);
uniform float foam_edge_aa = 0.025;
uniform vec2 ford_foam_depth = vec2(0.35, 0.85);
uniform float ford_foam_strength = 0.55;
uniform float ford_foam_softness = 0.05;
uniform vec2 ford_streak_threshold = vec2(0.34, 0.52);
uniform float shallow_roughness = 0.2;
uniform float roughness : hint_range(0.0, 1.0) = 0.08;
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

float view_depth(vec2 screen_uv, mat4 inverse_projection) {
	float depth = textureLod(depth_texture, screen_uv, 0.0).r;
	vec4 view_position = inverse_projection * vec4(screen_uv * 2.0 - 1.0, depth, 1.0);
	return view_position.z / view_position.w;
}

void fragment() {
	float surface_depth = VERTEX.z;
	float scene_depth = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	float ray_thickness = max(surface_depth - scene_depth, 0.0);
	float ray_scale = length(VERTEX) / max(-VERTEX.z, 0.001);
	// Path length of the light inside the water: the vertical depth under the
	// surface point, followed along the refracted ray (water index 1.33). The
	// unrefracted view ray would count up to 3 times the depth at grazing angles.
	float n_dot_v = clamp(abs(dot(normalize(VIEW), normalize(NORMAL))), 0.05, 1.0);
	float cos_refracted = sqrt(1.0 - (1.0 - n_dot_v * n_dot_v) / 1.77);
	float water_thickness = ray_thickness * ray_scale * n_dot_v / cos_refracted;
	float shallow = 1.0 - smoothstep(shallow_depth_start, depth_fade, water_thickness);

	// Each layer moves at a fixed speed; depth blends the slow and fast currents.
	float slow_scroll = TIME * flow_speed * normal_tiling;
	float fast_scroll = TIME * shallow_flow_speed * normal_tiling;
	vec2 normal_uv = UV * normal_tiling;
	vec3 slow_normal = texture(normal_a, normal_uv + vec2(0.0, -slow_scroll)).rgb * 2.0 - 1.0;
	vec3 fast_normal = texture(normal_b, normal_uv * 1.9 + vec2(0.37, -fast_scroll * 1.9)).rgb * 2.0 - 1.0;
	vec3 water_normal = normalize(mix(slow_normal, fast_normal, shallow));
	NORMAL_MAP = water_normal * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(normal_strength, shallow_normal_strength, shallow);

	// Refract the scene behind the water with a small, depth-limited offset.
	vec2 refracted_uv = SCREEN_UV + water_normal.xy * refraction * min(water_thickness, 1.0);
	if (surface_depth - view_depth(refracted_uv, INV_PROJECTION_MATRIX) < 0.0) {
		refracted_uv = SCREEN_UV;
	}
	vec3 scene_color = textureLod(screen_texture, refracted_uv, 0.0).rgb;
	float depth_tint = smoothstep(0.0, depth_fade, water_thickness);

	// The refracted bed is already lit in the screen texture; transmit it at the shore.
	float bed_transmission = 1.0 - depth_tint;
	vec3 water_albedo = mix(shallow_color, deep_color, depth_tint) * depth_tint;

	// Break shoreline foam into small patches and reserve sparse streaks for the ford.
	float breakup = texture(normal_a, normal_uv * 2.2 + vec2(0.19, -slow_scroll * 2.2)).r;
	float foam_noise = mix(1.0, smoothstep(foam_noise_threshold.x, foam_noise_threshold.y, breakup), foam_breakup);
	float edge_antialias = max(fwidth(water_thickness), foam_edge_aa);
	float shoreline = 1.0 - smoothstep(foam_width - edge_antialias, foam_width + foam_fade + edge_antialias, water_thickness);
	float ford_band = smoothstep(ford_foam_depth.x, ford_foam_depth.x + ford_foam_softness, water_thickness)
		* (1.0 - smoothstep(ford_foam_depth.y - ford_foam_softness, ford_foam_depth.y, water_thickness));
	float ford_streaks = ford_band * (1.0 - smoothstep(ford_streak_threshold.x, ford_streak_threshold.y, breakup)) * ford_foam_strength;
	// The streaks live where the breakup noise is low, so foam_noise must not fade them.
	float foam = clamp(max(shoreline * foam_strength * foam_noise, ford_streaks), 0.0, 1.0);

	ALBEDO = mix(water_albedo, foam_color, foam);
	EMISSION = scene_color * bed_transmission;
	ROUGHNESS = mix(roughness, shallow_roughness, shallow);
	SPECULAR = 0.5;
	METALLIC = 0.0;
}
