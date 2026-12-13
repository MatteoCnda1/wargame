class_name HitReactionProfile
extends Resource
## The reactions of a body to a blow that does not kill it, and the table of rules that picks one
## from the facts of the blow (docs/TECH.md §5.3). Same idea as DeathProfile: data in a .tres,
## choice made by a pure function. Presentation only.

@export var reactions: Array[HitReaction] = []
## The first rule that holds wins.
@export var rules: Array[HitReactionRule] = []
## A blow that deals at least this much counts as heavy, whatever the attack. The force of a reaction is
## mostly the kind of attack (a heavy attack is always heavy); this catches a light blow that hurts as much
## as a heavy one (a light blow to the head does 60, a heavy one to the torso 66).
@export var heavy_damage: float = 66.0
## A blow comes from the front within this angle (degrees) of the unit's facing, from the back within
## `back_half_angle_degrees` of its back, from a side otherwise.
@export_range(10.0, 80.0) var front_half_angle_degrees: float = 50.0
@export_range(10.0, 80.0) var back_half_angle_degrees: float = 50.0
## Weight of the blade's own travel against the way from the attacker in the direction of the push.
@export_range(0.0, 1.0) var blade_weight: float = 0.35
## No flinch within this many ticks before a swing can be read by the simulation (the blade is traced
## from the pose of the body): a flinch is cut over `cut_ticks` ticks from the start of a wind-up.
@export_range(1, 9) var cut_ticks: int = 4
## Reaction played when no rule holds (empty id: none).
@export var fallback: StringName = &""


func reaction(id: StringName) -> HitReaction:
	for r: HitReaction in reactions:
		if r != null and r.id == id:
			return r
	return null


## Flat direction the blow pushes the body along (unit length), or zero when it has neither a known
## origin nor a horizontal sweep. `blade` is the way the blade travelled, `away` the way from the
## attacker to the unit.
func push_direction(blade: Vector3, away: Vector3) -> Vector3:
	var flat_blade := Vector3(blade.x, 0.0, blade.z)
	var flat_away := Vector3(away.x, 0.0, away.z)
	flat_blade = flat_blade.normalized() if flat_blade.length() >= 0.25 else Vector3.ZERO
	flat_away = flat_away.normalized() if flat_away.length() >= 0.01 else Vector3.ZERO
	var mix: Vector3 = flat_away * (1.0 - blade_weight) + flat_blade * blade_weight
	return mix.normalized() if mix.length() > 0.01 else Vector3.ZERO


## Where a push along `push` comes from, as seen by a unit looking along `facing_yaw`.
func sector_of(push: Vector3, facing_yaw: float) -> int:
	var angle: float = DeathProfile.blow_angle_degrees(push, facing_yaw)
	if absf(angle) <= front_half_angle_degrees:
		return HitReactionRule.Sector.FRONT
	if absf(angle) >= 180.0 - back_half_angle_degrees:
		return HitReactionRule.Sector.BACK
	return HitReactionRule.Sector.RIGHT if angle > 0.0 else HitReactionRule.Sector.LEFT


func is_heavy(damage: float, attack_kind: int) -> bool:
	return attack_kind == Unit.AttackKind.HEAVY or damage >= heavy_damage


## The reaction for these facts (the first rule that holds, then the seeded pick among its reactions),
## or null when none does.
func choose(facts: HitReactionFacts) -> HitReaction:
	for rule: HitReactionRule in rules:
		if _holds(rule, facts) and not rule.reactions.is_empty():
			var picked: StringName = rule.reactions[posmod(facts.seed_value, rule.reactions.size())]
			var found: HitReaction = reaction(picked)
			if found != null:
				return found
	return reaction(fallback)


func _holds(rule: HitReactionRule, facts: HitReactionFacts) -> bool:
	if rule.role != HitReactionRule.Role.ANY and rule.role != facts.role:
		return false
	if rule.zone >= 0 and rule.zone != facts.zone:
		return false
	if rule.sector != HitReactionRule.Sector.ANY and rule.sector != facts.sector:
		return false
	match rule.heavy:
		HitReactionRule.Condition.YES:
			return facts.heavy
		HitReactionRule.Condition.NO:
			return not facts.heavy
	return true
