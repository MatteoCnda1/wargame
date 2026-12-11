class_name MapRiver
extends Resource
## A river with a flat water surface carved into a valley.

@export var points := PackedVector2Array()
@export var width := 16.0
@export var depth := 1.8
@export var water_level := 15.0
## Height of the valley floor above the water.
@export var bank_height := 1.0
## Distance from the river edge over which the terrain descends into the valley.
@export var valley_width := 50.0
@export var fords: Array[MapFord] = []
