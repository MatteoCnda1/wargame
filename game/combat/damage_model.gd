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
		attack_kind: int, combo_index: int, zone: int, blocked: bool) -> DamageResult:
	var result := DamageResult.new()
	var attack_mult := weapon.attack_multiplier(attack_kind, combo_index)
	var zone_mult := rules.zone_multiplier(zone)
	result.attack_multiplier = attack_mult
	result.zone_multiplier = zone_mult
	var total := 0.0
	var strongest := -1.0
	for damage_type: int in TYPE_COUNT:
		var base := weapon.damage_for_type(damage_type)
		if base <= 0.0:
			continue
		var resistance := 0.0
		if armor != null:
			resistance = clampf(armor.resistance(damage_type, zone), 0.0, rules.max_resistance)
		total += base * attack_mult * zone_mult * (1.0 - resistance)
		if base > strongest:
			strongest = base
			result.damage_type = damage_type
	if blocked and shield != null:
		result.blocked = true
		total *= 1.0 - shield.damage_reduction
		result.block_stamina_cost = shield.stamina_cost_per_impact * attack_mult
	result.damage = total
	return result
