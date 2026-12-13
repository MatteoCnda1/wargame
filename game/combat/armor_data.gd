class_name ArmorData
extends Resource
## Armor balance data. Resistances are indexed by zone: [head, torso, arms, legs].

enum ArmorMaterial { AUTO, CLOTH, MAIL, PLATE }

@export var display_name: String = "Gambeson"
## What the armor is made of, for the sound of its hits, its rustle and the fall of the body (UnitSoundSet).
## AUTO classifies it from its resistances.
@export var material: ArmorMaterial = ArmorMaterial.AUTO
@export_group("Resistance per damage type and zone [head, torso, arms, legs]")
@export var resist_slash: PackedFloat32Array = PackedFloat32Array([0.1, 0.1, 0.1, 0.1])
@export var resist_blunt: PackedFloat32Array = PackedFloat32Array([0.3, 0.3, 0.3, 0.3])
@export var resist_pierce: PackedFloat32Array = PackedFloat32Array([0.05, 0.05, 0.05, 0.05])
@export_group("Penalties")
## Weight of the armor (kg), added to the mass of the body: a heavy man-at-arms is harder to push.
@export var mass: float = 0.0
@export var speed_mult: float = 1.0
## Multiplies the stamina cost of sprinting, attacking, dodging and blocking.
@export var stamina_cost_mult: float = 1.0
@export var stamina_regen_mult: float = 1.0


## `damage_type` and `zone` use the Unit.DamageType and Unit.Zone values.
func resistance(damage_type: int, zone: int) -> float:
	var table := resist_slash
	match damage_type:
		1:
			table = resist_blunt
		2:
			table = resist_pierce
	if zone < 0 or zone >= table.size():
		return 0.0
	return table[zone]
