class_name PlannedSoldier
extends RefCounted
## One soldier of a match before it exists: whose it is, what it is, where it stands and which seed its AI draws from.
## `MatchPlan` makes the list from a setup; the session turns each entry into a `Unit`.

var army_id: int = 0
var player_id: int = 0
## Place in its army, 0 for the commander.
var index: int = 0
var unit_id: int = 0
var role: ArmyRole
var is_commander: bool = false
## This soldier is the one the human of its army plays at the start.
var is_player: bool = false
## Ground position (x, z) and facing (0 looks toward -Z), the height comes from the map.
var position: Vector2 = Vector2.ZERO
var yaw: float = 0.0
var ai_seed: int = 0


func to_array() -> Array:
	return [army_id, player_id, index, unit_id, String(role.id) if role != null else "", is_commander, is_player,
		snappedf(position.x, 0.0001), snappedf(position.y, 0.0001), snappedf(yaw, 0.0001), ai_seed]
