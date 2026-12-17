class_name HorseLine
extends Resource
## A line of horses behind an army, as the map's data gives it (AmbienceSettings.horse_lines): men-at-arms of the XIVth century
## (Crecy, Poitiers, Azincourt) fought on foot, and their mounts were kept together behind the lines. Nothing is displayed:
## it is only a place where the horses are heard.

## The army the horses belong to.
@export var army_id: int = 0
## Where they stand (x, z of the map; the ground gives the height).
@export var position: Vector2 = Vector2.ZERO
## How many horses: more of them are heard more often.
@export var horses: int = 12
## Radius (m) of the line: each sound comes from a point of it.
@export var radius: float = 16.0
