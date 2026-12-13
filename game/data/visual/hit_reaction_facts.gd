class_name HitReactionFacts
extends RefCounted
## What decides how a unit reacts to a blow, gathered once when the blow lands (UnitVisual) and
## handed to the table of rules (HitReactionProfile.choose). Plain data: the choice can be tested
## without a unit.

var role: int = HitReactionRule.Role.STRUCK
## Where the blow comes from, as a HitReactionRule.Sector (FRONT, BACK, LEFT or RIGHT).
var sector: int = HitReactionRule.Sector.FRONT
## `Unit.Zone` of the blow.
var zone: int = Unit.Zone.TORSO
var heavy: bool = false
## Flat unit vector along which the blow pushes the unit that reacts (from the blow to the body).
var push: Vector3 = Vector3.ZERO
## Seed of the pick among equivalent reactions: a function of the unit and of the tick of the blow.
var seed_value: int = 0
