class_name HitInfo
extends RefCounted
## One resolved hit, carried by the hit_landed / hit_received / blocked / died signals.

var tick: int = 0
var attacker: Unit
var target: Unit
## Unit.Zone value.
var zone: int = 0
## Unit.DamageType value (dominant type of the weapon).
var damage_type: int = 0
## Health actually lost by the target.
var damage: float = 0.0
## World position of the impact.
var point: Vector3 = Vector3.ZERO
## Direction of the blow (normalized, from the attacker's weapon).
var direction: Vector3 = Vector3.FORWARD
var blocked: bool = false
## The block was broken by this hit (stamina ran out): the target is staggered.
var block_broken: bool = false
var attack_kind: int = 0
var combo_index: int = 0
var lethal: bool = false


## Flat representation for logs and determinism checks.
func to_array() -> Array:
	return [tick, attacker.unit_id if attacker != null else -1, target.unit_id if target != null else -1,
		zone, damage_type, damage, blocked, block_broken, attack_kind, combo_index, lethal]
