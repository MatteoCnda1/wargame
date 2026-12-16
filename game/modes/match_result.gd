class_name MatchResult
extends RefCounted
## What a finished match says: who won and why, how long it lasted, what each army lost and killed, what the player did
## and which tiers of the Favor of the crowd were reached. Built by `MatchRules`, read by the end screen (docs/TECH.md 5.12).
## A plain data object like the setup: it has a dictionary form (`to_dict`) to compare two runs, save or send.

## The player's army won, lost, nobody won, or there was no human player (the match was only watched).
enum Outcome { VICTORY, DEFEAT, DRAW, WATCHED }
## Why the match ended: one army left, the army of the player has no soldier left, time ran out, or it was ended by hand.
enum Reason { LAST_ARMY, PLAYER_ARMY_DEAD, TIME_UP, FORCED }

var outcome: Outcome = Outcome.DRAW
var reason: Reason = Reason.LAST_ARMY
## The army that won, -1 for none (a draw).
var winner_army_id: int = -1
## The army of the local player, -1 when nobody plays.
var local_army_id: int = -1
var local_player_id: int = 0
var mode_id: StringName = &""
var map_id: StringName = &""
var rng_seed: int = 0
## Length in simulation ticks (60 per second).
var duration_ticks: int = 0
## One entry per army, in the setup's order: `army_id`, `initial`, `survivors`, `deaths`, `kills`, `friendly_kills`,
## `best_tier` (the highest Favor tier any soldier of the army reached) and `tier_events`.
var armies: Array[Dictionary] = []
## What the player did: `kills`, `soldiers_lost` (soldiers that fell while the player played them), `takeovers`,
## `best_tier` and `favor_peak` (the highest Favor a soldier of his reached).
var player: Dictionary = {}
## Every tier reached, in the order: `tick`, `unit_id`, `army_id`, `player_id`, `tier`, `value`.
var favor_tiers: Array[Dictionary] = []


func duration_seconds() -> float:
	return float(duration_ticks) / float(Unit.TICK_RATE)


## "6:42" or "1:02:09".
func duration_text() -> String:
	var total: int = int(duration_seconds())
	var hours: int = total / 3600
	var minutes: int = (total % 3600) / 60
	var seconds: int = total % 60
	if hours > 0:
		return "%d:%02d:%02d" % [hours, minutes, seconds]
	return "%d:%02d" % [minutes, seconds]


func army_entry(army_id: int) -> Dictionary:
	for entry: Dictionary in armies:
		if int(entry.get("army_id", -1)) == army_id:
			return entry
	return {}


func to_dict() -> Dictionary:
	return {
		"outcome": int(outcome), "reason": int(reason), "winner_army_id": winner_army_id, "local_army_id": local_army_id,
		"mode_id": String(mode_id), "map_id": String(map_id), "rng_seed": rng_seed, "duration_ticks": duration_ticks,
		"armies": armies.duplicate(true), "player": player.duplicate(true), "favor_tiers": favor_tiers.duplicate(true),
	}
