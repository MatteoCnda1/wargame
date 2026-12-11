shader_type spatial;
// River water: depth-tinted, refracts the river bed, scrolls its normals along the
// flow. Expects UV in meters (x across, y along the flow), see RiverMeshBuilder.
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.36, 0.44, 0.36);
uniform vec3 deep_color : source_color = vec3(0.1, 0.17, 0.15);
// Water thickness (m) at which the bed is no longer visible.
uniform float depth_fade = 1.8;
uniform float refraction = 0.03;
uniform float flow_speed = 0.4;
// Normal map tiling, in tiles per meter.
uniform float normal_tiling = 0.08;
uniform float normal_strength = 0.25;
uniform float roughness : hint_range(0.0, 1.0) = 0.04;
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

float view_depth(vec2 screen_uv, mat4 inv_projection) {
	float depth = textureLod(depth_texture, screen_uv, 0.0).r;
	vec4 view = inv_projection * vec4(screen_uv * 2.0 - 1.0, depth, 1.0);
	return view.z / view.w;
}

void fragment() {
	float scroll = TIME * flow_speed * normal_tiling;
	vec3 na = texture(normal_a, UV * normal_tiling + vec2(0.0, -scroll)).rgb;
	vec3 nb = texture(normal_b, UV * normal_tiling * 1.9 + vec2(0.37, -scroll * 1.35)).rgb;
	vec3 n = normalize(na + nb - 1.0);
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = normal_strength;

	// Thickness of water between the surface and what is behind it, along the view ray.
	float thickness = max(VERTEX.z - view_depth(SCREEN_UV, INV_PROJECTION_MATRIX), 0.0);
	vec2 offset = (n.xy * 2.0 - 1.0) * refraction * clamp(thickness, 0.0, 1.0);
	vec2 refracted_uv = SCREEN_UV + offset;
	// Do not refract things in front of the water.
	if (VERTEX.z - view_depth(refracted_uv, INV_PROJECTION_MATRIX) < 0.0) {
		refracted_uv = SCREEN_UV;
	}
	float t = clamp(thickness / depth_fade, 0.0, 1.0);
	vec3 bed = textureLod(screen_texture, refracted_uv, 0.0).rgb;
	// The bed is already lit: show it as emission, absorbed with depth.
	EMISSION = bed * mix(vec3(1.0), shallow_color * 1.6, smoothstep(0.0, 0.4, t)) * (1.0 - t);
	ALBEDO = deep_color * t;
	ROUGHNESS = roughness;
	SPECULAR = 0.5;
	METALLIC = 0.0;
}
