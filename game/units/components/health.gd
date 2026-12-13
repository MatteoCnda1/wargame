class_name UnitHealth
extends Node
## Hit points of a unit. Signals are re-emitted on the Unit.

var unit: Unit
var value: float = 100.0
var max_value: float = 100.0


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	max_value = unit.stats.max_health if is_finite(unit.stats.max_health) else 100.0
	max_value = maxf(1.0, max_value)
	value = max_value


func is_alive() -> bool:
	return value > 0.0


## Removes health (never below zero) and returns what was really lost. Ignores NaN, infinity and
## negative amounts (a negative "damage" would heal).
func apply_damage(amount: float) -> float:
	if not is_finite(amount) or amount <= 0.0:
		return 0.0
	var lost := minf(amount, value)
	value = maxf(0.0, value - amount)
	unit.health_changed.emit(value, max_value)
	return lost


func heal(amount: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	value = minf(max_value, value + amount)
	unit.health_changed.emit(value, max_value)


func reset() -> void:
	value = max_value
	unit.health_changed.emit(value, max_value)
