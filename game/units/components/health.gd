class_name UnitHealth
extends Node
## Hit points of a unit. Signals are re-emitted on the Unit.

var unit: Unit
var value: float = 100.0
var max_value: float = 100.0


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	max_value = unit.stats.max_health
	value = max_value


func is_alive() -> bool:
	return value > 0.0


func apply_damage(amount: float) -> void:
	if amount <= 0.0:
		return
	value = maxf(0.0, value - amount)
	unit.health_changed.emit(value, max_value)


func heal(amount: float) -> void:
	if amount <= 0.0:
		return
	value = minf(max_value, value + amount)
	unit.health_changed.emit(value, max_value)


func reset() -> void:
	value = max_value
	unit.health_changed.emit(value, max_value)
