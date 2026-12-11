class_name MovementRules
extends Resource
## Where foot soldiers can go, beyond what the navigation mesh settings cover
## (agent size, climb, slope). Read by the map builder for the navigation bits
## of the terrain, and later by the units.

## Water deeper than this (meters) cannot be waded.
@export var max_wade_depth := 0.9
