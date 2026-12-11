class_name ScriptedController
extends UnitController
## Replays a list of commands dated by unit tick: for tests and demos.
##
## Held fields (move, look, run, sprint, crouch, block) keep their value from their tick on.
## Pulse fields (jump, attack press/release, dodge) apply during their tick only.
## Builder methods return `self`, so a script reads as a chain:
##   ScriptedController.new().look(0, 0.0).move(0, Vector2(0, 1)).sprint(60, true).attack(120)

const HELD_FIELDS: PackedStringArray = ["move", "look_yaw", "look_pitch", "run", "sprint", "crouch", "block"]

var _events: Array[Dictionary] = []
var _cursor: int = 0
var _sorted: bool = true
var _held: Dictionary = {"move": Vector2.ZERO, "look_yaw": 0.0, "look_pitch": 0.0, "run": true,
		"sprint": false, "crouch": false, "block": false}
var _initialized: bool = false


## Generic entry: `fields` uses UnitCommand field names (held or pulse).
func at(tick: int, fields: Dictionary) -> ScriptedController:
	_events.append({"tick": tick, "fields": fields, "order": _events.size()})
	_sorted = false
	return self


func look(tick: int, yaw: float, pitch: float = 0.0) -> ScriptedController:
	return at(tick, {"look_yaw": yaw, "look_pitch": pitch})


func move(tick: int, direction: Vector2) -> ScriptedController:
	return at(tick, {"move": direction})


func stop(tick: int) -> ScriptedController:
	return at(tick, {"move": Vector2.ZERO, "sprint": false})


func run(tick: int, on: bool) -> ScriptedController:
	return at(tick, {"run": on})


func sprint(tick: int, on: bool) -> ScriptedController:
	return at(tick, {"sprint": on})


func crouch(tick: int, on: bool) -> ScriptedController:
	return at(tick, {"crouch": on})


func block(tick: int, on: bool) -> ScriptedController:
	return at(tick, {"block": on})


func jump(tick: int) -> ScriptedController:
	return at(tick, {"jump": true})


func dodge(tick: int, direction: Vector2 = Vector2.ZERO) -> ScriptedController:
	return at(tick, {"dodge": true, "dodge_direction": direction})


## Presses the attack button at `tick` and releases it `hold_ticks` later (1 = a quick tap).
func attack(tick: int, hold_ticks: int = 1) -> ScriptedController:
	at(tick, {"attack_pressed": true})
	return at(tick + maxi(1, hold_ticks), {"attack_released": true})


func on_attached(unit: Unit) -> void:
	if not _initialized:
		_held["look_yaw"] = unit.look_yaw
		_held["look_pitch"] = unit.look_pitch
		_initialized = true


func produce(unit: Unit, tick: int) -> UnitCommand:
	on_attached(unit)
	if not _sorted:
		_events.sort_custom(_by_tick)
		_sorted = true
	var cmd := UnitCommand.new()
	while _cursor < _events.size() and int(_events[_cursor]["tick"]) <= tick:
		var event := _events[_cursor]
		var fields: Dictionary = event["fields"]
		var on_time := int(event["tick"]) == tick
		for key: String in fields:
			if HELD_FIELDS.has(key):
				_held[key] = fields[key]
			elif on_time:
				cmd.set(key, fields[key])
		_cursor += 1
	cmd.tick = tick
	cmd.move = _held["move"]
	cmd.look_yaw = _held["look_yaw"]
	cmd.look_pitch = _held["look_pitch"]
	cmd.run = _held["run"]
	cmd.sprint = _held["sprint"]
	cmd.crouch = _held["crouch"]
	cmd.block = _held["block"]
	return cmd


static func _by_tick(a: Dictionary, b: Dictionary) -> bool:
	if a["tick"] == b["tick"]:
		return a["order"] < b["order"]
	return a["tick"] < b["tick"]
