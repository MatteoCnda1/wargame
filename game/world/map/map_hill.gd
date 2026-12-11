class_name MapHill
extends Resource
## A rounded hill added to the base terrain.

@export var center := Vector2.ZERO
@export var radius := 100.0
@export var height := 20.0
## Fraction of the radius that stays flat on top (0 = peak, 0.5 = wide plateau).
@export_range(0.0, 0.9) var plateau := 0.0
## How much the outline is distorted by noise (0 = perfect circle).
@export_range(0.0, 0.6) var irregularity := 0.25
