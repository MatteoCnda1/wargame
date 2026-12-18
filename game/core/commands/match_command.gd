class_name MatchCommand
extends RefCounted
## What a player asks of the match as a whole: start it, start it again, leave it, pause it, go on. Like `UnitCommand` and `TacticalCommand`
## it is plain data carrying a `player_id`, so that the host of a network game can receive it from any player and
## apply it for everybody (docs/TECH.md 2.7 and 5.14). The menus never start a match any other way: they build a
## command and hand it to the game flow.

enum Kind {
	## Start `setup` (which has been validated against the catalog).
	START,
	## Start the match that was running again, with the same setup.
	RESTART,
	## Leave the match for the main menu.
	ABANDON,
	## Stop the running match where it is (the tick counter and the soldiers freeze) / go on.
	PAUSE,
	RESUME,
}

var kind: Kind = Kind.START
var player_id: int = 1
var setup: MatchSetup
## The tick of the running match when it was given, 0 when none runs.
var tick: int = 0
## RESTART only: the seed of the new match, drawn by whoever gives the command (never at the moment it is applied, so that every
## machine of a network game gets the same one); -1 = the seed of the match that was running.
var new_seed: int = -1


static func start(by_player: int, match_setup: MatchSetup) -> MatchCommand:
	var cmd := MatchCommand.new()
	cmd.kind = Kind.START
	cmd.player_id = by_player
	cmd.setup = match_setup
	return cmd


static func restart(by_player: int, seed_for_match: int = -1) -> MatchCommand:
	var cmd := MatchCommand.new()
	cmd.kind = Kind.RESTART
	cmd.player_id = by_player
	cmd.new_seed = seed_for_match
	return cmd


static func abandon(by_player: int) -> MatchCommand:
	var cmd := MatchCommand.new()
	cmd.kind = Kind.ABANDON
	cmd.player_id = by_player
	return cmd


static func pause(by_player: int) -> MatchCommand:
	var cmd := MatchCommand.new()
	cmd.kind = Kind.PAUSE
	cmd.player_id = by_player
	return cmd


static func resume(by_player: int) -> MatchCommand:
	var cmd := MatchCommand.new()
	cmd.kind = Kind.RESUME
	cmd.player_id = by_player
	return cmd


func to_dict() -> Dictionary:
	return {"kind": int(kind), "player_id": player_id, "tick": tick, "new_seed": new_seed, "setup": setup.to_dict() if setup != null else {}}


static func from_dict(data: Dictionary) -> MatchCommand:
	var cmd := MatchCommand.new()
	cmd.kind = int(data.get("kind", 0)) as Kind
	cmd.player_id = int(data.get("player_id", 1))
	cmd.tick = int(data.get("tick", 0))
	cmd.new_seed = int(data.get("new_seed", -1))
	var raw: Dictionary = data.get("setup", {}) as Dictionary
	if not raw.is_empty():
		cmd.setup = MatchSetup.from_dict(raw)
	return cmd
