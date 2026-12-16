class_name DifficultyData
extends Resource
## A difficulty of the AI armies: which presets of the duel AI (swordsmen) and of the archer AI it uses.

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
@export var duel_ai: DuelAIDifficulty
@export var ranged_ai: RangedAIDifficulty
