class_name DeathProfile
extends Resource
## How a unit dies on screen (presentation only): the variants (clip + hand-over to the ragdoll + push)
## and the table of rules that picks one from the fatal blow and the state of the victim. The default
## instance is game/data/visual/death_profile.tres. docs/TECH.md §5.2 explains the rules.
##
## The choice is deterministic: the same facts always give the same variant. Where a rule allows
## several variants the pick is `seed_value % count`, the seed coming from the unit id and the
## global tick of the blow (no unseeded randomness).

@export var variants: Array[DeathVariant] = []
## First rule that holds wins. The last rule should accept everything.
@export var rules: Array[DeathRule] = []
## Variant when no rule holds (and for a death with no blow at all).
@export var fallback: StringName = &"collapse"

@export_group("Direction of the blow")
## The push of a blow is `away_weight` x (the way from the attacker to the victim) + `blade_weight` x
## (the way the blade travelled), flattened. The first makes the body fall away from the attacker; the
## second lets a sweeping slash turn the fall to the side it sweeps towards.
@export var away_weight: float = 1.0
@export var blade_weight: float = 0.7
## A blow arrives from the front when it is within this many degrees of the victim's facing, from the
## back when within this many of the opposite; the rest is the left or the right.
@export var front_half_angle_degrees: float = 55.0
@export var back_half_angle_degrees: float = 55.0

@export_group("Fine variation")
## Two bodies killed the same way must not fall identically: the push is turned by up to this many
## degrees and scaled by up to this fraction, both drawn from the seed of the blow (unit id and tick).
@export var push_yaw_jitter_degrees: float = 12.0
@export var push_scale_jitter: float = 0.15

@export_group("Force and state")
## A blow of at least this damage counts as heavy, whatever the attack was (heavy attacks always do).
@export var heavy_damage: float = 60.0
## Horizontal speed (m/s) from which the victim counts as running.
@export var run_speed: float = 3.0

var _by_id: Dictionary = {}
var _emergency: DeathVariant


## The variant with this id, or null.
func variant(id: StringName) -> DeathVariant:
	if _by_id.size() != variants.size():
		_by_id.clear()
		for v: DeathVariant in variants:
			_by_id[v.id] = v
	return _by_id.get(id) as DeathVariant


## Clips the variants play, without duplicates, in the order of the variants.
func clips() -> PackedStringArray:
	var names := PackedStringArray([String(fallback_variant().clip)])
	for v: DeathVariant in variants:
		if not names.has(String(v.clip)):
			names.append(String(v.clip))
	return names


## Flat direction the blow shoves the body along (unit length), or zero when the blow has neither a
## known attacker nor a horizontal sweep. `blade` is the way the blade travelled, `away` the way from
## the attacker to the victim (either may be zero).
func push_direction(blade: Vector3, away: Vector3) -> Vector3:
	var flat_blade := Vector3(blade.x, 0.0, blade.z)
	var flat_away := Vector3(away.x, 0.0, away.z)
	# A near-vertical chop carries no sideways information: only the attacker's side counts.
	if flat_blade.length() < 0.25:
		flat_blade = Vector3.ZERO
	else:
		flat_blade = flat_blade.normalized()
	if flat_away.length() < 0.01:
		flat_away = Vector3.ZERO
	else:
		flat_away = flat_away.normalized()
	var mix: Vector3 = flat_away * away_weight + flat_blade * blade_weight
	return mix.normalized() if mix.length() > 0.01 else Vector3.ZERO


## Where a blow shoving along `push` comes from, as seen by a unit looking along `facing_yaw`
## (radians, the unit's `look_yaw`: 0 looks towards -Z, positive turns to the left).
func sector_of(push: Vector3, facing_yaw: float) -> int:
	var angle: float = blow_angle_degrees(push, facing_yaw)
	if absf(angle) <= front_half_angle_degrees:
		return DeathRule.Sector.FRONT
	if absf(angle) >= 180.0 - back_half_angle_degrees:
		return DeathRule.Sector.BACK
	return DeathRule.Sector.RIGHT if angle > 0.0 else DeathRule.Sector.LEFT


## Angle (degrees) of the origin of the blow against the victim's facing: 0 from the front, +90 from
## the victim's right, -90 from its left, 180 from behind.
static func blow_angle_degrees(push: Vector3, facing_yaw: float) -> float:
	var local: Vector3 = Basis(Vector3.UP, facing_yaw).inverse() * push
	# `local` is where the body is pushed to; the blow comes from the opposite side. The victim looks
	# along -Z and its right is +X.
	return rad_to_deg(atan2(-local.x, local.z))


## Seeded fine variation of a push: the same facts always give the same result.
func varied_push(push: Vector3, seed_value: int) -> Vector3:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var yaw: float = deg_to_rad(rng.randf_range(-push_yaw_jitter_degrees, push_yaw_jitter_degrees))
	var scale: float = 1.0 + rng.randf_range(-push_scale_jitter, push_scale_jitter)
	return push.rotated(Vector3.UP, yaw) * scale


func is_heavy(damage: float, attack_kind: int) -> bool:
	return attack_kind == Unit.AttackKind.HEAVY or damage >= heavy_damage


## The variant for these facts (the first rule that holds, then the seeded pick among its variants).
func choose(facts: DeathFacts) -> DeathVariant:
	for rule: DeathRule in rules:
		if _holds(rule, facts):
			var ids: Array[StringName] = rule.variants
			if ids.is_empty():
				continue
			var picked: StringName = ids[posmod(facts.seed_value, ids.size())]
			var found: DeathVariant = variant(picked)
			if found != null:
				return found
	return fallback_variant()


## The variant for a death no rule covers: the one `fallback` names, or, when the profile does not hold
## it, a plain collapse built here (a badly filled profile must not make the first death crash).
func fallback_variant() -> DeathVariant:
	var found: DeathVariant = variant(fallback)
	if found != null:
		return found
	if _emergency == null:
		_emergency = DeathVariant.new()
		_emergency.id = &"emergency_collapse"
		_emergency.label = "Collapse (profile has no fallback)"
	return _emergency


## True when everything the visual needs is in the profile: the fallback variant and a clip for each
## variant (the clips themselves are checked against the library by `UnitVisual`).
func is_complete() -> bool:
	return variant(fallback) != null and not variants.is_empty()


func _holds(rule: DeathRule, facts: DeathFacts) -> bool:
	if rule.zone >= 0 and rule.zone != facts.zone:
		return false
	if rule.sector != DeathRule.Sector.ANY and rule.sector != facts.sector:
		return false
	return _cond(rule.blow, facts.has_blow) and _cond(rule.heavy, facts.heavy) and _cond(rule.moving, facts.moving)


static func _cond(condition: DeathRule.Condition, value: bool) -> bool:
	match condition:
		DeathRule.Condition.YES:
			return value
		DeathRule.Condition.NO:
			return not value
	return true
