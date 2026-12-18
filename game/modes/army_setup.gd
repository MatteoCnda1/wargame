class_name ArmySetup
extends Resource
## One army of a match: who plays it, from which ready-made template, and how many soldiers. A plain
## data object like `MatchSetup`, which holds a list of them (docs/TECH.md 5.14). `army_id` and
## `player_id` are written everywhere so that a second human player, later, is only another entry.

## The army's number: it picks its colour (`ArmyPalette`) and is the `Unit.army_id` of its soldiers.
@export var army_id: int = 0
## The human who plays this army (1, 2, ...), or 0: the army is played by the AI.
@export var player_id: int = 0
## `ArmyTemplate.id` in the catalog.
@export var template_id: StringName = &""
## Soldiers in the army, the commander included.
@export var size: int = 1


static func make(army: int, player: int, template: StringName, soldiers: int) -> ArmySetup:
	var setup := ArmySetup.new()
	setup.army_id = army
	setup.player_id = player
	setup.template_id = template
	setup.size = soldiers
	return setup


func is_human() -> bool:
	return player_id > 0


func to_dict() -> Dictionary:
	return {"army_id": army_id, "player_id": player_id, "template_id": String(template_id), "size": size}


static func from_dict(data: Dictionary) -> ArmySetup:
	return make(int(data.get("army_id", 0)), int(data.get("player_id", 0)), StringName(str(data.get("template_id", ""))), int(data.get("size", 1)))
