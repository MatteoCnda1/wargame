class_name FakeEquipment
extends RefCounted
## The UnitEquipment / WeaponData members the presentation reads (blade geometry, metres).

class Weapon:
	extends RefCounted
	var grip_length: float = 0.2
	var blade_length: float = 0.9

var weapon: Weapon = Weapon.new()
