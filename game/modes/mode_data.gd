class_name ModeData
extends Resource
## One game mode as the menus show it and the match rules read it (GDD section 2). The shipped ones are the `.tres`
## files of game/data/match/modes/. A mode that is not made yet stays in the list with `available` off: the menu
## shows it greyed, with its `coming_soon` line.

@export var id: StringName = &""
@export var display_name: String = ""
## What the mode is, in two or three sentences (shown next to the list).
@export_multiline var description: String = ""
@export var available: bool = false
## Why it cannot be chosen yet, and what it waits for (shown instead of the settings).
@export var coming_soon: String = ""
## What ends the match (`MatchRules.Rule`): the last army standing. Other rules arrive with their modes.
@export_enum("last_army") var rule: String = "last_army"
@export_group("Armies")
@export var min_armies: int = 2
@export var max_armies: int = 2
## The army templates the player may take, and the opponent's (`ArmyTemplate.id`); the first of each is the default.
@export var player_template_ids: Array[StringName] = []
@export var enemy_template_ids: Array[StringName] = []
## The numbers of soldiers per army offered, and the one chosen first. A single value hides the choice.
@export var army_sizes: PackedInt32Array = PackedInt32Array([1])
@export var default_army_size: int = 1
@export_group("Map and time")
## The maps offered (`MapData.id`), the first being the default. Empty: every map.
@export var map_ids: Array[StringName] = []
## The match lengths offered in seconds (0 = no limit) and the one chosen first.
@export var durations_seconds: PackedInt32Array = PackedInt32Array([0])
@export var default_duration_seconds: int = 0
## What decides the match when the time is up (`EndRuleData.id`), the first being the default. A single one hides the choice;
## empty: the default rule only.
@export var end_rule_ids: Array[StringName] = []
@export_group("Rules")
## The match is lost the moment the player's army has no soldier left (GDD 3: until then, a dead player takes another
## soldier of the army).
@export var ends_when_player_army_dies: bool = true
## The player's soldier is replaced by another of the army when it dies (GDD 3).
@export var takeover_on_death: bool = true


func max_army_size() -> int:
	var largest: int = 1
	for size: int in army_sizes:
		largest = maxi(largest, size)
	return largest
