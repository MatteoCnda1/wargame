class_name MatchCatalog
extends Resource
## Every list the menus offer and every default they start from: the modes, the maps, the army templates, the
## difficulties, plus the tips of the loading screen. One Resource (game/data/match/match_catalog.tres), so that
## nothing of this is written in the code (CLAUDE.md: balance in `.tres`).

const DEFAULT_PATH: String = "res://game/data/match/match_catalog.tres"

@export var modes: Array[ModeData] = []
@export var maps: Array[MapData] = []
@export var army_templates: Array[ArmyTemplate] = []
@export var difficulties: Array[DifficultyData] = []
## What decides a match when its time is up (`MatchSetup.end_rule`).
@export var end_rules: Array[EndRuleData] = []
## The name of each army by `army_id` (the colours are the `ArmyPalette`'s, in the same order).
## The layout of an army at the start of a match.
@export var formation: FormationData
@export var army_names: PackedStringArray = PackedStringArray()
@export var default_difficulty_id: StringName = &"normal"
## Advice shown on the loading screen, one at a time.
@export var tips: PackedStringArray = PackedStringArray()
## The scenes of the debug menu: label and path, in pairs, in this order (the sandbox is the first).
@export var debug_scenes: PackedStringArray = PackedStringArray()

static var _shared: MatchCatalog


## The shipped catalog (loaded once).
static func current() -> MatchCatalog:
	if _shared == null:
		_shared = load(DEFAULT_PATH) as MatchCatalog
	return _shared


func mode(mode_id: StringName) -> ModeData:
	for item: ModeData in modes:
		if item.id == mode_id:
			return item
	return null


func map(map_id: StringName) -> MapData:
	for item: MapData in maps:
		if item.id == map_id:
			return item
	return null


func army_template(template_id: StringName) -> ArmyTemplate:
	for item: ArmyTemplate in army_templates:
		if item.id == template_id:
			return item
	return null


func difficulty(difficulty_id: StringName) -> DifficultyData:
	for item: DifficultyData in difficulties:
		if item.id == difficulty_id:
			return item
	return null


func end_rule(rule_id: StringName) -> EndRuleData:
	for item: EndRuleData in end_rules:
		if item.id == rule_id:
			return item
	return null


func army_name(army_id: int) -> String:
	if army_names.is_empty():
		return "Armée %d" % (army_id + 1)
	return army_names[posmod(army_id, army_names.size())]


## The maps a mode offers, in the mode's order (every map when it names none).
func maps_for(mode_data: ModeData) -> Array[MapData]:
	var result: Array[MapData] = []
	if mode_data.map_ids.is_empty():
		result.assign(maps)
		return result
	for map_id: StringName in mode_data.map_ids:
		var found := map(map_id)
		if found != null:
			result.append(found)
	return result


## A setup with every default of a mode: the player's army 0 against the AI's army 1, the first map and the first
## templates, the default size, difficulty and duration.
func default_setup(mode_id: StringName, rng_seed: int = 0) -> MatchSetup:
	var chosen := mode(mode_id)
	var setup := MatchSetup.new()
	if chosen == null:
		return setup
	setup.mode_id = mode_id
	setup.rng_seed = rng_seed
	var offered := maps_for(chosen)
	if not offered.is_empty():
		setup.map_id = offered[0].id
	setup.difficulty_id = default_difficulty_id
	setup.duration_seconds = chosen.default_duration_seconds
	setup.end_rule = chosen.end_rule_ids[0] if not chosen.end_rule_ids.is_empty() else MatchSetup.DEFAULT_END_RULE
	var size: int = chosen.default_army_size
	for i: int in chosen.max_armies:
		var human: bool = i == 0
		var templates: Array[StringName] = chosen.player_template_ids if human else chosen.enemy_template_ids
		var template: StringName = templates[0] if not templates.is_empty() else &""
		setup.armies.append(ArmySetup.make(i, setup.local_player_id if human else 0, template, size))
	return setup
