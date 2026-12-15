class_name UnitStamina
extends Node
## Stamina of a unit: spending, delayed regeneration and exhaustion.

var unit: Unit
var value: float = 100.0
var max_value: float = 100.0
## True from the moment stamina hits zero until it recovers past the threshold.
var exhausted: bool = false
var _ticks_since_use: int = 1000000
## The value the last `stamina_changed` carried, and whether the next regeneration must tell the
## listeners that `exhausted` just went back to false (they read it in that signal).
var _signalled_value: float = 100.0
var _signal_pending: bool = false


func setup(owner_unit: Unit) -> void:
	unit = owner_unit
	max_value = unit.stats.max_stamina if is_finite(unit.stats.max_stamina) else 100.0
	max_value = maxf(1.0, max_value)
	value = max_value
	_signalled_value = value
	_signal_pending = false


## Sprinting, attacking and jumping need this.
func can_spend() -> bool:
	return not exhausted and value > 0.0


func consume(amount: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	value = maxf(0.0, value - amount)
	_ticks_since_use = 0
	_signal_changed()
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
		if combat_state == Unit.CombatState.BOUND:
			mult = 0.0 # the iron is felt with the whole body: nothing comes back while the blades are bound
		var gain := maxf(0.0, stats.stamina_regen_per_second * Unit.TICK_DELTA * mult)
		value = minf(max_value, value + (gain if is_finite(gain) else 0.0))
		# One signal per tick and per unit is a call into every listener for a value nobody can tell
		# from the last one (docs/TECH.md 5.1): only a new step, the full bar, or the news that the
		# unit is no longer exhausted goes out; `value` stays exact.
		var step := stats.stamina_signal_step
		if step <= 0.0 or _signal_pending or value >= max_value or floorf(value / step) != floorf(_signalled_value / step):
			_signal_changed()
	if exhausted and value >= stats.exhaustion_recover_threshold:
		exhausted = false
		_signal_pending = true


func reset() -> void:
	value = max_value
	exhausted = false
	_ticks_since_use = 1000000
	_signal_changed()


func _signal_changed() -> void:
	_signalled_value = value
	_signal_pending = false
	unit.stamina_changed.emit(value, max_value)
