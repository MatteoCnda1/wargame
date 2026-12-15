class_name UnitEquipment
extends Node
## What the unit carries: weapon, shield and armor (all Resources, see game/data/combat/).

## A new weapon may reach further than the grid of UnitThreats was built for.
@export var weapon: WeaponData:
	set(value):
		weapon = value
		UnitThreats.invalidate()
@export var shield: ShieldData
@export var armor: ArmorData
## The weapons at range. A unit brings out one of three: the sword with the shield (`weapon`, `shield`), the bow or the
## crossbow.
@export var bow: RangedWeaponData
@export var crossbow: RangedWeaponData
## What is in the hands now (a `Unit.WeaponSlot`). Only UnitRanged changes it.
var slot: int = 0


## The bow or the crossbow in the hands, or null with the sword (or with a slot whose weapon is missing).
func active_ranged() -> RangedWeaponData:
	return ranged_for(slot)


func ranged_for(weapon_slot: int) -> RangedWeaponData:
	match weapon_slot:
		1:
			return bow
		2:
			return crossbow
	return null


func is_ranged_active() -> bool:
	return active_ranged() != null


## Whether the slot can be brought out (the sword needs a weapon or a shield, the others their data).
func has_slot(weapon_slot: int) -> bool:
	if weapon_slot == 0:
		return weapon != null or shield != null
	return ranged_for(weapon_slot) != null


func speed_mult() -> float:
	return armor.speed_mult if armor != null else 1.0


func stamina_cost_mult() -> float:
	return armor.stamina_cost_mult if armor != null else 1.0


func stamina_regen_mult() -> float:
	return armor.stamina_regen_mult if armor != null else 1.0
