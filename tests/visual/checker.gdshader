shader_type spatial;
render_mode cull_disabled;
// Checkerboard ground (1 m squares) so foot sliding is visible in captures.
void fragment() {
	vec2 p = floor(UV * 200.0);
	float c = mod(p.x + p.y, 2.0);
	ALBEDO = mix(vec3(0.30, 0.34, 0.28), vec3(0.42, 0.46, 0.38), c);
	ROUGHNESS = 0.95;
}
