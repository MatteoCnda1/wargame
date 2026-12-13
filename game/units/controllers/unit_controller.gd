class_name UnitController
extends Node
## Source of commands for a unit: a player, a bot, a script or nothing. Interchangeable at any time.
## The base class produces an idle command (the unit stands still and keeps looking where it looks).

## The unit this controller currently drives, set by Unit.set_controller. A controller drives one
## unit at a time: giving it to another unit detaches it from this one.
var attached_unit: Unit


## Called once per unit tick. Must be deterministic given its own state and the unit's.
func produce(unit: Unit, tick: int) -> UnitCommand:
	var cmd := UnitCommand.new()
	cmd.tick = tick
	cmd.look_yaw = unit.look_yaw
	cmd.look_pitch = unit.look_pitch
	return cmd


func on_attached(_unit: Unit) -> void:
	pass


func on_detached(_unit: Unit) -> void:
	pass


## The unit was put back on its feet somewhere else (`Unit.respawn`): a controller that remembers
## the way it was looking must forget it, or the unit would turn back at once.
func on_respawn(_unit: Unit) -> void:
	pass


## True for the controller driven by the local human (cameras may read its live look).
func is_local_player() -> bool:
	return false


## Look angles (yaw, pitch) at the current instant, finer than the 60 Hz tick: used only by the
## local player's camera to avoid a tick of mouse latency. Returns (NAN, NAN) when unsupported.
func live_look() -> Vector2:
	return Vector2(NAN, NAN)
