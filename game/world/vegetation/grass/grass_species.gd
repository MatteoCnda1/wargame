class_name GrassSpecies
extends Resource
## One kind of GPU grass (meadow, tall dry grass, fine tufts): its blades, where it
## grows (density per terrain texture, noise patches) and how it is laid out. A map
## draws one GrassField per species; they share the wind and the clearing mask
## (roads, fords, cave entrances).

@export var species_name := ""
## Particle placement shader material (grass_process.tres or a copy of it with
## another scale, clods and tint).
@export var process_material: ShaderMaterial
## Blade shader material (grass_blade.tres or a copy).
@export var blade_material: ShaderMaterial

@export_group("Distribution")
## Per terrain texture id (grass, rock, dirt, mud, riverbed, forest floor, worn
## grass, scree, rocky grass, mossy rock): share of the clumps kept, 0 = none.
@export var texture_density := PackedFloat32Array()
## Distance between clumps relative to the graphics preset's grass spacing: above 1
## is sparser (and cheaper).
@export_range(0.5, 4.0) var spacing_scale := 1.0
## Patches: the species only grows where a noise (features of `patch_size` meters)
## is above `patch_from`, fully from `patch_to`. 0 / 0 grows everywhere.
@export var patch_size := 40.0
@export_range(0.0, 1.0) var patch_from := 0.0
@export_range(0.0, 1.0) var patch_to := 0.0
## Moves this species' patches relative to the others' (meters, arbitrary).
@export var patch_offset := Vector2.ZERO

@export_group("Clump")
@export var blades_per_clump := 3
@export var blade_width := 0.045
@export var blade_segments := 3
## Blade height range of a clump (relative to its scale) and how far they lean.
@export var blade_height_min := 0.75
@export var blade_height_max := 1.0
@export var blade_lean_min := 0.12
@export var blade_lean_max := 0.35
