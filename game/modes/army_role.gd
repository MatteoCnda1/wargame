class_name ArmyRole
extends Resource
## One kind of soldier of an army template: what it carries, what it fights with and how large a share of the army it is.

@export var id: StringName = &""
@export var display_name: String = ""
## Share of the army, in parts (3 and 1 make three quarters and one quarter of the soldiers that are not the commander).
@export var weight: int = 1
## What is in the hands at the start (`Unit.WeaponSlot`: 0 sword and shield, 1 bow, 2 crossbow).
@export_enum("sword", "bow", "crossbow") var weapon_slot: int = 0
@export var armor: ArmorData
## Null: the default stats of a soldier (game/data/units/infantry_stats.tres).
@export var stats: UnitStats
## `ai` fights by itself (the duel AI, or the archer AI with a bow or a crossbow); `dummy` stands still (the training dummy).
@export_enum("ai", "dummy") var controller_kind: String = "ai"
