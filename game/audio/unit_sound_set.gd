class_name UnitSoundSet
extends Resource
## Every sound of a fighter and the rules that pick them. No sound path lives in the code:
## the .tres (game/data/audio/, built by tools/build_sound_set.py) lists the files.

enum Covering { FLESH, CLOTH, MAIL, PLATE }
enum ShieldMaterial { WOOD, METAL }
enum Surface { GRASS, EARTH, STONE }

@export_group("Footsteps and gear")
@export var step_grass: SoundRole
@export var step_earth: SoundRole
@export var step_stone: SoundRole
@export var rustle_cloth: SoundRole
@export var rustle_mail: SoundRole
@export var rustle_plate: SoundRole
@export_group("Weapon")
@export var swing_light: SoundRole
@export var swing_heavy: SoundRole
@export_group("Hits")
## Indexed by Covering * 3 + Unit.DamageType (flesh, cloth, mail, plate x slash, blunt, pierce).
@export var impacts: Array[SoundRole] = []
## Added on top of a lethal hit.
@export var kill: SoundRole
@export var block_wood: SoundRole
@export var block_metal: SoundRole
@export var block_break: SoundRole
@export_group("Body")
## Indexed by Covering.
@export var fall: Array[SoundRole] = []
@export var land: SoundRole
@export var land_hard: SoundRole
@export_group("Voice")
@export var effort_light: SoundRole
@export var effort_heavy: SoundRole
@export var jump_voice: SoundRole
@export var pain: SoundRole
@export var death: SoundRole
@export var breath: SoundRole

@export_group("Choice rules")
## Armor resource path -> Covering. An armor missing here is classified by its torso slash resistance.
@export var armor_materials: Dictionary = {}
@export var mail_resistance: float = 0.4
@export var plate_resistance: float = 0.6
@export var cloth_resistance: float = 0.05
## Shield resource path -> ShieldMaterial (wood when missing).
@export var shield_materials: Dictionary = {}
## Per Unit.Zone [head, torso, arms, legs]: level (dB) and pitch of a hit.
@export var zone_volume_db: PackedFloat32Array = PackedFloat32Array([1.0, 0.0, -1.5, -2.0])
@export var zone_pitch: PackedFloat32Array = PackedFloat32Array([1.08, 1.0, 1.0, 0.94])
## A helmet (mail or plate armor) rings like plate when the head is hit.
@export var armored_head_is_plate: bool = true
@export var heavy_hit_db: float = 2.0
@export var heavy_hit_pitch: float = 0.92
@export var light_combo_db_step: float = 0.7

@export_group("Footsteps")
@export var default_surface: Surface = Surface.GRASS
@export var sprint_step_db: float = 2.0
@export var crouch_step_db: float = -8.0
## Gear rustle on every Nth step of an armored unit (cloth, mail or plate).
@export var rustle_every: int = 2

@export_group("Voice and breath")
@export var effort_light_chance: float = 0.25
@export var jump_voice_chance: float = 0.6
## Minimum ticks between two pain cries of the same unit.
@export var pain_min_ticks: int = 48
## Breathing starts below this stamina ratio (and on `exhausted`) and stops above recover_ratio.
@export var breath_low_ratio: float = 0.2
@export var breath_recover_ratio: float = 0.5
@export var breath_interval: float = 1.25

@export_group("Landing and falling")
## Landing speed (m/s) from which the hard landing plays.
@export var land_hard_speed: float = 7.0
@export var land_min_speed: float = 2.0
@export var body_fall_delay: float = 0.35

@export_group("Local player")
## The unit driven by the local player hears its own steps, gear and breath louder.
@export var local_step_db: float = 3.0
@export var local_breath_db: float = 5.0
@export var local_voice_db: float = 2.0


func step_role(surface: int) -> SoundRole:
	match surface:
		Surface.EARTH:
			return step_earth
		Surface.STONE:
			return step_stone
	return step_grass


func rustle_role(material: int) -> SoundRole:
	match material:
		Covering.CLOTH:
			return rustle_cloth
		Covering.MAIL:
			return rustle_mail
		Covering.PLATE:
			return rustle_plate
	return null


func impact_role(material: int, damage_type: int) -> SoundRole:
	var index := material * 3 + clampi(damage_type, 0, 2)
	return impacts[index] if index < impacts.size() else null


func fall_role(material: int) -> SoundRole:
	return fall[material] if material < fall.size() else null


## What covers the unit (armor class) (FLESH without armor).
func armor_material(armor: ArmorData) -> int:
	if armor == null:
		return Covering.FLESH
	if armor_materials.has(armor.resource_path):
		return armor_materials[armor.resource_path]
	var resistance := armor.resistance(Unit.DamageType.SLASH, Unit.Zone.TORSO)
	if resistance >= plate_resistance:
		return Covering.PLATE
	if resistance >= mail_resistance:
		return Covering.MAIL
	if resistance >= cloth_resistance:
		return Covering.CLOTH
	return Covering.FLESH


## What the blow actually strikes: the armor, except that a helmet rings like plate.
func hit_material(armor: ArmorData, zone: int) -> int:
	var material := armor_material(armor)
	if armored_head_is_plate and zone == Unit.Zone.HEAD and (material == Covering.MAIL or material == Covering.PLATE):
		return Covering.PLATE
	return material


func shield_material(shield: ShieldData) -> int:
	if shield != null and shield_materials.has(shield.resource_path):
		return shield_materials[shield.resource_path]
	return ShieldMaterial.WOOD


func block_role(shield: ShieldData) -> SoundRole:
	return block_metal if shield_material(shield) == ShieldMaterial.METAL else block_wood
