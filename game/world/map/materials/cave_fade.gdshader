shader_type spatial;
// Dark card with a soft edge, standing in a cave opening: a cheap stand-in for
// mist when volumetric fog is off. Seen only from outside the tunnel.
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform vec3 color : source_color = vec3(0.025, 0.03, 0.035);
uniform float strength : hint_range(0.0, 1.0) = 0.8;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p * vec2(1.0, 0.85));
	ALBEDO = color;
	ALPHA = strength * (1.0 - smoothstep(0.3, 1.0, d));
}
