class_name MapData
extends Resource
## One map as the menus list it and the session builds on it. The armies are set down on two opposite sides of
## `field_centre`; how the ground height is read depends on the map (a terrain, or a flat floor).

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
## A map that cannot be loaded yet (the generator, for instance) is listed greyed.
@export var available: bool = false
@export var coming_soon: String = ""
## The scene of the map: ground, sky, light. No unit in it.
@export_file("*.tscn") var scene_path: String = ""
@export_group("Armies on the field")
## The middle of the field on the ground plane (x, z), in metres.
@export var field_centre: Vector2 = Vector2.ZERO
## Direction the armies face each other along, in degrees around the vertical axis (0 = armies on the z axis).
@export var axis_degrees: float = 0.0
## Distance between the first lines of two armies at the start. The AI sees a target within its `sight_range`, so it
## stays inside it (docs/TECH.md 5.12).
@export var start_distance: float = 40.0
## Space between two soldiers in a rank (x) and between two ranks (z), in metres.
@export var spacing: Vector2 = Vector2(2.0, 2.2)
## The flat floor of a map with no terrain is at this height; NAN: the map has a Terrain3D, read its height.
@export var flat_ground_y: float = NAN
@export_group("Generated")
## The map is made from the seed of the match (the generator, phase 7): the seed is the map's too.
@export var generated: bool = false
