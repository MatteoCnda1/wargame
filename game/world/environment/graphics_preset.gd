class_name GraphicsPreset
extends Resource
## One rendering quality level. The Graphics autoload applies it to every scene:
## viewport, environment, sun and grass.

@export var preset_name := ""

@export_group("Resolution")
## 3D render scale (1 = native). Below 1 the image is upscaled with FSR 2.
@export_range(0.5, 1.0, 0.05) var render_scale := 1.0
@export var taa := false
@export var fxaa := false
## Higher values switch mesh LODs sooner (Godot default 1).
@export var mesh_lod_threshold := 1.0

@export_group("Shadows")
@export var sun_shadow_distance := 400.0
@export var sun_shadow_mode := DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
@export var directional_shadow_size := 4096
@export var soft_shadow_quality := RenderingServer.SHADOW_QUALITY_SOFT_LOW

@export_group("Lighting")
@export var ssao := true
@export var ssil := false
## Real-time global illumination: bounce light, lit cave mouths.
@export var sdfgi := false
## SDFGI indirect light multiplier. The coarse cascades (up to 12.8 m cells) turn
## thin trunks and branches into solid columns, which over-darkens forest floors
## even with the foliage left out of the voxelization (see foliage.gdshader).
@export var sdfgi_energy := 1.0
@export var volumetric_fog := false
@export var volumetric_fog_density := 0.0015
@export var glow := true

@export_group("Terrain")
## Two scales of the ground texture of the map's `dual_scale_texture`, blended with
## the distance to hide its repetition: one more texture read per pixel. Measured
## on the RTX 2050 at the bench (docs/TECH.md §3): 1.1 ms in the low preset, 2.1 ms
## in the high one. Off in low. The saved map material has it off; Graphics turns
## it on when the high preset enters the tree.
@export var terrain_dual_scaling := true

@export_group("Grass")
@export var grass_spacing := 0.35
## Cells of grass around the camera per side (odd).
@export var grass_grid := 5

@export_group("Sky")
@export_range(1, 4, 1) var sky_cloud_steps := 3
@export_range(2, 6, 1) var sky_cloud_octaves := 5
@export var sky_radiance_size: Sky.RadianceSize = Sky.RADIANCE_SIZE_128
@export var sky_process_mode: Sky.ProcessMode = Sky.PROCESS_MODE_INCREMENTAL
@export var color_grading := true
