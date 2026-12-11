shader_type sky;
// Procedural daytime sky with atmospheric gradient, solar disc, horizon mist
// matched to Environment fog, layered cumulus clouds with directional
// self-shadowing and silver linings, and high-altitude cirrus wisps.
// Renders a simplified analytic dome during AT_CUBEMAP_PASS to keep radiance
// updates cheap.

group_uniforms sky;
uniform vec3 zenith_color : source_color = vec3(0.13, 0.34, 0.70);
uniform vec3 mid_sky_color : source_color = vec3(0.35, 0.56, 0.83);
uniform vec3 horizon_color : source_color = vec3(0.68, 0.74, 0.82);
uniform vec3 ground_color : source_color = vec3(0.24, 0.24, 0.19);
uniform float horizon_falloff : hint_range(1.0, 12.0) = 4.5;
uniform float sky_exposure : hint_range(0.5, 2.0) = 1.08;

group_uniforms sun;
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.86);
uniform float sun_disc_size : hint_range(0.002, 0.05) = 0.013;
uniform float sun_disc_intensity : hint_range(1.0, 40.0) = 18.0;
uniform float sun_halo_intensity : hint_range(0.0, 2.0) = 0.42;
uniform float horizon_sun_warmth : hint_range(0.0, 1.0) = 0.26;

group_uniforms cumulus;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.40;
uniform float cloud_softness : hint_range(0.05, 0.5) = 0.25;
uniform float cloud_scale : hint_range(0.1, 8.0) = 2.6;
// Clouds are mapped on a curved dome, uv = dir.xz / (dir.y + curve): a flat
// layer stretches them into streaks toward the horizon, where the distance to
// the layer grows to more than 100 km. Higher = flatter dome, smaller clouds at
// the horizon.
uniform float cloud_horizon_curve : hint_range(0.05, 0.6) = 0.2;
// Elevation (dir.y) below which the clouds dissolve into the horizon haze.
uniform float cloud_horizon_fade : hint_range(0.01, 0.3) = 0.12;
uniform float cloud_speed : hint_range(0.0, 0.05) = 0.0035;
uniform vec2 cloud_wind_dir = vec2(0.85, 0.52);
uniform vec3 cloud_lit_color : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 cloud_shadow_color : source_color = vec3(0.44, 0.52, 0.65);
uniform float cloud_silver_intensity : hint_range(0.0, 3.0) = 1.45;
uniform float cloud_density_scale : hint_range(0.2, 3.0) = 1.35;
uniform int cloud_steps : hint_range(1, 4, 1) = 3;
uniform int cloud_octaves : hint_range(2, 6, 1) = 5;

group_uniforms cirrus;
uniform float cirrus_coverage : hint_range(0.0, 1.0) = 0.34;
uniform float cirrus_intensity : hint_range(0.0, 1.0) = 0.18;
uniform float cirrus_scale : hint_range(0.2, 4.0) = 1.15;
uniform float cirrus_speed : hint_range(0.0, 0.05) = 0.002;
uniform vec3 cirrus_color : source_color = vec3(0.96, 0.97, 1.0);

const mat2 OCTAVE_ROT = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p, int octaves) {
	float value = 0.0;
	float amp = 0.5;
	float norm = 0.0;
	for (int i = 0; i < octaves; i++) {
		value += amp * value_noise(p);
		norm += amp;
		p = OCTAVE_ROT * p * 2.03 + vec2(17.1, 31.7);
		amp *= 0.5;
	}
	return value / max(norm, 0.0001);
}

// Soft cumulus FBM normalized to [0, 1] without sharp ridge creases/holes.
float cumulus_fbm(vec2 p, int octaves) {
	float value = 0.0;
	float amp = 0.5;
	float norm = 0.0;
	for (int i = 0; i < octaves; i++) {
		float n = value_noise(p);
		value += amp * smoothstep(0.05, 0.95, n);
		norm += amp;
		p = OCTAVE_ROT * p * 2.05 + vec2(23.7, 11.3);
		amp *= 0.5;
	}
	return clamp((value / max(norm, 0.0001) - 0.28) / 0.44, 0.0, 1.0);
}

