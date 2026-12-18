shader_type spatial;
// Plants modelled in geometry (reeds, cattails, meadow flowers): blades, stems and
// petals coloured by vertex color, bending in the shared wind (wind.gdshaderinc).
// The whole clump leans with the gust that is over it, the tips move most, and a
// slow sway keeps the plants from all staying in step.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://game/world/vegetation/wind.gdshaderinc"
#include "res://game/world/vegetation/foliage_light.gdshaderinc"

// Height (meters) at which `lean` is reached: the plant's own height.
uniform float reference_height = 2.0;
// Meters of lean at the reference height in the strongest wind.
uniform float lean = 0.5;
// Meters of slow sway at the reference height.
uniform float sway_amount = 0.1;
// Meters of fast flutter at the reference height (scaled by the global flutter).
uniform float flutter_amount = 0.03;
// Heads (vertex color alpha below 1) move a little less than the stems.
uniform vec3 transmission : source_color = vec3(0.3, 0.34, 0.1);
uniform float brightness = 1.0;
uniform float roughness : hint_range(0.0, 1.0) = 0.68;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float phase = dot(origin.xz, vec2(0.37, 0.53));
	float h = clamp(VERTEX.y / reference_height, 0.0, 1.3);
	float tip = h * h;
	// Same gust for the whole clump: sampled at its origin.
	float force = wind_force(origin.xz, TIME);
	float sway = wind_oscillation(TIME, phase);
	float bend = (force * lean + sway * sway_amount * (0.35 + force)) * tip;
	vec2 dir = wind_dir();
	vec3 world_dir = vec3(dir.x, 0.0, dir.y);
	vec3 local_dir = normalize(inverse(mat3(MODEL_MATRIX)) * world_dir);
	VERTEX += local_dir * bend;
	// A bent stalk keeps its length: the tip comes down as it goes over.
	VERTEX.y -= bend * bend / (2.0 * reference_height) * 0.8;
	float f = flutter_amount * wind_flutter * (0.3 + force) * tip;
	VERTEX.x += sin(TIME * 6.3 + phase + VERTEX.y * 5.0) * f;
	VERTEX.z += cos(TIME * 5.1 + phase * 1.3 + VERTEX.y * 4.0) * f;

	// Outside the SDFGI voxelization like the foliage (see foliage.gdshader): thin
	// blades would turn into solid voxels.
	vec3 view_axis = abs(INV_VIEW_MATRIX[2].xyz);
	if (all(lessThanEqual(VIEWPORT_SIZE, vec2(128.0))) && PROJECTION_MATRIX[3][3] == 1.0 && max(view_axis.x, max(view_axis.y, view_axis.z)) > 0.9999) {
		VERTEX = vec3(1.0e6);
	}
}

// The vertex colors are authored as sRGB (what the .tres of the plant styles show);
// the shader receives them as they are, so they are converted to linear here.
vec3 srgb_to_linear(vec3 c) {
	return mix(pow((c + vec3(0.055)) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void fragment() {
	ALBEDO = clamp(srgb_to_linear(COLOR.rgb) * brightness, vec3(0.0), vec3(1.0));
	// Both faces lit the same way: use the normal facing the camera.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = roughness;
	SPECULAR = 0.25;
	BACKLIGHT = foliage_backlight(transmission, VIEW, VIEW_MATRIX);
}
