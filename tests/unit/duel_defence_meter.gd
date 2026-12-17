class_name DuelDefenceMeter
extends RefCounted
## Counts what becomes of each swing of an attacker against a defender, for the duel AI tests.
## A swing is counted when the attacker presses (attack_started: once per attack, heavy upgrades
## are signalled apart), then classified when its ACTIVE phase ends:
##  - parried: the hit landed on a raised shield, or the blow was stopped by the guard of the defender's sword (a parry with the sword, docs/TECH.md 5.13);
##  - crossed: the two fighters were swinging and their blades met in the air (a crossing, which ends in a bind or a beaten blow): neither a parry nor a dodge of
##    the defender, and apart from the shares of defence (the sword was not a guard);
##  - dodged: the defender was invulnerable (dodge i-frames) while the blade was out, and the swing
##    had been aimed at it (the attacker came within REACH during the windup or the swing);
##  - hit: the hit landed unblocked;
##  - missed: nothing landed and the defender was not in i-frames (out of range, stepped back).
## Call sample() once after every tick.

const REACH: float = 2.1

var attacker: Unit
var defender: Unit
## Per kind (Unit.AttackKind): {swings, parried, crossed, dodged, hit, missed}.
var counts: Array[Dictionary] = [_empty(), _empty()]

var _previous_state: int = Unit.CombatState.IDLE
var _result: int = 0
var _dodge_seen: bool = false
var _closest: float = INF
var _kind: int = 0


func _init(attacking_unit: Unit, defending_unit: Unit) -> void:
	attacker = attacking_unit
	defender = defending_unit
	attacker.attack_started.connect(func(kind: int, _combo: int) -> void: counts[kind]["swings"] += 1)
	attacker.attack_upgraded.connect(func(_kind: int) -> void:
		counts[Unit.AttackKind.LIGHT]["swings"] -= 1 # the press turned out to be a heavy one
		counts[Unit.AttackKind.HEAVY]["swings"] += 1)
	attacker.hit_landed.connect(func(info: HitInfo) -> void:
		if info.target == defender:
			_result = 1 if info.blocked else 2)


static func _empty() -> Dictionary:
	return {"swings": 0, "parried": 0, "crossed": 0, "dodged": 0, "hit": 0, "missed": 0}


func sample() -> void:
	for contact: BladeContact in MeleeSweep.blade_contacts:
		if _result != 0:
			break
		if contact.crossing and ((contact.attacker == attacker and contact.target == defender) or (contact.attacker == defender and contact.target == attacker)):
			_result = 3
		elif contact.attacker == attacker and contact.target == defender:
			_result = 1
	var state := attacker.combat_state
	if state == Unit.CombatState.WINDUP and _previous_state != Unit.CombatState.WINDUP:
		_closest = INF
	if state == Unit.CombatState.WINDUP or state == Unit.CombatState.ACTIVE:
		_closest = minf(_closest, attacker.global_position.distance_to(defender.global_position))
	if state == Unit.CombatState.ACTIVE:
		_kind = attacker.attack_kind
		if defender.combat.is_invulnerable():
			_dodge_seen = true
	elif _previous_state == Unit.CombatState.ACTIVE:
		var bucket := counts[_kind]
		if _result == 1:
			bucket["parried"] += 1
		elif _result == 2:
			bucket["hit"] += 1
		elif _result == 3:
			bucket["crossed"] += 1
		elif _dodge_seen and _closest <= REACH:
			bucket["dodged"] += 1
		else:
			bucket["missed"] += 1
		_result = 0
		_dodge_seen = false
	_previous_state = state


## Share of the swings of `kind` that were parried (shield or sword guard) or dodged; the crossings are not in it.
func defended_share(kind: int) -> float:
	var bucket := counts[kind]
	return float(bucket["parried"] + bucket["dodged"]) / float(maxi(1, bucket["swings"]))


func summary(kind: int) -> String:
	var b := counts[kind]
	return "%d presses: %d parried, %d crossed, %d dodged, %d hit, %d missed (%.0f%% defended)" % [
		b["swings"], b["parried"], b["crossed"], b["dodged"], b["hit"], b["missed"], 100.0 * defended_share(kind)]
