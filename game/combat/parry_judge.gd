class_name ParryJudge
extends RefCounted
## What becomes of two blades that met (docs/TECH.md 5.11): the power of each, from the force of its blow, the leverage of the place it meets
## with and the breath of its fighter; then who carries the other away. Pure functions of the contact and the rules.

## BIND: the blades hold each other (the blow is stopped; the bind of step 4). OVERPOWER: the parry is carried away, the blow goes on.
## BEATEN: the blow of the attacker is the weaker of two that cross: it is beaten and stopped.
enum Outcome { BIND, OVERPOWER, BEATEN }


## Power of a blade: force x lever x breath.
static func power(force: float, lever: float, stamina: UnitStamina, rules: ParryRules) -> float:
	var maximum := stamina.max_value
	var fraction := clampf(stamina.value / maxf(maximum, 0.0001), 0.0, 1.0)
	return force * lever * lerpf(rules.stamina_floor, 1.0, fraction)


## The force of the blade of `unit` in this contact: its blow, when it strikes, else the force of its guard.
static func force_of(unit: Unit, striking: bool) -> float:
	var weapon := unit.equipment.weapon
	if weapon == null:
		return 0.0
	if striking:
		return weapon.attack_multiplier(unit.combat.attack_kind, unit.combat.combo_index)
	return weapon.parry_force


## Fills the powers and the ratio of `contact` (attacker over target).
static func fill(contact: BladeContact, rules: ParryRules) -> void:
	contact.power_attacker = power(force_of(contact.attacker, true), contact.lever_attacker, contact.attacker.stamina, rules)
	contact.power_target = power(force_of(contact.target, contact.crossing), contact.lever_target, contact.target.stamina, rules)
	contact.ratio = contact.power_attacker / maxf(contact.power_target, 0.0001)


static func outcome(contact: BladeContact, rules: ParryRules) -> int:
	if contact.ratio > rules.overpower_ratio:
		return Outcome.OVERPOWER
	if contact.crossing and contact.ratio < 1.0 / rules.overpower_ratio:
		return Outcome.BEATEN
	return Outcome.BIND
