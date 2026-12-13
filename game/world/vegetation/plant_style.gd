class_name PlantStyle
extends Resource
## Parameters of a procedural low plant modelled in geometry (reed clump, meadow
## flower clump): see PlantGenerator. Tuned in game/data/vegetation/plants/*.tres.

enum Kind { REED, FLOWER }

@export var style_name := ""
@export var kind := Kind.REED
@export var material: Material

@export_group("Clump")
## Stems (blades) per clump and the radius they grow in, in meters.
@export var stems_min := 12
@export var stems_max := 18
@export var radius := 0.32
@export var height_min := 1.4
@export var height_max := 2.2
## Outward lean of a stem at its tip, in degrees.
@export var lean_min := 6.0
@export var lean_max := 24.0
## Share of the stems that end in a plume or a flower head.
@export_range(0.0, 1.0) var head_share := 0.25

@export_group("Blades")
@export var blade_width := 0.03
## How much a reed stem narrows toward its tip (0 = not at all, 1 = to a point). A
## cattail keeps a stalk thick enough to carry its head in sight from afar.
@export_range(0.0, 1.0) var tip_taper := 0.85
## Leaves around the base of a flower stem.
@export var leaves_per_stem := 2
@export var leaf_length := 0.14
@export var leaf_width := 0.05
@export var base_color := Color(0.16, 0.24, 0.07)
@export var tip_color := Color(0.5, 0.52, 0.2)
## Colour variation between stems (0..1).
@export_range(0.0, 1.0) var color_variation := 0.25

@export_group("Head")
## Reed: a plume (feathery, pale). Cattail: a brown cylinder. Flower: petals.
@export var cattail := false
@export var head_length := 0.12
@export var head_radius := 0.022
@export var head_color := Color(0.28, 0.17, 0.08)
@export var petals := 8
@export var petal_length := 0.035
@export var petal_width := 0.014
@export var petal_color := Color(1, 1, 1)
@export var center_color := Color(0.95, 0.75, 0.1)
@export var center_radius := 0.012

@export_group("Variants and levels of detail")
@export var variants := 4
## Share of the stems kept at each LOD (the kept ones are thicker).
@export var lod_stem_share := PackedFloat32Array([1.0, 0.55, 0.3])
## Segments along a stem at each LOD.
@export var lod_segments := PackedInt32Array([4, 2, 1])
## Farthest distance each LOD is drawn at, for the scatter rule.
@export var lod_ranges := PackedFloat32Array([30.0, 60.0, 110.0])
