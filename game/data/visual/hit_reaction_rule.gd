class_name HitReactionRule
extends Resource
## One line of the table that picks a reaction (HitReactionProfile.rules): conditions on the blow and
## on the unit that reacts, and the reactions it may play. The first rule that holds wins; when it
## lists several, the pick is seeded by the unit and the tick of the blow.

## Who reacts, and to what.
enum Role {
	ANY,
	## The unit struck by a blow it did not parry.
	STRUCK,
	## The unit that parried the blow with its shield.
	PARRIED_BY_ME,
	## The unit whose blade was parried.
	MY_BLADE_PARRIED,
	## The unit whose blade struck: it stops at the surface.
	MY_BLADE_LANDED,
	## Both units of a shield clash.
	CLASH,
}

enum Sector { ANY, FRONT, BACK, LEFT, RIGHT }
enum Condition { ANY, YES, NO }

@export var role: Role = Role.ANY
## `Unit.Zone` of the blow, or -1 for any.
@export_range(-1, 3) var zone: int = -1
## Where the blow comes from, as seen by the unit that reacts.
@export var sector: Sector = Sector.ANY
## A heavy attack, or a blow whose damage reaches `HitReactionProfile.heavy_damage`.
@export var heavy: Condition = Condition.ANY
## Ids of the HitReactions this rule may play.
@export var reactions: Array[StringName] = []
