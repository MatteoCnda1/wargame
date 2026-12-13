// Shared by weapon_surface.gdshader and shield_paint.gdshader (phase 2b).
//
// The meshes carry three values baked by tools/blender/wl_lib.py in the vertex colour:
//   COLOR.r  ambient occlusion      COLOR.g  edge wear (convex edges)      COLOR.b  dirt (crevices, noise)
// A texture of the material breaks the two last ones up so that wear never looks like a smooth gradient.

uniform float ao_strength : hint_range(0.0, 1.0) = 0.9;
uniform vec4 edge_color : source_color = vec4(0.78, 0.77, 0.74, 1.0);
uniform float edge_strength : hint_range(0.0, 2.0) = 0.8;
uniform float edge_roughness : hint_range(0.0, 1.0) = 0.3;
uniform float edge_metallic : hint_range(0.0, 1.0) = 1.0;
uniform vec4 dirt_color : source_color = vec4(0.1, 0.08, 0.06, 1.0);
uniform float dirt_strength : hint_range(0.0, 2.0) = 0.7;
uniform float dirt_roughness : hint_range(0.0, 1.0) = 0.85;
uniform float dirt_metal_loss : hint_range(0.0, 1.0) = 0.6;

void wear_apply(inout vec3 albedo, inout float rough, inout float metal, vec3 baked, float breakup) {
	float dirt = clamp(baked.b * dirt_strength * (0.5 + 1.0 * (1.0 - breakup)), 0.0, 1.0);
	float edge = clamp(baked.g * edge_strength * (0.45 + 1.1 * breakup), 0.0, 1.0);
	albedo = mix(albedo, dirt_color.rgb, dirt);
	rough = mix(rough, dirt_roughness, dirt);
	metal = mix(metal, 0.0, dirt * dirt_metal_loss);
	albedo = mix(albedo, edge_color.rgb, edge);
	rough = mix(rough, edge_roughness, edge);
	metal = mix(metal, edge_metallic, edge);
}
