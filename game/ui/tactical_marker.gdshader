shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, depth_draw_opaque;
// A marker that keeps its size on the screen: a flat shape facing the camera, as wide as `size_px` pixels wherever it is,
// within the world sizes `min_world` and `max_world` (so a close marker does not shrink to nothing, nor a far one swell).
// Per instance (MultiMesh): COLOR = the army colour, INSTANCE_CUSTOM = (kind, scale, flag, unused).
//   kind (the shape of the army, so that armies are told apart without the colour): 0 a triangle pointing down, 1 a diamond,
//   2 a circle, 3 a square, 4 a cross. The unit the player plays (w = 1) has a bright dot in the middle of its marker.
//   flag 0: dark outline. 1: white outline (the unit under the cursor). 2: gold outline (the unit designated).

uniform float size_px = 18.0;
uniform float min_world = 0.6;
uniform float max_world = 5.0;
uniform vec3 hover_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 designated_color : source_color = vec3(1.0, 0.86, 0.25);
uniform vec3 outline_color : source_color = vec3(0.04, 0.04, 0.05);

varying vec4 v_color;
varying vec4 v_data;
varying vec2 v_p;

void vertex() {
	vec4 centre = MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	float depth = max(-centre.z, 0.01);
	float per_pixel = 2.0 * depth / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float world = clamp(size_px * per_pixel, min_world, max_world) * INSTANCE_CUSTOM.y;
	POSITION = PROJECTION_MATRIX * vec4(centre.xyz + vec3(VERTEX.xy * world, 0.0), 1.0);
	v_color = COLOR;
	v_data = INSTANCE_CUSTOM;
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

float circle(vec2 p) {
	return length(p) - 0.82;
}

float square(vec2 p) {
	return max(abs(p.x), abs(p.y)) - 0.7;
}

float cross_shape(vec2 p) {
	float horizontal = max(abs(p.x) - 0.9, abs(p.y) - 0.32);
	float vertical = max(abs(p.x) - 0.32, abs(p.y) - 0.9);
	return min(horizontal, vertical);
}

float shape(float kind, vec2 p) {
	if (kind < 0.5) {
		return triangle_down(p);
	} else if (kind < 1.5) {
		return diamond(p);
	} else if (kind < 2.5) {
		return circle(p);
	} else if (kind < 3.5) {
		return square(p);
	}
	return cross_shape(p);
}

void fragment() {
	float d = shape(v_data.x, v_p);
	if (d > 0.0) {
		discard;
	}
	float band = smoothstep(-0.26, -0.2, d);
	vec3 rim = v_data.z > 1.5 ? designated_color : (v_data.z > 0.5 ? hover_color : outline_color);
	vec3 colour = mix(v_color.rgb, rim, band);
	if (v_data.w > 0.5) {
		// The unit of the player: a bright dot with a dark ring, in the middle of the marker.
		float dot_d = length(v_p - vec2(0.0, v_data.x < 0.5 ? 0.18 : 0.0));
		colour = dot_d < 0.34 ? vec3(1.0) : (dot_d < 0.46 ? outline_color : colour);
	}
	ALBEDO = colour;
}
