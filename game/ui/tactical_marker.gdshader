shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, depth_draw_opaque;
// A marker that keeps its size on the screen: a flat shape facing the camera, as wide as `size_px` pixels wherever it is,
// within the world sizes `min_world` and `max_world` (so a close marker does not shrink to nothing, nor a far one swell).
// Per instance (MultiMesh): COLOR = the army colour, INSTANCE_CUSTOM = (kind, scale, flag, unused).
//   kind 0: the unit marker, a triangle pointing down at the unit. 1: the marker of the unit the player plays, a diamond.
//   flag 0: dark outline. 1: white outline (the unit under the cursor). 2: gold outline (the unit designated).

uniform float size_px = 18.0;
uniform float min_world = 0.6;
uniform float max_world = 5.0;
uniform vec3 hover_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 designated_color : source_color = vec3(1.0, 0.86, 0.25);
uniform vec3 outline_color : source_color = vec3(0.04, 0.04, 0.05);

varying vec4 v_color;
varying vec3 v_data;
varying vec2 v_p;

void vertex() {
	vec4 centre = MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	float depth = max(-centre.z, 0.01);
	float per_pixel = 2.0 * depth / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float world = clamp(size_px * per_pixel, min_world, max_world) * INSTANCE_CUSTOM.y;
	POSITION = PROJECTION_MATRIX * vec4(centre.xyz + vec3(VERTEX.xy * world, 0.0), 1.0);
	v_color = COLOR;
	v_data = INSTANCE_CUSTOM.xyz;
	v_p = VERTEX.xy * 2.0;
}

float triangle_down(vec2 p) {
	vec2 a = vec2(-0.85, 0.7);
	vec2 b = vec2(0.85, 0.7);
	vec2 left = normalize(vec2(-1.6, -0.85));
	vec2 right = normalize(vec2(1.6, -0.85));
	return max(p.y - 0.7, max(dot(p - a, left), dot(p - b, right)));
}

float diamond(vec2 p) {
	return (abs(p.x) + abs(p.y)) * 0.7071 - 0.85;
}

void fragment() {
	float d = v_data.x < 0.5 ? triangle_down(v_p) : diamond(v_p);
	if (d > 0.0) {
		discard;
	}
	float band = smoothstep(-0.26, -0.2, d);
	vec3 rim = v_data.z > 1.5 ? designated_color : (v_data.z > 0.5 ? hover_color : outline_color);
	ALBEDO = mix(v_color.rgb, rim, band);
}
