// Wind shared by every plant: grass, ferns, reeds, flowers, shrubs and the foliage of
// the trees. The parameters are global shader parameters (project.godot,
// [shader_globals]) set from a WindSettings resource by the Wind autoload, so all
// the plants of a map bend the same way and the same gusts run through them.
//
// A gust is a front of stronger wind that travels across the map at
// `wind_gust_speed` m/s in the wind direction. Its position depends only on the
// world position and on the time, so every shader that calls wind_force() with the
// same arguments sees the same gust: it crosses the grass, the reeds and the tree
// crowns one after the other.
//
// TIME wraps to 0 at rendering/limits/time/time_rollover_secs, and the gust front
// jumps then: the project sets it to a day (86400 s) instead of the default hour.

global uniform vec2 wind_direction;
global uniform float wind_strength;
global uniform float wind_gust_strength;
global uniform float wind_gust_speed;
global uniform float wind_gust_scale;
global uniform float wind_sway_speed;
global uniform float wind_flutter;

// Hash of a lattice cell (integer coordinates held in a vec2): an integer hash, so that the result is the same bit for bit
// on every GPU and on the CPU twin the sound of the wind reads (WindField). The float hash it replaces (fract of sin-free
// products) differed from one machine to the next, and the gust one hears drifted away from the gust the grass shows.
uint wind_hash_u(uvec2 c) {
	uint h = (c.x * 1597334673u) ^ (c.y * 3812015801u);
	h ^= h >> 15u;
	h *= 2246822519u;
	h ^= h >> 13u;
	h *= 3266489917u;
	h ^= h >> 16u;
	return h;
}

float wind_hash(vec2 cell) {
	return float(wind_hash_u(uvec2(ivec2(cell))) >> 8u) * (1.0 / 16777216.0);
}

float wind_value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
			mix(wind_hash(i), wind_hash(i + vec2(1.0, 0.0)), f.x),
			mix(wind_hash(i + vec2(0.0, 1.0)), wind_hash(i + vec2(1.0, 1.0)), f.x),
			f.y);
}

// Direction the wind blows (unit vector on the XZ plane).
vec2 wind_dir() {
	return normalize(wind_direction + vec2(1e-5));
}

// 0..1: how much of a gust is at a world position (x, z) at `time` seconds. The
// fronts are longer across the wind than along it.
float wind_gust(vec2 world_xz, float time) {
	vec2 along = wind_dir();
	vec2 p = world_xz - along * wind_gust_speed * time;
	vec2 q = vec2(dot(p, along), dot(p, vec2(-along.y, along.x))) * wind_gust_scale;
	q.y *= 0.45;
	float g = wind_value_noise(q) * 0.65 + wind_value_noise(q * 2.7 + vec2(11.3, 5.1)) * 0.35;
	return smoothstep(0.4, 0.78, g);
}

// 0..1: strength of the wind at a world position: the steady wind plus the gust.
float wind_force(vec2 world_xz, float time) {
	return clamp(wind_strength + wind_gust_strength * wind_gust(world_xz, time), 0.0, 1.0);
}

// Slow oscillation of a plant swaying in the wind, about -1..1, with a phase that
// differs from one plant to the next.
float wind_oscillation(float time, float phase) {
	float t = time * wind_sway_speed;
	return sin(t + phase) * 0.6 + sin(t * 2.3 + phase * 1.7) * 0.3;
}
