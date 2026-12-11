class_name DamageResult
extends RefCounted
## Output of DamageModel.compute().

## Health lost by the target.
var damage: float = 0.0
## Dominant damage type (Unit.DamageType value).
var damage_type: int = 0
var blocked: bool = false
## Stamina the blocker pays (before armor stamina penalties).
var block_stamina_cost: float = 0.0
var attack_multiplier: float = 1.0
var zone_multiplier: float = 1.0
