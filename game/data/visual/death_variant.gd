class_name DeathVariant
extends Resource
## One way to die: the clip the body plays, when physics takes over, and how hard the blow shoves it.
## Presentation only: the simulation never reads it. A set of variants and the rules that choose among
## them make a DeathProfile (game/data/visual/death_profile.tres).
##
## Several variants may share a clip: the heavy blow from the left plays the clip of the blow from
## the left, with a stronger push and an earlier hand-over.

## Short name used by the rules, the tests and the gallery captions.
@export var id: StringName = &"collapse"
## Caption of the review videos (English, short).
@export var label: String = "Collapse"
## Clip of the animation library (assets/animations/humanoid_v1.res).
@export var clip: StringName = &"death_collapse"
## Seconds of the clip played before the body is handed over to the ragdoll. At or after the end of
## the clip the body lies down on its own: the hand-over is then skipped (and the clip alone is what
## plays when 20 ragdolls already run).
@export var ragdoll_at: float = 0.4
## Multiplies the push of the fatal blow (`UnitVisualTuning.ragdoll_impulse`).
@export var push_scale: float = 1.0
## Share of the push applied at the point of impact, on the bone that was hit (the rest is shared by
## the whole body). A high share spins the body around the hit; a low one throws it as one piece.
@export var impact_share: float = 0.5
## Share of the speed of the clip that the bodies keep when physics takes over (1 = the fall goes on
## exactly as the clip was moving, 0 = the body starts from rest).
@export var inherit_share: float = 1.0
