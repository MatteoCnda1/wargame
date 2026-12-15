class_name HitInfo
extends RefCounted
## One resolved hit, carried by the hit_landed / hit_received / blocked / died signals.

## Global simulation tick (CombatResolver.tick) of the round in which the blow was detected and then
## applied by end_tick(): the same number for every unit, whichever order they are processed in. Not
## the victim's own `sim_tick`.
var tick: int = 0
var attacker: Unit
var target: Unit
## Unit.Zone value.
var zone: int = 0
## Unit.DamageType value (dominant type of the weapon).
var damage_type: int = 0
## Damage computed by the model for this blow (after armor and shield), before the health floor.
## A 60-damage head blow on a unit with 10 HP left has damage 60.
var damage: float = 0.0
## Health the target really lost: `damage` capped by the health it had left. Use this for scoring
## (Favor, sponsors), never `damage`.
var damage_applied: float = 0.0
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
## The point of the weapon, not an edge, landed the blow (WeaponData.thrust_pierce_damage).
var thrust: bool = false
## Attacker and target belong to the same army (`army_id`): friendly fire. The Favor penalty of the
## GDD (§6) hangs on it; nothing in the simulation treats such a blow differently.
var friendly: bool = false
## The blow is an arrow or a bolt (ProjectileSystem): `attacker` is the shooter if it still exists (it may be dead or
## gone: `friendly` and the ids below do not depend on it).
var projectile: bool = false
## Speed of the projectile at the impact (m/s) and its number (ProjectileSystem.Shot.uid); 0 for a blow.
var impact_speed: float = 0.0
var shot_uid: int = 0


## Flat representation for logs and determinism checks.
func to_array() -> Array:
	return [tick, attacker.unit_id if attacker != null else -1, target.unit_id if target != null else -1,
		zone, damage_type, damage, blocked, block_broken, attack_kind, combo_index, lethal, friendly,
		projectile, snappedf(impact_speed, 0.0001), shot_uid]