// Position on the curved cloud dome (see cloud_horizon_curve).
vec2 dome_uv(vec3 dir, float curve) {
	return dir.xz / (max(dir.y, 0.0) + curve);
}

float hg_phase(float cos_theta, float g) {
	float g2 = g * g;
	return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * cos_theta, 0.001), 1.5));
}

vec3 compute_sky_base(vec3 dir, vec3 sun_dir, float sun_cos) {
	float up = max(dir.y, 0.0);
	float upper_t = pow(up, 0.55);
	vec3 dome = mix(mid_sky_color, zenith_color, upper_t);
	float mist_t = exp(-up * horizon_falloff);
	vec3 h_color = horizon_color + sun_color * (horizon_sun_warmth * pow(max(sun_cos, 0.0), 3.0) * 0.25);
	vec3 sky_col = mix(dome, h_color, mist_t);

	if (dir.y < 0.0) {
		float down = clamp(-dir.y * 4.5, 0.0, 1.0);
		sky_col = mix(h_color, ground_color, smoothstep(0.0, 1.0, down));
	}

	float sun_vis = smoothstep(-0.04, 0.08, dir.y);
	float halo = pow(max(sun_cos, 0.0), 6.0) * 0.16 + pow(max(sun_cos, 0.0), 48.0) * 0.45;
	sky_col += sun_color * (halo * sun_halo_intensity * sun_vis);
	return sky_col;
}

float macro_coverage(vec2 uv) {
	return clamp((fbm(uv, 2) - 0.28) / 0.44, 0.0, 1.0);
}

