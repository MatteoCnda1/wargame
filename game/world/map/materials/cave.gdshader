shader_type spatial;
// Cave walls and floor: world triplanar mapping of a terrain texture pair
// (albedo + height, normal + roughness). The vertex color carries ambient
// occlusion (red), so that sky light fades away from the openings, and depth
// (green), which brings in a dim fill light deep inside: without it the tunnels
// are black, all the more with SDFGI, which rightly finds no light there.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(0.78, 0.76, 0.72);
uniform float uv_scale = 0.22;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float blend_sharpness = 4.0;
// Fill light deep inside, standing for torches and light scattered from the
// openings. Emission, so it is the same whatever the global illumination.
uniform vec3 deep_fill : source_color = vec3(0.62, 0.56, 0.48);
uniform float deep_fill_energy : hint_range(0.0, 1.0) = 0.7;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

vec3 unpack_normal(vec4 texel) {
	vec3 n = texel.rgb * 2.0 - 1.0;
	n.xy *= normal_strength;
	return n;
}

void fragment() {
	// Faces are seen from both sides: light the side facing the camera.
	vec3 n = FRONT_FACING ? world_normal : -world_normal;
	vec3 w = pow(abs(n), vec3(blend_sharpness));
	w /= w.x + w.y + w.z;
	vec3 axis_sign = sign(n);
	vec2 uv_x = world_position.zy * uv_scale * vec2(axis_sign.x, 1.0);
	vec2 uv_y = world_position.xz * uv_scale * vec2(axis_sign.y, 1.0);
	vec2 uv_z = world_position.xy * uv_scale * vec2(-axis_sign.z, 1.0);

	vec3 albedo = texture(albedo_height, uv_x).rgb * w.x + texture(albedo_height, uv_y).rgb * w.y
		+ texture(albedo_height, uv_z).rgb * w.z;
	vec4 nr_x = texture(normal_roughness, uv_x);
	vec4 nr_y = texture(normal_roughness, uv_y);
	vec4 nr_z = texture(normal_roughness, uv_z);

	// Whiteout blend of the three tangent-space normals (Golus, "Normal Mapping
	// for a Triplanar Shader").
	vec3 tn_x = unpack_normal(nr_x);
	vec3 tn_y = unpack_normal(nr_y);
	vec3 tn_z = unpack_normal(nr_z);
	tn_x.x *= axis_sign.x;
	tn_y.x *= axis_sign.y;
	tn_z.x *= -axis_sign.z;
	tn_x = vec3(tn_x.xy + n.zy, abs(tn_x.z) * n.x);
	tn_y = vec3(tn_y.xy + n.xz, abs(tn_y.z) * n.y);
	tn_z = vec3(tn_z.xy + n.xy, abs(tn_z.z) * n.z);
	vec3 mapped = normalize(tn_x.zyx * w.x + tn_y.xzy * w.y + tn_z.xyz * w.z);
	// Undo Godot's back face flip, then give the view space normal.
	NORMAL = (VIEW_MATRIX * vec4(mapped, 0.0)).xyz;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	ALBEDO = albedo * tint;
	ROUGHNESS = nr_x.a * w.x + nr_y.a * w.y + nr_z.a * w.z;
	AO = COLOR.r;
	EMISSION = ALBEDO * deep_fill * deep_fill_energy * COLOR.g;
	AO_LIGHT_AFFECT = 0.0;
}
