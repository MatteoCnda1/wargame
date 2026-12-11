class_name TreeSpecies
extends Resource
## Parameters of a procedurally generated tree species (see TreeGenerator).

enum Kind { BROADLEAF, CONIFER }

@export var species_name := ""
@export var kind := Kind.BROADLEAF

@export_group("Trunk")
@export var height_min := 12.0
@export var height_max := 17.0
@export var trunk_radius := 0.4
## Random lean of the trunk, in degrees.
@export var trunk_lean := 4.0
@export var trunk_wiggle := 0.4

@export_group("Branches")
## Broadleaf crown radius as a fraction of the height: branches and twigs grow
## toward this envelope.
@export var crown_width := 0.35
## Fraction of the height where branches start.
@export_range(0.0, 0.9) var crown_start := 0.35
@export var branch_count := 9
## Angle between the trunk and the branches, in degrees.
@export var branch_angle := 50.0
## Conifer: branch length as a fraction of the tree height. Broadleaf: fraction
## of the distance to the crown envelope.
@export var branch_length := 0.45
## Positive curves branches up, negative makes them droop.
@export var branch_curve := 0.25
@export var twigs_per_branch := 4
## Conifer: unused. Broadleaf: maximum twig length as a fraction of the height.
@export var twig_length := 0.45

@export_group("Foliage")
@export var leaf_card_size := 1.4
## Leaf cards per meter of twig (broadleaf) or branch (conifer).
@export var leaf_density := 1.6
## Atlas regions (UV rectangles) of the foliage texture; one is picked per card.
@export var leaf_regions: Array[Rect2] = [Rect2(0, 0, 1, 1)]
@export var bark_material: Material
@export var leaf_material: Material
## Share of the leaf cards kept at each LOD; the kept cards grow to keep the
## foliage area.
@export var lod_leaf_share := PackedFloat32Array([1.0, 0.4, 0.15])

@export_group("Instances")
## Uniform scale range applied when scattering.
@export var scale_min := 0.85
@export var scale_max := 1.2
