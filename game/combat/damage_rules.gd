class_name DamageRules
extends Resource
## Global combat rules shared by every unit.

## Damage multiplier per zone: [head, torso, arms, legs].
@export var zone_multipliers: PackedFloat32Array = PackedFloat32Array([2.0, 1.0, 0.6, 0.7])
## Armor never removes more than this fraction of a damage type.
@export_range(0.0, 1.0) var max_resistance: float = 0.9
## An unblocked heavy hit staggers its victim.
@export var heavy_staggers: bool = true
@export var stagger_ticks: int = 36
## Stagger after a guard break (stamina gone while blocking).
@export var block_break_stagger_ticks: int = 60


func zone_multiplier(zone: int) -> float:
	if zone < 0 or zone >= zone_multipliers.size():
		return 1.0
	return zone_multipliers[zone]
