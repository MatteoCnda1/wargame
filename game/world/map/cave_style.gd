class_name CaveStyle
extends Resource
## How the openings of a cave look: the trench cut into the hillside, the shape
## of the opening, the rock around it and what hides it (bushes, roots, mist).
## One Resource per style, in game/data/caves/. A MapCave points to one; a
## cave without style keeps the plain tunnel mouth.
##
## The terrain is only ever cut, never built up: the opening is set back into
## the hill (`recess`) until the natural ground stands high enough above it,
## and a trench leads to it.
##
## Planned styles, not built yet: a plank door set into the rock, and an
## opening beside a waterfall.

enum Kind {
	## Rock cleft hidden by bushes and roots.
	NATURAL_CLEFT,
	## Rock cleft shored up by two old posts and a lintel.
	TIMBERED,
}

@export var style_name := "natural_cleft"
@export var kind := Kind.NATURAL_CLEFT

@export_group("Trench")
## Rock kept above the top of the opening at the foot of the wall, in meters:
## the opening is set back into the hill until the natural ground reaches
## that height over its whole width.
@export var wall_margin := 3.0
## Smallest and largest set-back of the opening from the point where the tunnel
## path meets the hillside, in meters.
@export var recess_min := 2.0
@export var recess_max := 26.0
## Rise over run of the back wall of the trench (5 = 79 degrees: the opening must not sit under a sloping ceiling) and of its
## side walls. The ground is only cut: where the hill is lower than these
## surfaces it stays as it is.
@export var wall_steepness := 5.0
@export var flank_steepness := 1.8
## Free ground on each side of the opening between it and the side walls.
@export var corridor_margin := 1.6
## Steepest descent of the trench floor past the hillside, per meter: the
## floor then follows the natural ground (no fill) while it is gentler.
@export var trench_slope := 0.6
## Width of ground, on each side of the opening, that may be filled to keep
## the floor level (beyond it the ground is only cut).
@export var floor_fill_margin := 0.6
## Height of the crags on the wall (meters) and their size.
@export var crag_amplitude := 0.7
@export var crag_scale := 0.16
## Distance around the cut over which the ground is painted as rock (the
## wall blends into the outcrops around it), meters.
@export var rock_paint_radius := 12.0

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
## How far inside the terrain wall the rings of the tunnel are pushed back, and
## how far past the wall the tunnel is blended (meters beyond the wall depth).
@export var clamp_margin := 3.0

@export_group("Rock skin")
## Width of the rock skin laid over the wall around the opening: on the sides
## and over the top (it must hide the cut in the terrain, which is coarse).
@export var skin_side := 2.2
@export var skin_top := 6.5
## Share of the skin width that varies along the outline, so that its edge
## is not a regular band.
@export_range(0.0, 0.6) var skin_irregularity := 0.2
## Rings of the skin, from the opening outwards (share of the skin width), and
## how far each stands off the terrain wall in meters. The last ring sinks into
## the terrain to hide the edge. Both arrays have the same length.
@export var skin_rings := PackedFloat32Array([0.0, 0.18, 0.4, 0.68, 1.0])
@export var skin_lift := PackedFloat32Array([0.0, 0.1, 0.3, 0.34, -0.5])
## Bulges of the skin, in meters.
@export var skin_crag := 0.45
## Floor laid in front of the opening and under the wall, with collision: how
## far it goes out of the opening, how far into the hill, and the extra width
## on each side.
@export var threshold_out := 3.2
@export var threshold_in := 2.5
@export var threshold_side := 2.2

@export_group("Rock frame")
## Share of the opening width, on each side, taken by the jamb rocks, and the
## size of the rocks relative to their model.
@export var jamb_inset := 0.1
@export var jamb_size := 1.0
## Closed rocks heaped over the lintel and along the outline, and their size.
@export var outline_rocks := 5
@export var lintel_size := 1.0
## Flat plates of scanned rock laid on the wall, far enough from the opening
## to leave it clear.
@export var wall_plates := 0
## Level of detail bias of the rocks (above 1 they switch to coarser meshes
## sooner), to keep their triangles in check.
@export var rock_lod_bias := 2.0

@export_group("Timber")
## Post and lintel sections, in meters, and the lean of the frame in degrees.
@export var timber_post := 0.46
@export var timber_lean := 3.5
## Gap between the posts and the wall of the opening, in meters.
@export var timber_gap := 0.05
@export var timber_material: Material

@export_group("Vegetation")
## Bushes in front of the trench and along its edges.
@export var bushes := 9
## Size of the bushes relative to the model.
@export var bush_scale_min := 1.4
@export var bush_scale_max := 2.4
## Fallen branches lying across the trench.
@export var branches := 2
@export var roots := 7
@export var root_length := 3.4
## Radius of the thickest roots, in meters.
@export var root_radius := 0.1
@export var root_material: Material
## Distance beyond which the bushes and branches of an opening are not drawn.
@export var vegetation_range := 120.0

@export_group("Mist")
## Depth of the mist into the tunnel and how far it spills out of the opening,
## in meters.
@export var mist_depth := 8.0
@export var mist_spill := 1.6
@export var mist_density := 0.5
@export var mist_color := Color(0.74, 0.8, 0.84)
## Height of the mist above the floor, as a share of the opening height.
@export_range(0.1, 1.0) var mist_height := 0.55
## Opacity of the fade card (low preset) and the spread of its soft edge.
@export_range(0.0, 1.0) var mist_card_strength := 0.7

@export_group("Wet ground")
## Radius of the damp, dark ground in front of the opening.
@export var wet_radius := 6.0
