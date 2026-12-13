class_name ArmyPalette
extends Resource
## The colour of each army on the field (presentation only), so that two sides can be told apart from
## far away. `army_id` picks a colour (wrapping when there are more armies than colours). The shipped
## instance is game/data/visual/army_palette.tres. Colours avoid the purple of the mannequin's joints.

## One colour per army, indexed by `army_id`.
@export var colors: Array[Color] = [
	Color(0.20, 0.42, 0.90), Color(0.86, 0.20, 0.20), Color(0.25, 0.68, 0.30),
	Color(0.95, 0.78, 0.15), Color(0.92, 0.92, 0.88),
]
## How much of the army colour the body takes (0 keeps the model's own colour, 1 replaces it).
@export_range(0.0, 1.0) var body_mix: float = 1.0
## The same for the joints of the mannequin (its second material).
@export_range(0.0, 1.0) var joints_mix: float = 0.0
## The same for the face of the shield.
@export_range(0.0, 1.0) var shield_mix: float = 0.9


## The colour of an army (the first one for a palette with no colour at all).
func color_for(army_id: int) -> Color:
	if colors.is_empty():
		return Color.WHITE
	return colors[posmod(army_id, colors.size())]
