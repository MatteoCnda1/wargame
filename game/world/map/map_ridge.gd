class_name MapRidge
extends Resource
## An elongated ridge along a polyline, with an optional cliff on one side.
## "Right" is the side on the right when walking along the points (x east, z south).

@export var points := PackedVector2Array()
@export var height := 40.0
@export var right_width := 50.0
@export var left_width := 100.0
## Cliff at the foot of the right side, as a fraction of the height (0 = none).
@export_range(0.0, 0.6) var right_cliff := 0.0
## Ruggedness added on the slopes, in meters.
@export var rock_noise := 4.0
## Relative variation of the height along the ridge (0 = constant).
@export_range(0.0, 0.6) var height_variation := 0.3
## Length over which the ridge fades out at both ends.
@export var end_taper := 60.0
