class_name GroundStyle
extends Resource
## How the ground of a map is painted beyond its slopes and roads: worn grass,
## damp soil along the water, colour variation at large scale and the settings of
## the Terrain3D material that hide the repetition of the textures. Read by
## TerrainBuilder (control and colour maps) and by tools/build_map.gd (material).
## The defaults are the values of battle_01 (game/data/terrain/ground_temperate.tres).

@export_group("Worn grass")
## Share of worn grass in the patches of the open ground (0 = no patches). The
## road shoulders stay worn whatever its value.
@export_range(0.0, 1.0) var worn_patch_strength := 0.16
## Patches per meter of the noise that places them (higher = smaller patches).
@export var worn_patch_frequency := 2.6

@export_group("Damp ground")
## Distance from the water edge over which the ground is damp, in meters, and
## the size of the noise that frays that outline.
@export var damp_reach := 22.0
@export var damp_fray := 6.0
## Height above the water level (meters) between which the ground stops being
## damp: only the low ground along the water is.
@export var damp_height_from := 1.6
@export var damp_height_to := 4.5
## Albedo of fully damp soil relative to dry soil (multiplies the colour map).
@export var damp_tint := Color(0.5, 0.47, 0.41)
@export_range(0.0, 1.0) var damp_tint_strength := 0.85
## Roughness of damp soil (the colour map alpha, 0.5 is neutral).
@export_range(0.0, 1.0) var damp_roughness := 0.34
## Share of the mud texture on fully damp soil (it thins the grass too).
@export_range(0.0, 1.0) var damp_mud := 0.5
## Around a ford: distance over which the banks are churned mud, and its share.
@export var ford_reach := 34.0
@export_range(0.0, 1.0) var ford_mud := 0.8

@export_group("Colour variation")
## Frequencies (per meter) of the large and the fine colour noise.
@export var color_frequency_large := 0.0045
@export var color_frequency_fine := 0.022
@export var dry_tint := Color(1.0, 0.76, 0.52)
@export_range(0.0, 1.0) var dry_strength := 0.6
@export var lush_tint := Color(0.72, 1.0, 0.7)
@export_range(0.0, 1.0) var lush_strength := 0.5
## Brightness change of the fine noise (0.08 = +-8 %).
@export_range(0.0, 0.5) var fine_variation := 0.12
## Erosion: where soil settled (change in height above `deposit_from` meters,
## full at `deposit_to`) the ground is richer, where it was carried away (below
## `carve_from`, full at `carve_to` meters of cut) it is thinner and paler.
@export var deposit_from := 0.15
@export var deposit_to := 1.5
@export var deposit_tint := Color(0.74, 0.88, 0.68)
@export_range(0.0, 1.0) var deposit_strength := 0.5
@export var carve_from := 1.5
@export var carve_to := 4.5
@export var carve_tint := Color(1.0, 0.92, 0.76)
@export_range(0.0, 1.0) var carve_strength := 0.4

@export_group("Terrain material")
## Tints of the macro variation of Terrain3D (two noises at different scales,
## multiplied with the albedo; white = none) and their scales.
@export var macro_variation_1 := Color(0.9, 0.9, 0.7)
@export var macro_variation_2 := Color(0.86, 0.92, 0.86)
@export_range(0.001, 1.0) var macro_scale_1 := 0.03
@export_range(0.001, 1.0) var macro_scale_2 := 0.085
@export_range(0.0, 1.0) var macro_slope := 0.45
## Sharpness of the height blend between two textures (the alpha of the albedo).
@export_range(0.0, 1.0) var blend_sharpness := 0.7
## Beyond `dual_scale_near` meters, the texture `dual_scale_texture` is also
## sampled at `dual_scale_reduction` times its scale and mixed in, up to
## `dual_scale_far`: the repeating pattern is lost at a distance. Whether it is
## on at all is the graphics preset's choice (`terrain_dual_scaling`).
@export_range(0, 31) var dual_scale_texture := 0
@export var dual_scale_near := 45.0
@export var dual_scale_far := 160.0
@export_range(0.001, 1.0) var dual_scale_reduction := 0.37
