class_name RangedHudStyle
extends Resource
## How the reticle of RangedHud looks (docs/TECH.md 5.6, 5.13). The reticle is the picture of the developer's kit (`assets/ui/2x/hud/reticle.png`
## and, when the arrow cannot go where it points, `reticle_blocked.png`: the shape says it, not a colour, which is lost on a red enemy, on a
## banner, on dry grass). It carries no mark of the drop of the arrow and no aim assist (GDD 14, decision of 17/12/2026).

## How opaque the whole reticle is (the picture, the ring of the draw, with their shadows): a see-through reticle does not hide what the player
## aims at. At 0.5 it is lost on bright grass; the kit's picture already has its own dark outline and partial alpha, so 0.75 keeps it readable
## on grass, sky and a red enemy without drawing the eye.
@export_range(0.1, 1.0) var reticle_opacity: float = 0.75

## The picture is shown at this part of its size in the kit (its arms then lie 14 to 30 px from the centre at the 1080p reference).
@export_range(0.3, 1.5) var reticle_scale: float = 0.8
## How much wider the picture is when the bow is not held up for aiming (0.2 = 20 %): the aim closes it.
@export_range(0.0, 0.6) var reticle_spread: float = 0.2
## Radius (pixels at 1080p) of the ring of the draw and of the reload, just outside the arms of the picture.
@export var ring_radius: float = 42.0
