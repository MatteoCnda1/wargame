class_name TacticalCommand
extends RefCounted
## What a click in the tactical view says: a point of the map or a unit was designated, by a player. A plain data object like
## `UnitCommand`, and like it the form that will travel over the network (phase 10): every action of a player is a command
## with its `player_id` (docs/TECH.md 5.1, 5.8). It is not an order yet. The future `orders` work reads these and turns them
## into orders for squads; until then the tactical view only shows a marker and writes the command to its log.

enum Kind { DESIGNATE_POINT, DESIGNATE_UNIT }

## Number of fields of the flat form (`to_array()` / `from_array()`).
const FIELD_COUNT: int = 9

var kind: Kind = Kind.DESIGNATE_POINT
## `CombatResolver.tick` when the click was made (the same clock for every player).
var tick: int = 0
var player_id: int = 0
var army_id: int = 0
## The ground point designated (for a unit: where the unit stood).
var point: Vector3 = Vector3.ZERO
## DESIGNATE_UNIT: the unit and its army (-1 when no unit).
var unit_id: int = -1
var unit_army_id: int = -1


static func designate_point(by_player: int, by_army: int, at_tick: int, at_point: Vector3) -> TacticalCommand:
	var cmd := TacticalCommand.new()
	cmd.kind = Kind.DESIGNATE_POINT
	cmd.player_id = by_player
	cmd.army_id = by_army
	cmd.tick = at_tick
	cmd.point = at_point
	return cmd


static func designate_unit(by_player: int, by_army: int, at_tick: int, target: Unit) -> TacticalCommand:
	var cmd := TacticalCommand.new()
	cmd.kind = Kind.DESIGNATE_UNIT
	cmd.player_id = by_player
	cmd.army_id = by_army
	cmd.tick = at_tick
	cmd.point = target.global_position
	cmd.unit_id = target.unit_id
	cmd.unit_army_id = target.army_id
	return cmd


func to_array() -> Array:
	return [int(kind), tick, player_id, army_id, point.x, point.y, point.z, unit_id, unit_army_id]


## The command a `to_array()` came from, or null when `data` is not such an array (wrong size, wrong types, a kind that does
## not exist, a point that is not finite): as a damaged replay or a hostile packet would send.
static func from_array(data: Array) -> TacticalCommand:
	if data.size() != FIELD_COUNT:
		return null
	for index: int in FIELD_COUNT:
		var value: Variant = data[index]
		var is_float_field := index >= 4 and index <= 6
		if is_float_field:
			if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
				return null
			if not is_finite(float(value)):
				return null
		elif typeof(value) != TYPE_INT and not (typeof(value) == TYPE_FLOAT and is_finite(value) and floorf(value) == value
				and absf(value) <= UnitCommand.MAX_EXACT_INT):
			return null
	var raw_kind := int(data[0])
	if raw_kind < 0 or raw_kind >= Kind.size():
		return null
	var cmd := TacticalCommand.new()
	cmd.kind = raw_kind as Kind
	cmd.tick = int(data[1])
	cmd.player_id = int(data[2])
	cmd.army_id = int(data[3])
	cmd.point = Vector3(float(data[4]), float(data[5]), float(data[6]))
	cmd.unit_id = int(data[7])
	cmd.unit_army_id = int(data[8])
	return cmd


## One line for the log.
func describe() -> String:
	if kind == Kind.DESIGNATE_UNIT:
		return "tick %d player %d (army %d): designates unit %d (army %d) at (%.2f, %.2f, %.2f)" % [
			tick, player_id, army_id, unit_id, unit_army_id, point.x, point.y, point.z]
	return "tick %d player %d (army %d): designates the point (%.2f, %.2f, %.2f)" % [
		tick, player_id, army_id, point.x, point.y, point.z]
