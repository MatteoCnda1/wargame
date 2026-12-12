class_name UnitThreats
extends RefCounted
## Registry of the units that are winding up or swinging a weapon, whatever their visual is.
##
## The damage zones of a mannequin only follow its bones while somebody who can hit it is close
## (UnitVisual._update_zones): moving a physics area every tick is the costly part of a crowd. The
## attacker may use any visual (greybox, mannequin, none), so the registry is fed by the unit itself
## (Unit._on_state_for_threats), not by the attacker's visual.

## Units in WINDUP or ACTIVE. Entries are removed when the state changes or the unit leaves the tree.
static var attackers: Array[Node3D] = []


static func set_threat(unit: Node3D, threatening: bool) -> void:
	var index := attackers.find(unit)
	if threatening and index < 0:
		attackers.append(unit)
	elif not threatening and index >= 0:
		attackers.remove_at(index)


## How far a blade can reach from the origin of `unit` (m): hand to tip of its weapon, plus the
## arm. Read through get() so that stand-ins of the unit work too. `fallback` when the unit has no weapon.
static func reach_of(unit: Object, arm_reach: float, fallback: float) -> float:
	var equipment: Object = unit.get(&"equipment") as Object
	var weapon: Object = equipment.get(&"weapon") as Object if equipment != null else null
	if weapon == null:
		return fallback
	return float(weapon.get(&"grip_length")) + float(weapon.get(&"blade_length")) + arm_reach
