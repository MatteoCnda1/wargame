class_name RangedHudStyle
extends Resource
## How the reticle of RangedHud looks when the arrow cannot go where it points (docs/TECH.md 5.6). The shape says it, not the colour
## (a red reticle is lost on a red enemy, on a banner, on dry grass): a cross the width of the plus, in a light colour, with a thick
## dark outline that stays readable on any ground, any sky and any enemy.

## How opaque the whole reticle is (plus, ring of the draw, cross of the blocked shot, with their outlines): a see-through reticle
## does not hide what the player aims at. Around 0.5 it stays readable on any ground without drawing the eye.
@export_range(0.1, 1.0) var reticle_opacity: float = 0.5

## The arms of the cross (the plus of the free reticle turned by 45 degrees).
@export var blocked_color: Color = Color(1.0, 1.0, 1.0, 1.0)
## The outline around each arm and around the centre dot.
@export var blocked_outline_color: Color = Color(0.0, 0.0, 0.0, 1.0)
## Width of the arm of the cross (pixels at 1080p) and the extra width of the outline on each side.
@export var blocked_arm_width: float = 3.0
@export var blocked_outline_width: float = 2.5
