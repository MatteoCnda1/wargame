class_name DeathFacts
extends RefCounted
## What decides how a unit dies, gathered once when it dies (UnitVisual) and handed to the table of
## rules (DeathProfile.choose). Plain data, so the choice can be tested without a unit.

## False for a death without a blow (`kill()`).
var has_blow: bool = false
## Where the blow comes from, as a DeathRule.Sector (FRONT, BACK, LEFT or RIGHT).
var sector: int = DeathRule.Sector.FRONT
## Direction (flat, unit length) the blow shoves the body along; zero without a blow.
var push: Vector3 = Vector3.ZERO
## `Unit.Zone` of the blow.
var zone: int = Unit.Zone.TORSO
var damage: float = 0.0
var heavy: bool = false
## Running (horizontal speed of the unit) when the blow landed. A swing does not count: the simulation
## does not move the body during it.
var moving: bool = false
## Seed of the pick among equivalent variants: a function of the unit and of the tick of the blow.
var seed_value: int = 0
