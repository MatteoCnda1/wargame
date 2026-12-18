// Light that crosses leaves and grass blades, shared by every plant shader.
//
// Godot's BACKLIGHT adds the transmitted sunlight from the side of a surface that
// faces away from the light, shadows included, but it does not depend on where the
// camera is. A real leaf glows when you look toward the sun through it and stays plain
// green when the sun is behind you. This gain multiplies the transmission color by a
// lobe around the direction of the sun as seen from the camera, so the engine keeps
// the shading (shadows, several lights) and the plants only get the view-dependent
// part. The parameters are global shader parameters (project.godot, [shader_globals]),
// set by the Graphics autoload from the LookProfile of the map; a gain of 0 gives the
// plain transmission.

global uniform vec3 sun_direction;
global uniform float foliage_backlight_gain;
global uniform float foliage_backlight_power;

// `transmission`: color of the light after crossing the plant. `view`: VIEW (toward
// the camera, view space). `view_matrix`: VIEW_MATRIX.
vec3 foliage_backlight(vec3 transmission, vec3 view, mat4 view_matrix) {
	vec3 sun_view = normalize((view_matrix * vec4(sun_direction, 0.0)).xyz);
	float toward_sun = max(dot(-normalize(view), sun_view), 0.0);
	return transmission * (1.0 + foliage_backlight_gain * pow(toward_sun, foliage_backlight_power));
}
