class_name MapCave
extends Resource
## A cave tunnel. Points are (x, floor offset, z): the floor offset is relative to
## the terrain height at the first point. The first point is always an opening.

@export var points := PackedVector3Array()
## Tunnel width at each point.
@export var widths := PackedFloat32Array()
## Tunnel height at each point.
@export var heights := PackedFloat32Array()
## When false the cave is a dead end closed by a rounded wall.
@export var open_end := true
## Length of the ramp-shaped trench dug in front of each opening.
@export var approach_length := 25.0
## How the openings look (notch in the hillside, irregular outline, rock frame,
## vegetation, mist). None: plain tunnel mouths.
@export var style: CaveStyle
