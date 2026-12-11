class_name MapZone
extends Resource
## A soft circular zone (plain, forest...) with a noisy outline.

@export var center := Vector2.ZERO
@export var radius := 50.0
## Width of the soft edge, in meters.
@export var falloff := 25.0
@export_range(0.0, 0.6) var irregularity := 0.3
