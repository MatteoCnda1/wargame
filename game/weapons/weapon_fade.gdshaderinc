// Presentation fades shared by weapon_surface.gdshader and shield_paint.gdshader (aim-shield-fade, phase 2b).
//
// Two things make a pixel of a weapon less opaque, and both are dithered (hashed alpha): the pixels are drawn in the
// opaque pass, written to the depth buffer, with no sorting, and the shadow is dithered the same way (a transparent
// shield casts a see-through shadow, not a solid one).
//   proximity_fade_min / proximity_fade_max   what comes nearer than `min` to the camera is discarded, dithered up to `max`
//       and opaque beyond (the lens never ends up inside a weapon). Plain uniforms: ProximityFade.variant makes one copy of
//       the material per pair of distances, shared by every unit. `max` = 0 switches it off.
//   dither_opacity   the opacity of this one weapon (the slung shield of the player aiming a bow: DitherFade). An INSTANCE
//       uniform: every weapon keeps the shared material and the draw calls stay as they were. 1 = opaque.
// Presentation only: the simulation never reads either of them.
//
// Include this BEFORE any other instance uniform of the shader: a mesh whose surfaces use two of these shaders (a shield: painted
// face and iron) shares one instance parameter `dither_opacity`, and Godot needs it at the same index (the rank among the
// instance uniforms of the shader) in both, or only the first shader's one works.
//
// In fragment(), at the end:   ALPHA = fade_alpha(length(VERTEX));   ALPHA_HASH_SCALE = 1.0;
// (VERTEX is in view space in fragment(): its length is the distance from the camera to the pixel, as for BaseMaterial3D.)

uniform float proximity_fade_min : hint_range(0.0, 20.0) = 0.0;
uniform float proximity_fade_max : hint_range(0.0, 20.0) = 0.0;
instance uniform float dither_opacity : hint_range(0.0, 1.0) = 1.0;

float fade_alpha(float camera_distance) {
	float near = proximity_fade_max > 0.0 ? smoothstep(proximity_fade_min, proximity_fade_max, camera_distance) : 1.0;
	return near * dither_opacity;
}
