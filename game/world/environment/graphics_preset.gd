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
@export var volumetric_fog := false
@export var volumetric_fog_density := 0.0015
@export var glow := true

@export_group("Grass")
@export var grass_spacing := 0.35
## Cells of grass around the camera per side (odd).
@export var grass_grid := 5
