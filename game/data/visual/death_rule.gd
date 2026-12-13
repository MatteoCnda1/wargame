class_name DeathRule
extends Resource
## One line of the table that picks a death (DeathProfile.rules): conditions on the fatal blow and on
## the victim, and the variants allowed when they all hold. The first rule that holds wins; when it
## lists several variants the pick is seeded by the unit and the tick of the blow.

enum Sector { ANY, FRONT, BACK, LEFT, RIGHT }
enum Condition { ANY, YES, NO }

## `Unit.Zone` of the blow, or -1 for any.
@export_range(-1, 3) var zone: int = -1
## Where the blow comes from, as seen by the victim (ANY, FRONT, BACK, LEFT, RIGHT).
@export var sector: Sector = Sector.ANY
## A blow was dealt (false for `kill()`: a death without a blow).
@export var blow: Condition = Condition.ANY
## A heavy attack, or a blow whose damage reaches `DeathProfile.heavy_damage`.
@export var heavy: Condition = Condition.ANY
## The victim was running, or lunging with a swing, when the blow landed.
@export var moving: Condition = Condition.ANY
## Ids of the DeathVariants this rule may play.
@export var variants: Array[StringName] = []
