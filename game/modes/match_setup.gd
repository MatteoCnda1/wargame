class_name MatchSetup
extends Resource
## Everything that decides how a match starts, and nothing else: the mode, the map, the seed, the armies, the difficulty
## of the AI and the duration (docs/TECH.md 5.13). The same setup gives the same match (every random draw of the
## match comes from `rng_seed`, see `seed_for`). It is plain data, written to and read from a dictionary
## (`to_dict` / `from_dict`) so that it can be saved, replayed and, in phase 10, sent: the host builds it, every client
## receives it. Lists and defaults come from the catalog (game/data/match/), never from here.

const FORMAT_VERSION: int = 1
## Largest seed the screen lets the player write (nine digits: they fit a line and a controller's `rng_seed`).
const MAX_SEED: int = 999999999
## The rule of the end of time that exists today (`EndRuleData.id`): the army with most survivors wins, a tie is a draw.
const DEFAULT_END_RULE: StringName = &"survivors"

@export var mode_id: StringName = &""
@export var map_id: StringName = &""
## The seed of the match. Zero is a seed like another.
@export var rng_seed: int = 0
## The armies, the human player's first (but nothing relies on the order: `army_id` and `player_id` say who is who).
@export var armies: Array[ArmySetup] = []
## `DifficultyData.id`: how well the AI armies fight.
@export var difficulty_id: StringName = &"normal"
## Length of the match in seconds of simulation (60 ticks each): 0 is no limit.
@export var duration_seconds: int = 0
## What decides the match when the time is up (`EndRuleData.id`): by default the army with most soldiers left wins.
@export var end_rule: StringName = DEFAULT_END_RULE
## The human player of this machine (`Unit.player_id` of the soldiers it controls).
@export var local_player_id: int = 1


func army(army_id: int) -> ArmySetup:
	for entry: ArmySetup in armies:
		if entry.army_id == army_id:
			return entry
	return null


## The army the local human plays, or null (a match of AI armies only: a spectator watches).
func local_army() -> ArmySetup:
	for entry: ArmySetup in armies:
		if entry.player_id == local_player_id and entry.is_human():
			return entry
	return null


func total_soldiers() -> int:
	var total: int = 0
	for entry: ArmySetup in armies:
		total += entry.size
	return total


## The duration in simulation ticks (0 = no limit).
func duration_ticks() -> int:
	return duration_seconds * Unit.TICK_RATE


## A number for one soldier's random draws, always the same for the same seed, army and place in the army: no generator
## is shared between soldiers, so the order they are made in changes nothing. A 64-bit mix (the integer arithmetic of
## GDScript wraps around the same way on every platform).
func seed_for(army_id: int, index: int, salt: int = 0) -> int:
	var x: int = rng_seed * -7046029254386353131 + 0x2545F491
	x = _mix(x ^ (army_id * 0x9E3779B1 + 1))
	x = _mix(x ^ (index * 0x85EBCA6B + 7))
	x = _mix(x ^ (salt * 0xC2B2AE35 + 13))
	return x & 0x7FFFFFFF


static func _mix(value: int) -> int:
	var x: int = value
	x = (x ^ (x >> 30)) * -4658895280553007687
	x = (x ^ (x >> 27)) * -7723592293110705685
	return x ^ (x >> 31)


## What is wrong with this setup, against the catalog (empty = it can be launched). Messages are for the developer.
func validate(catalog: MatchCatalog) -> PackedStringArray:
	var errors := PackedStringArray()
	var mode := catalog.mode(mode_id)
	if mode == null:
		errors.append("unknown mode '%s'" % mode_id)
		return errors
	if not mode.available:
		errors.append("mode '%s' is not available yet" % mode_id)
	var map := catalog.map(map_id)
	if map == null:
		errors.append("unknown map '%s'" % map_id)
	else:
		if not map.available:
			errors.append("map '%s' is not available yet" % map_id)
		if not mode.map_ids.is_empty() and not mode.map_ids.has(map_id):
			errors.append("map '%s' is not offered by mode '%s'" % [map_id, mode_id])
	if catalog.difficulty(difficulty_id) == null:
		errors.append("unknown difficulty '%s'" % difficulty_id)
	if duration_seconds < 0:
		errors.append("negative duration")
	var rule := catalog.end_rule(end_rule)
	if rule == null:
		errors.append("unknown end rule '%s'" % end_rule)
	else:
		if not rule.available:
			errors.append("end rule '%s' is not available yet" % end_rule)
		if not mode.end_rule_ids.is_empty() and not mode.end_rule_ids.has(end_rule):
			errors.append("end rule '%s' is not offered by mode '%s'" % [end_rule, mode_id])
	if rng_seed < 0 or rng_seed > MAX_SEED:
		errors.append("seed %d outside 0..%d" % [rng_seed, MAX_SEED])
	if armies.size() < mode.min_armies or armies.size() > mode.max_armies:
		errors.append("%d armies for a mode of %d to %d" % [armies.size(), mode.min_armies, mode.max_armies])
	var seen_armies: Dictionary = {}
	var humans: Dictionary = {}
	for entry: ArmySetup in armies:
		if seen_armies.has(entry.army_id):
			errors.append("army_id %d used twice" % entry.army_id)
		seen_armies[entry.army_id] = true
		if entry.is_human():
			if humans.has(entry.player_id):
				errors.append("player_id %d plays two armies" % entry.player_id)
			humans[entry.player_id] = true
		var template := catalog.army_template(entry.template_id)
		if template == null:
			errors.append("army %d: unknown template '%s'" % [entry.army_id, entry.template_id])
		if entry.size < 1:
			errors.append("army %d has no soldier" % entry.army_id)
		elif entry.size > mode.max_army_size():
			errors.append("army %d: %d soldiers, the mode allows %d" % [entry.army_id, entry.size, mode.max_army_size()])
	return errors


func to_dict() -> Dictionary:
	var list: Array = []
	for entry: ArmySetup in armies:
		list.append(entry.to_dict())
	return {
		"version": FORMAT_VERSION, "mode_id": String(mode_id), "map_id": String(map_id), "rng_seed": rng_seed,
		"armies": list, "difficulty_id": String(difficulty_id), "duration_seconds": duration_seconds,
		"local_player_id": local_player_id, "end_rule": String(end_rule),
	}


static func from_dict(data: Dictionary) -> MatchSetup:
	var setup := MatchSetup.new()
	setup.mode_id = StringName(str(data.get("mode_id", "")))
	setup.map_id = StringName(str(data.get("map_id", "")))
	setup.rng_seed = int(data.get("rng_seed", 0))
	setup.difficulty_id = StringName(str(data.get("difficulty_id", "normal")))
	setup.duration_seconds = int(data.get("duration_seconds", 0))
	setup.local_player_id = int(data.get("local_player_id", 1))
	setup.end_rule = StringName(str(data.get("end_rule", String(DEFAULT_END_RULE)))) # absent in a setup saved before the choice existed
	var list: Array = data.get("armies", []) as Array
	for item: Variant in list:
		setup.armies.append(ArmySetup.from_dict(item as Dictionary))
	return setup


## An independent copy (the screen edits one while the last launched stays as it was, for the rematch).
func copy() -> MatchSetup:
	return MatchSetup.from_dict(to_dict())
