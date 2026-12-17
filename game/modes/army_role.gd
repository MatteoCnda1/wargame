class_name ArmyRole
extends Resource
## One kind of soldier of an army template: what it carries, what it fights with and how large a share of the army it is.

@export var id: StringName = &""
@export var display_name: String = ""
## The name for several soldiers; empty: the name and an s.
@export var plural_name: String = ""
## Share of the army, in parts (3 and 1 make three quarters and one quarter of the soldiers that are not the commander).
@export var weight: int = 1
## What is in the hands at the start (`Unit.WeaponSlot`: 0 sword and shield, 1 bow, 2 crossbow).
@export_enum("sword", "bow", "crossbow") var weapon_slot: int = 0
@export var armor: ArmorData
## Null: the default stats of a soldier (game/data/units/infantry_stats.tres).
@export var stats: UnitStats
## `ai` fights by itself (the duel AI, or the archer AI with a bow or a crossbow); `dummy` stands still (the training dummy).
@export_enum("ai", "dummy") var controller_kind: String = "ai"


## "1 archer", "6 archers".
func count_text(count: int) -> String:
	var name_text := display_name.to_lower()
	if count > 1:
		name_text = plural_name.to_lower() if not plural_name.is_empty() else name_text + "s"
	return "%d %s" % [count, name_text]
