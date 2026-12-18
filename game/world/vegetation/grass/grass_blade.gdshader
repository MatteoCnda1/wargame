// Derived from Terrain3D's particle example grass shader
// (addons/terrain_3d/extras/particle_example/grass.gdshader),
// Copyright © 2023-2026 Cory Petkovsek, Roope Palmroos, and Contributors, MIT license.
// Changes: blades from 0 to 1 in Y, color from the process shader (terrain
// texture times color map), translucency tuned for the day lighting.

shader_type spatial;

render_mode skip_vertex_transform, cull_disabled, blend_mix, diffuse_burley;

#include "res://game/world/vegetation/wind.gdshaderinc"
#include "res://game/world/vegetation/foliage_light.gdshaderinc"

// Brightness of the blades relative to the ground they grow on.
uniform float brightness = 1.0;
uniform float tip_lightening = 0.35;
uniform float base_darkening = 0.45;
uniform vec3 transmission : source_color = vec3(0.25, 0.3, 0.08);

varying vec4 data;

void vertex() {
	// Height along the blade, 0 at the root, 1 at the tip; wind weight grows
	// non-linearly with it.
	data[2] = VERTEX.y * VERTEX.y;
	data.rg = INSTANCE_CUSTOM.rg;

	vec3 w_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Wind force and scale from the process shader.
	float scale = pow(INSTANCE_CUSTOM[3] * INSTANCE_CUSTOM[3], 0.707);
	float force = INSTANCE_CUSTOM[2] * data[2] * scale;
	force -= fract(force * 256.0) * force * 0.05;
	force = pow(max(force, 0.0), 0.707);
	float lateral_wobble = sin(TIME * 2.0 * (1.0 + data.r + data.g)) * 0.25 * (1.0 - INSTANCE_CUSTOM[2]) * (0.4 + wind_flutter);
	vec2 direction = wind_dir();
	w_vertex.xz += (vec2(-direction.y, direction.x) * lateral_wobble + direction) * force * 0.5;
	w_vertex.y -= INSTANCE_CUSTOM[2] * force * data[2] * 0.5;
	data[3] = force;

	VERTEX = (VIEW_MATRIX * vec4(w_vertex, 1.0)).xyz;
	NORMAL = MODELVIEW_NORMAL_MATRIX * NORMAL;
	BINORMAL = MODELVIEW_NORMAL_MATRIX * BINORMAL;
	TANGENT = MODELVIEW_NORMAL_MATRIX * TANGENT;
}

void fragment() {
	float h = sqrt(data[2]);
	vec3 albedo = COLOR.rgb * brightness;
	// Per blade hue shift, lighter tips, darker roots (self shadowing).
	albedo.rg *= data.rg * 0.2 + 0.9;
	albedo = mix(albedo, albedo * vec3(1.25, 1.2, 0.9), smoothstep(0.6, 1.0, h) * tip_lightening);
	albedo *= mix(1.0 - base_darkening, 1.0, smoothstep(0.0, 0.5, h));
	ALBEDO = clamp(albedo, vec3(0.0), vec3(1.0));
	// Both faces lit the same way: use the normal facing the camera.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	float spec_rough = clamp(max(data[2], data[3]), 0.0, 1.0);
	ROUGHNESS = 1.0 - spec_rough * 0.5;
	SPECULAR = clamp(spec_rough * 0.25, 0.0, 0.15);
	BACKLIGHT = foliage_backlight(transmission, VIEW, VIEW_MATRIX);
}
