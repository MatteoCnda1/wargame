class_name WeaponData
extends Resource
## Melee weapon balance data. Every duration is in physics ticks (60 per second).
## Per-combo arrays hold one value per light attack of the chain (index = combo_index).

const KIND_HEAVY: int = 1  ## Same value as Unit.AttackKind.HEAVY (checked by a test).

@export var display_name: String = "Arming sword"

@export_group("Damage per type")
@export var slash_damage: float = 30.0
@export var blunt_damage: float = 0.0
@export var pierce_damage: float = 0.0

@export_group("Attack multipliers")
@export var light_damage_mult: PackedFloat32Array = PackedFloat32Array([1.0, 1.0, 1.35])
@export var heavy_damage_mult: float = 2.2

@export_group("Light attack timings (ticks)")
@export var light_windup_ticks: PackedInt32Array = PackedInt32Array([10, 10, 14])
@export var light_active_ticks: PackedInt32Array = PackedInt32Array([6, 6, 7])
@export var light_recovery_ticks: PackedInt32Array = PackedInt32Array([16, 16, 34])
## A press in the last N ticks of a recovery (or N ticks after it) continues the chain.
@export var combo_window_ticks: int = 12

@export_group("Heavy attack timings (ticks)")
## Holding the attack button this long (from the press) turns the attack into a heavy one.
@export var heavy_hold_threshold_ticks: int = 18
## Charge time after the upgrade; release is possible once it has elapsed.
@export var heavy_windup_ticks: int = 24
## Auto-release after this many ticks of extra holding.
@export var heavy_max_hold_ticks: int = 60
@export var heavy_active_ticks: int = 9
@export var heavy_recovery_ticks: int = 40

@export_group("Stamina")
@export var light_stamina_cost: PackedFloat32Array = PackedFloat32Array([10.0, 10.0, 14.0])
## Paid when the attack becomes heavy (on top of the light cost paid at the press).
@export var heavy_extra_stamina_cost: float = 16.0

@export_group("Movement while attacking")
@export var light_move_mult: float = 0.5
@export var heavy_move_mult: float = 0.35

@export_group("Geometry (reach and trace length)")
## Distance from the hand to the guard. The visual places TraceGuard here along the blade axis.
@export var grip_length: float = 0.2
## Distance from the guard to the tip (TraceTip). Reach is balance data: the visual follows it.
@export var blade_length: float = 0.9

@export_group("Fallbacks for incomplete data")
## Used when a per-combo array is empty, so a half-filled .tres still behaves sensibly.
@export var fallback_windup_ticks: int = 10
@export var fallback_active_ticks: int = 6
@export var fallback_recovery_ticks: int = 16
@export var fallback_stamina_cost: float = 10.0
@export var fallback_attack_multiplier: float = 1.0


func damage_for_type(damage_type: int) -> float:
	match damage_type:
		0:
			return slash_damage
		1:
			return blunt_damage
		2:
			return pierce_damage
	return 0.0


func combo_count() -> int:
	return light_windup_ticks.size()


func attack_multiplier(attack_kind: int, combo_index: int) -> float:
	if attack_kind == KIND_HEAVY:
		return heavy_damage_mult
	return _at(light_damage_mult, combo_index, fallback_attack_multiplier)


func windup_ticks(attack_kind: int, combo_index: int) -> int:
	if attack_kind == KIND_HEAVY:
		return heavy_windup_ticks
	return _at_int(light_windup_ticks, combo_index, fallback_windup_ticks)


func active_ticks(attack_kind: int, combo_index: int) -> int:
	if attack_kind == KIND_HEAVY:
		return heavy_active_ticks
	return _at_int(light_active_ticks, combo_index, fallback_active_ticks)


func recovery_ticks(attack_kind: int, combo_index: int) -> int:
	if attack_kind == KIND_HEAVY:
		return heavy_recovery_ticks
	return _at_int(light_recovery_ticks, combo_index, fallback_recovery_ticks)


func stamina_cost(combo_index: int) -> float:
	return _at(light_stamina_cost, combo_index, fallback_stamina_cost)


func move_mult(attack_kind: int) -> float:
	return heavy_move_mult if attack_kind == KIND_HEAVY else light_move_mult


func _at(values: PackedFloat32Array, index: int, fallback: float) -> float:
	if values.is_empty():
		return fallback
	return values[clampi(index, 0, values.size() - 1)]


func _at_int(values: PackedInt32Array, index: int, fallback: int) -> int:
	if values.is_empty():
		return fallback
	return values[clampi(index, 0, values.size() - 1)]
