class_name DamageModel
extends RefCounted
## Pure damage computation: no scene access, same inputs give the same output.
##
## damage = sum over damage types of
##   weapon base(type) x attack multiplier x zone multiplier x (1 - armor resistance(type, zone))
## then, if the hit is blocked, x (1 - shield damage reduction).
## `attack_kind`, `zone` use the Unit.AttackKind and Unit.Zone values.

const TYPE_COUNT: int = 3


static func compute(weapon: WeaponData, rules: DamageRules, armor: ArmorData, shield: ShieldData,
		attack_kind: int, combo_index: int, zone: int, blocked: bool, thrust: bool = false, flat: bool = false) -> DamageResult:
	var result := DamageResult.new()
	var attack_mult := _safe(weapon.attack_multiplier(attack_kind, combo_index))
	var zone_mult := _safe(rules.zone_multiplier(zone))
	var max_resistance := clampf(_safe(rules.max_resistance), 0.0, 1.0)
	result.attack_multiplier = attack_mult
	result.zone_multiplier = zone_mult
	var total := 0.0
	var strongest := -1.0
	for damage_type: int in TYPE_COUNT:
		var base := _safe(weapon.damage_for_type(damage_type))
		if thrust and weapon.thrust_pierce_damage > 0.0:
			# A thrust does what the point does, not what the edge does (WeaponData.thrust_pierce_damage).
			base = _safe(weapon.thrust_pierce_damage) if damage_type == 2 else 0.0
		if base <= 0.0:
			continue
		var resistance := 0.0
		if armor != null:
			resistance = clampf(_safe(armor.resistance(damage_type, zone)), 0.0, max_resistance)
		total += base * attack_mult * zone_mult * (1.0 - resistance)
		if base > strongest:
			strongest = base
			result.damage_type = damage_type
	if flat and not thrust:
		total *= clampf(_safe(weapon.flat_damage_mult), 0.0, 1.0)
	if blocked and shield != null:
		result.blocked = true
		total *= 1.0 - clampf(_safe(shield.damage_reduction), 0.0, 1.0)
		result.block_stamina_cost = maxf(0.0, _safe(shield.stamina_cost_per_impact * attack_mult))
	result.damage = maxf(0.0, _safe(total))
	return result


## The damage of a projectile that lands at `speed` m/s in `zone`: the same sum as `compute()` over the damage types of
## the projectile, scaled by its energy (ProjectileData.energy_scale) and with the resistance of the armour reduced by
## the armour piercing of the projectile. A shield never reduces it: a shield that is in the way stops the projectile
## before the body (ProjectileSystem).
static func compute_projectile(data: ProjectileData, speed: float, rules: DamageRules, armor: ArmorData, zone: int) -> DamageResult:
	var result := DamageResult.new()
	var energy := _safe(data.energy_scale(speed))
	var zone_mult := _safe(rules.zone_multiplier(zone))
	var max_resistance := clampf(_safe(rules.max_resistance), 0.0, 1.0)
	var piercing := clampf(_safe(data.armor_piercing), 0.0, 1.0)
	result.attack_multiplier = energy
	result.zone_multiplier = zone_mult
	var total := 0.0
	var strongest := -1.0
	for damage_type: int in TYPE_COUNT:
		var base := _safe(data.damage_for_type(damage_type))
		if base <= 0.0:
			continue
		var resistance := 0.0
		if armor != null:
			resistance = clampf(_safe(armor.resistance(damage_type, zone)), 0.0, max_resistance) * (1.0 - piercing)
		total += base * energy * zone_mult * (1.0 - resistance)
		if base > strongest:
			strongest = base
			result.damage_type = damage_type
	result.damage = maxf(0.0, _safe(total))
	return result


## Balance data comes from .tres files: a NaN or an infinity must never reach the health bar.
static func _safe(value: float) -> float:
	return value if is_finite(value) else 0.0
