shader_type spatial;
// UV.x spans the river; UV.y increases downstream along the river centerline.
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.28, 0.39, 0.34);
uniform vec3 deep_color : source_color = vec3(0.035, 0.12, 0.14);
uniform vec3 foam_color : source_color = vec3(0.72, 0.79, 0.73);
uniform float depth_fade = 1.8;
uniform float refraction = 0.012;
uniform float flow_speed = 0.42;
uniform float shallow_flow_speed = 1.15;
uniform float normal_tiling = 0.08;
uniform float normal_strength = 0.24;
uniform float shallow_normal_strength = 0.42;
uniform float foam_width = 0.12;
uniform float foam_fade = 0.18;
uniform float foam_strength = 0.58;
uniform float foam_breakup = 0.78;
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
	float vertical_thickness = ray_thickness * clamp(abs(dot(normalize(VIEW), normalize(NORMAL))), 0.08, 1.0);
	float shallow = 1.0 - smoothstep(0.12, depth_fade, vertical_thickness);

	// The flow runs downstream on UV.y; shallow water moves faster and breaks up more.
	float speed = mix(flow_speed, shallow_flow_speed, shallow);
	float scroll = TIME * speed * normal_tiling;
	vec3 normal_1 = texture(normal_a, UV * normal_tiling + vec2(0.0, -scroll)).rgb;
	vec3 normal_2 = texture(normal_b, UV * normal_tiling * 1.9 + vec2(0.37, -scroll * 1.37)).rgb;
	vec3 water_normal = normalize(normal_1 + normal_2 - 1.0);
	NORMAL_MAP = water_normal;
	NORMAL_MAP_DEPTH = mix(normal_strength, shallow_normal_strength, shallow);

	// Refract the scene behind the water with a small, depth-limited offset.
	vec2 refracted_uv = SCREEN_UV + water_normal.xy * refraction * min(vertical_thickness, 1.0);
	if (surface_depth - view_depth(refracted_uv, INV_PROJECTION_MATRIX) < 0.0) {
		refracted_uv = SCREEN_UV;
	}
	vec3 scene_color = textureLod(screen_texture, refracted_uv, 0.0).rgb;
	float depth_tint = smoothstep(0.0, depth_fade, vertical_thickness);
	vec3 water_color = mix(scene_color * shallow_color, deep_color, depth_tint);

	// UV-space breakup stays attached to the river as the camera moves.
	float breakup = texture(normal_a, UV * normal_tiling * 2.2 + vec2(0.19, -scroll * 0.6)).r;
	float foam_noise = mix(1.0, smoothstep(0.28, 0.72, breakup), foam_breakup);
	float edge_antialias = max(fwidth(vertical_thickness), 0.025);
	float shoreline = 1.0 - smoothstep(foam_width - edge_antialias, foam_width + foam_fade + edge_antialias, vertical_thickness);
	float shallow_foam = shallow * (1.0 - smoothstep(0.35, 0.85, vertical_thickness));
	float foam = clamp(max(shoreline, shallow_foam * 0.55) * foam_noise * foam_strength, 0.0, 1.0);

	ALBEDO = mix(water_color, foam_color, foam);
	EMISSION = vec3(0.0);
	ROUGHNESS = mix(roughness, 0.2, shallow);
	SPECULAR = 0.5;
	METALLIC = 0.0;
}
