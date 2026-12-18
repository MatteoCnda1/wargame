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
## How much of the army colour the body takes (0 keeps the model's own colour, 1 replaces it). 0.3: the soldier wears undyed linen with a light vegetable dye of his army (woad, madder...); the livery comes with the surcoat.
@export_range(0.0, 1.0) var body_mix: float = 0.5
## The same for the joints of the mannequin (its second material).
@export_range(0.0, 1.0) var joints_mix: float = 0.0
## The same for the face of the shield.
@export_range(0.0, 1.0) var shield_mix: float = 0.9


## The colour of an army (the first one for a palette with no colour at all).
func color_for(army_id: int) -> Color:
	if colors.is_empty():
		return Color.WHITE
	return colors[posmod(army_id, colors.size())]

## The colour of the charge painted on the shield of each army (the field is `colors`), and which of the eight charges of the atlas it is.
## Weapon shaders take both as parameters of the instance (WeaponModel.set_army), so every army has its own shield with one shared material.
@export var charge_colors: Array[Color] = [
	Color(0.92, 0.90, 0.82), Color(0.95, 0.85, 0.35), Color(0.92, 0.90, 0.82), Color(0.15, 0.14, 0.13), Color(0.60, 0.15, 0.15),
]
@export var charge_cells: PackedInt32Array = PackedInt32Array([0, 1, 2, 3, 4])


func charge_color_for(army_id: int) -> Color:
	if charge_colors.is_empty():
		return Color(0.92, 0.9, 0.82)
	return charge_colors[posmod(army_id, charge_colors.size())]


func charge_cell_for(army_id: int) -> int:
	if charge_cells.is_empty():
		return 0
	return charge_cells[posmod(army_id, charge_cells.size())]
