shader_type spatial;
// Greybox floor: a 1 m grid with a bolder line every 5 m, drawn in world space.

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_line(vec2 p, float scale) {
	vec2 q = p / scale;
	vec2 g = abs(fract(q - 0.5) - 0.5) / max(fwidth(q), vec2(0.0001));
	return 1.0 - clamp(min(g.x, g.y), 0.0, 1.0);
}

void fragment() {
	float fine = grid_line(world_pos.xz, 1.0);
	float bold = grid_line(world_pos.xz, 5.0);
	vec3 base = vec3(0.36, 0.40, 0.34);
	vec3 col = mix(base, base * 0.7, fine * 0.5);
	col = mix(col, vec3(0.15, 0.17, 0.15), bold * 0.8);
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