float cumulus_shape(vec2 uv, float macro_hint, int octaves) {
	float detail = cumulus_fbm(uv * 2.15, octaves);
	float shape = macro_hint * 0.60 + detail * 0.40;
	float threshold = mix(0.84, 0.34, cloud_coverage);
	return smoothstep(threshold, threshold + cloud_softness, shape);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sun_dir = normalize(LIGHT0_DIRECTION);
	float sun_cos = dot(dir, sun_dir);

	vec3 col = compute_sky_base(dir, sun_dir, sun_cos);

	if (AT_CUBEMAP_PASS) {
		float cloud_lift = cloud_coverage * 0.07 * smoothstep(0.0, 0.35, dir.y);
		col += mix(cloud_shadow_color, cloud_lit_color, 0.65) * cloud_lift;
		COLOR = col * sky_exposure;
	} else {
		float disc = smoothstep(cos(sun_disc_size), cos(sun_disc_size * 0.72), sun_cos);
		float disc_vis = smoothstep(-0.01, 0.03, dir.y);
		vec3 sky_with_sun = col + sun_color * (disc * sun_disc_intensity * LIGHT0_ENERGY * disc_vis);

		vec3 final_col = sky_with_sun;

		if (dir.y > 0.002) {
			vec2 wind = normalize(cloud_wind_dir + vec2(0.0001));
			vec2 wind_perp = vec2(-wind.y, wind.x);
			float horizon_fade = smoothstep(0.004, cloud_horizon_fade, dir.y);
			float haze_mix = smoothstep(0.004, cloud_horizon_fade * 0.8, dir.y);
			vec3 distant_haze = horizon_color + sun_color * (horizon_sun_warmth * pow(max(sun_cos, 0.0), 3.0) * 0.25);

			// Evaluate cumulus first so opaque cloud interiors skip cirrus work.
			float cumulus_alpha = 0.0;
			vec3 cumulus_col = vec3(0.0);
			int octs = clamp(cloud_octaves, 2, 6);

			if (cloud_coverage > 0.01) {
				vec2 wind_offset = wind * (TIME * cloud_speed);
				vec2 uv = dome_uv(dir, cloud_horizon_curve) * cloud_scale + wind_offset;

				float macro = macro_coverage(uv);
				float threshold = mix(0.84, 0.34, cloud_coverage);

				if (macro > (threshold - 0.40) / 0.60) {
					float density = cumulus_shape(uv, macro, octs);

					if (density > 0.005) {
						int steps = clamp(cloud_steps, 1, 4);
						vec2 sun_dir_2d = sun_dir.xz / max(sun_dir.y, 0.30);
						float sun_occ = 0.0;

						if (steps == 1) {
							// Single fast macro-based shadow probe for low preset.
							vec2 suv = uv + sun_dir_2d * 0.075;
							sun_occ = smoothstep(threshold, threshold + cloud_softness, macro_coverage(suv));
						} else {
							float occ_weight = 0.0;
							int shadow_octs = max(octs - 2, 2);
							for (int i = 0; i < steps; i++) {
								float frac = (float(i) + 1.0) / float(steps);
								float step_len = mix(0.035, 0.16, frac * frac);
								vec2 suv = uv + sun_dir_2d * step_len;
								float smacro = macro_coverage(suv);
								float sd = cumulus_shape(suv, smacro, shadow_octs);
								float w = 1.0 - 0.35 * frac;
								sun_occ += sd * w;
								occ_weight += w;
							}
							sun_occ /= max(occ_weight, 0.0001);
						}

						float direct_light = exp(-sun_occ * 2.2);
						float slope_lit = clamp((density - sun_occ) * 2.4 + 0.50, 0.0, 1.0);
						float lit_factor = clamp(mix(direct_light * 0.45, direct_light * slope_lit, 0.72) + 0.10 * (1.0 - density), 0.0, 1.0);

						float forward_scatter = hg_phase(sun_cos, 0.62) * 3.0;
						float edge_thinness = exp(-density * 2.3);
						float silver = forward_scatter * edge_thinness * direct_light * cloud_silver_intensity;

						vec3 raw_col = mix(cloud_shadow_color, cloud_lit_color, lit_factor);
						raw_col += sun_color * silver;
						raw_col *= LIGHT0_ENERGY;

						cumulus_alpha = clamp(1.0 - exp(-density * cloud_density_scale * 2.2), 0.0, 1.0) * horizon_fade;
						cumulus_col = mix(distant_haze, raw_col, haze_mix);
					}
				}
			}

			// High-altitude wispy cirrus layer (skipped when cumulus fully covers pixel).
			if (cumulus_alpha < 0.97 && cirrus_coverage > 0.01 && cirrus_intensity > 0.01) {
				// Cirrus are higher: a flatter dome than the cumulus.
				vec2 c_pos = dome_uv(dir, cloud_horizon_curve * 1.5) * (1.4 * cirrus_scale);
				vec2 c_uv = vec2(dot(c_pos, wind), dot(c_pos, wind_perp));
				c_uv += vec2(TIME * cirrus_speed, 0.0);
				vec2 warp_uv = vec2(c_uv.x * 0.65, c_uv.y * 1.25);
				int c_octs = octs <= 3 ? 2 : 3;
				float w1 = fbm(warp_uv * 1.1, c_octs);
				float w2 = clamp((fbm(warp_uv * 2.1 + vec2(w1 * 1.85, -w1 * 1.1), c_octs) - 0.32) / 0.38, 0.0, 1.0);
				float c_thresh = mix(0.84, 0.40, cirrus_coverage);
				float cirrus_alpha = smoothstep(c_thresh, c_thresh + 0.30, w2) * cirrus_intensity * horizon_fade;
				vec3 cirrus_lit = cirrus_color * (0.92 + 0.35 * pow(max(sun_cos, 0.0), 4.0));
				final_col = mix(final_col, cirrus_lit * LIGHT0_ENERGY, cirrus_alpha);
			}

			final_col = mix(final_col, cumulus_col, cumulus_alpha);
		}

		COLOR = final_col * sky_exposure;
	}
}
