class_name MapPath
extends Resource
## A road or track that flattens and paints the terrain.

@export var points := PackedVector2Array()
@export var width := 5.0
## Window used to smooth the road profile, in meters.
@export var smoothing := 40.0
