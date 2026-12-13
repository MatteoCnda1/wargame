class_name UnitEquipment
extends Node
## What the unit carries: weapon, shield and armor (all Resources, see game/data/combat/).

@export var weapon: WeaponData
@export var shield: ShieldData
@export var armor: ArmorData


func speed_mult() -> float:
	return armor.speed_mult if armor != null else 1.0


func stamina_cost_mult() -> float:
	return armor.stamina_cost_mult if armor != null else 1.0


func stamina_regen_mult() -> float:
	return armor.stamina_regen_mult if armor != null else 1.0
