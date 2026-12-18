class_name GraphicsPreset
extends Resource
## One rendering quality level: what the machine can afford. The Graphics autoload applies
## it to every scene (viewport, environment, sun, camera attributes, grass). How the image
## looks (strength of the fog, the grading, the occlusion...) is the LookProfile's job.
##
## Each effect has two switches: the in-match one (`ssao`, `ssil`, `sdfgi`, `volumetric_fog`,
## `dof_far`) and the out-of-match one (`cinema_*`), used by the cinematic looks (title
## screen, slow motion, free camera), where a heavier image is affordable even on the low
## preset: nothing else runs on the title screen, and a slow motion in match runs the
## same heavier image for a few seconds (the low preset costs about 5 ms more then).

@export var preset_name := ""

@export_group("Resolution and anti-aliasing")
## 3D render scale (1 = native). Below 1 the image is upscaled with FSR 2.
@export_range(0.5, 1.0, 0.05) var render_scale := 1.0
## Temporal anti-aliasing: the only one that calms the shimmer of thin grass blades.
@export var taa := false
@export var fxaa := false
## Out of match, the image is always temporal when this is set.
@export var cinema_taa := false
## Dithering of the final image: no colour banding in the sky and the fog.
@export var debanding := true
## Higher values switch mesh LODs sooner (Godot default 1).
@export var mesh_lod_threshold := 1.0

@export_group("Shadows")
@export var sun_shadow_distance := 400.0
@export var sun_shadow_mode := DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
## End of the first three cascades as a fraction of `sun_shadow_distance`. The first one
## serves the view at a man's height (the units and the ground at their feet), the next
## ones the tactical view. Unused splits (2 cascades use only the first) are ignored.
@export var sun_shadow_split_1 := 0.06
@export var sun_shadow_split_2 := 0.18
@export var sun_shadow_split_3 := 0.45
## Multiplier of the look's `sun_angular_distance`, the width of the soft edge of the shadows
## that grows with the distance from the caster (the sun's own size). 0 gives shadows of a
## fixed softness: measured at 1.9 ms on the RTX 2050 at the map bench (docs/TECH.md §3).
@export_range(0.0, 2.0, 0.05) var sun_penumbra_scale := 1.0
@export var directional_shadow_size := 4096
@export var soft_shadow_quality := RenderingServer.SHADOW_QUALITY_SOFT_LOW

@export_group("Lighting")
@export var ssao := true
@export var ssil := false
## Real-time global illumination: bounce light, lit cave mouths.
@export var sdfgi := false
@export var volumetric_fog := false
@export var glow := true
## Blur of the far distance (CameraAttributesPractical). Never on in match: the
## enemies must stay sharp. The cinematic looks switch it on.
@export var dof_far := false
@export var cinema_ssao := true
@export var cinema_ssil := false
@export var cinema_sdfgi := false
@export var cinema_volumetric_fog := false
@export var cinema_dof_far := false

@export_group("Screen-space effect quality")
@export var ssao_quality: RenderingServer.EnvironmentSSAOQuality = RenderingServer.ENV_SSAO_QUALITY_MEDIUM
@export var ssao_half_size := true
@export var ssao_blur_passes := 2
## Adaptive-sample target, and the distances (m) where the effect fades out (SSAO and SSIL).
@export_range(0.0, 4.0, 0.05) var ssao_adaptive_target := 0.5
@export var ssao_fadeout_from := 50.0
@export var ssao_fadeout_to := 300.0
@export var ssil_quality: RenderingServer.EnvironmentSSILQuality = RenderingServer.ENV_SSIL_QUALITY_MEDIUM
@export var ssil_half_size := true
@export var ssil_blur_passes := 4
@export_range(0.0, 4.0, 0.05) var ssil_adaptive_target := 0.5
@export var ssil_fadeout_from := 50.0
@export var ssil_fadeout_to := 300.0
## Quality of the far-field blur and its bokeh (RenderingServer.DOFBlurQuality).
@export var dof_quality: RenderingServer.DOFBlurQuality = RenderingServer.DOF_BLUR_QUALITY_LOW
@export var dof_use_jitter := true

@export_group("Global illumination")
## The map is 1 km wide: many cascades with large cells reach the far hills. The cascades
## cover 128 cells each, from `sdfgi_min_cell_size` up, each twice the previous one.
@export_range(1, 8, 1) var sdfgi_cascades := 6
@export var sdfgi_min_cell_size := 0.4
@export var sdfgi_use_occlusion := true
## Vertical resolution of the cells relative to the horizontal one: the relief of the
## map is gentle, so less than 100 % saves memory and time.
@export var sdfgi_y_scale: Environment.SDFGIYScale = Environment.SDFGI_Y_SCALE_100_PERCENT
@export var sdfgi_ray_count: RenderingServer.EnvironmentSDFGIRayCount = RenderingServer.ENV_SDFGI_RAY_COUNT_16
@export var sdfgi_frames_to_converge: RenderingServer.EnvironmentSDFGIFramesToConverge = RenderingServer.ENV_SDFGI_CONVERGE_IN_10_FRAMES
@export var sdfgi_frames_to_update_light: RenderingServer.EnvironmentSDFGIFramesToUpdateLight = RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_4_FRAMES

@export_group("Volumetric fog")
## Froxel grid: `volume_size` cells across the screen, `volume_depth` slices in depth.
@export var volumetric_fog_volume_size := 64
@export var volumetric_fog_volume_depth := 64
## Smooths the grid (a blur): costs a pass, hides the cell pattern of the sun shafts.
@export var volumetric_fog_filter := true
## Temporal reprojection of the fog (less noise, a slight lag when the camera turns).
@export var volumetric_fog_reprojection := true
@export_range(0.5, 0.99, 0.01) var volumetric_fog_reprojection_amount := 0.9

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


## Whether an effect is on for a look: the in-match switch, or the out-of-match one for a
## cinematic look.
func wants(effect: StringName, cinematic: bool) -> bool:
	return bool(get(("cinema_" + effect) if cinematic else effect))
