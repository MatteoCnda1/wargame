class_name UnitStamina
extends Node
## Stamina of a unit: spending, delayed regeneration and exhaustion.

var unit: Unit
var value: float = 100.0
var max_value: float = 100.0
## True from the moment stamina hits zero until it recovers past the threshold.
var exhausted: bool = false
var _ticks_since_use: int = 1000000


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	max_value = unit.stats.max_stamina
	value = max_value


## Sprinting, attacking and jumping need this.
func can_spend() -> bool:
	return not exhausted and value > 0.0


func consume(amount: float) -> void:
	if amount <= 0.0:
		return
	value = maxf(0.0, value - amount)
	_ticks_since_use = 0
	unit.stamina_changed.emit(value, max_value)
	if value <= 0.0 and not exhausted:
		exhausted = true
		unit.exhausted.emit()


## Called once per unit tick, after every spending of the tick.
func tick() -> void:
	_ticks_since_use += 1
	var stats := unit.stats
	# Spent at tick T: the first regeneration happens at tick T + delay.
	if _ticks_since_use > stats.stamina_regen_delay_ticks and value < max_value:
		var mult := unit.equipment.stamina_regen_mult()
		var combat_state := unit.combat.state
		if unit.equipment.shield != null and (combat_state == Unit.CombatState.BLOCKING or combat_state == Unit.CombatState.BLOCK_IMPACT):
			mult *= unit.equipment.shield.stamina_regen_mult
		value = minf(max_value, value + stats.stamina_regen_per_second * Unit.TICK_DELTA * mult)
		unit.stamina_changed.emit(value, max_value)
	if exhausted and value >= stats.exhaustion_recover_threshold:
		exhausted = false


func reset() -> void:
	value = max_value
	exhausted = false
	_ticks_since_use = 1000000
	unit.stamina_changed.emit(value, max_value)
