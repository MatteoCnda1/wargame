class_name CaveStyle
extends Resource
## How the openings of a cave look: the notch cut into the hillside, the shape
## of the opening, the rock frame and what hides it (ferns, roots, mist).
## One Resource per style, in game/data/caves/. A MapCave points to one; a
## cave without style keeps the plain tunnel mouth.
##
## Planned styles, not built yet: a plank door set into the rock, and an
## opening beside a waterfall.

enum Kind {
	## Rock cleft overgrown with ferns and roots.
	NATURAL_CLEFT,
	## Rock cleft shored up by two old posts and a lintel.
	TIMBERED,
}

@export var style_name := "natural_cleft"
@export var kind := Kind.NATURAL_CLEFT

@export_group("Notch")
## Height of the rock wall above the top of the opening, in meters.
@export var wall_height := 4.5
## Rise over run of the wall (2.2 = 66 degrees).
@export var wall_steepness := 2.2
## Height of the flanks on both sides of the notch, above the floor.
@export var flank_height := 5.5
## Rise over run of the flanks.
@export var flank_steepness := 1.8
## Free ground on each side of the opening between it and the flank walls.
@export var corridor_margin := 2.2
## Distance out of the opening over which the flanks fade into the hillside.
@export var notch_length := 11.0
## Length of floor kept level with the tunnel floor.
@export var flat_length := 3.0
## Width of the ledge behind the top of the wall, before the hillside resumes.
@export var ledge_width := 7.0
## Height of the crags on the wall (meters) and their size.
@export var crag_amplitude := 0.7
@export var crag_scale := 0.16

@export_group("Opening")
## Shape of the arch: 2 is a half ellipse, higher is squarer.
@export var arch_power := 2.2
## One side of the opening is higher than the other by this share of its height.
@export var tilt := 0.3
## Irregularity of the outline, as a share of the opening size, and its
## frequency along the arch.
@export var roughness := 0.2
@export var roughness_frequency := 2.6
## How far into the tunnel the irregular shape fades into the plain arch.
@export var blend_length := 7.0
## Width of the rock skin laid over the wall around the opening: on the sides
## and over the top (it must hide the cut in the terrain, which is coarse).
@export var skin_side := 2.2
@export var skin_top := 5.2
## Share of the skin width that varies along the outline, so that its edge
## is not a regular band.
@export_range(0.0, 0.6) var skin_irregularity := 0.2

@export_group("Rock frame")
## Share of the opening width, on each side, taken by the jamb rocks, and the
## size of the rocks relative to the opening height.
@export var jamb_inset := 0.1
@export var jamb_size := 1.0
@export var overhang_depth := 1.6
@export var lintel_size := 1.0

@export_group("Timber")
## Post and lintel sections, in meters, and the lean of the frame in degrees.
@export var timber_post := 0.46
@export var timber_lean := 3.5
@export var timber_material: Material

@export_group("Vegetation")
@export var ferns := 24
## Size of the ferns relative to the model (about 0.6 m wide).
@export var fern_scale_min := 2.0
@export var fern_scale_max := 3.2
@export var roots := 8
@export var root_length := 3.4
## Radius of the thickest roots, in meters.
@export var root_radius := 0.1
@export var root_material: Material

@export_group("Mist")
## Depth of the mist from the opening, in meters.
@export var mist_depth := 8.0
@export var mist_density := 0.18
@export var mist_color := Color(0.62, 0.68, 0.72)

@export_group("Wet ground")
## Radius of the damp, dark ground in front of the opening.
@export var wet_radius := 6.0
