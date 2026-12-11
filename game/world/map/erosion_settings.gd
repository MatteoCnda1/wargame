class_name ErosionSettings
extends Resource
## Hydraulic erosion run by TerrainBuilder on the natural relief (base noise,
## hills, ridges), before the river, roads and caves are cut in. Droplets of
## water run down the slopes, pick up soil where they speed up and drop it where
## they slow down: gullies on the slopes, sediment fans at their feet.
## Heights are divided by `height_unit` so that the droplet constants keep the
## values of the usual particle erosion (Beyer 2015, Lague 2019).

## Meters per erosion cell, a whole divisor of the map size. The change in
## height is upsampled to the 1 m map.
@export_range(1, 8) var cell_size := 2
## Droplets released per cell of the erosion grid.
@export_range(0.0, 8.0) var droplets_per_cell := 0.6
## Steps a droplet lives at most (one cell per step).
@export_range(1, 200) var max_lifetime := 40
## Meters of height for one unit of the droplet constants. Lower values make
## every slope steeper for the droplets, so they cut deeper.
@export var height_unit := 400.0
## Share of the previous direction kept at each step (0 = follow the slope).
@export_range(0.0, 1.0) var inertia := 0.05
## Sediment a droplet can carry per unit of speed, water and drop.
@export var capacity := 4.0
@export var min_capacity := 0.01
@export_range(0.0, 1.0) var erode_speed := 0.3
@export_range(0.0, 1.0) var deposit_speed := 0.3
@export_range(0.0, 1.0) var evaporation := 0.01
@export var gravity := 4.0
## Radius in cells of the brush that removes soil (wider = smoother gullies).
@export_range(1.0, 6.0) var brush_radius := 3.5
## Erosion multiplier inside the plains of the layout: the battle ground stays
## even.
@export_range(0.0, 1.0) var plain_strength := 0.3
