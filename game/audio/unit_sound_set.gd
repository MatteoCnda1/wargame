class_name UnitSoundSet
extends Resource
## Every sound of a fighter and the rules that pick them. No sound path lives in the code:
## the .tres (game/data/audio/, built by tools/build_sound_set.py) lists the files.

enum Covering { FLESH, CLOTH, MAIL, PLATE }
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
## Shield against shield: volume (dB) of the weakest and of the strongest clash, and the pitch (a clash
## sounds lower and duller than a blade on a shield: two big wooden faces).
@export var clash_min_db: float = -9.0
@export var clash_max_db: float = -1.0
@export var clash_pitch: float = 0.88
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
## Slash resistance (of the zone struck, or of the torso for the whole outfit) from which an armor
## sounds like cloth, mail or plate; below cloth_resistance it sounds like bare flesh.
## The material declared on the ArmorData (ArmorData.material) wins over the classification of the outfit.
@export var cloth_resistance: float = 0.05
@export var mail_resistance: float = 0.3
@export var plate_resistance: float = 0.6
## Per Unit.Zone [head, torso, arms, legs]: level (dB) and pitch of a hit.
@export var zone_volume_db: PackedFloat32Array = PackedFloat32Array([1.0, 0.0, -1.5, -2.0])
@export var zone_pitch: PackedFloat32Array = PackedFloat32Array([1.08, 1.0, 1.0, 0.94])
## A helmet (mail or plate armor) rings like plate when the head is hit.
@export var armored_head_is_plate: bool = true
@export var heavy_hit_db: float = 2.0
@export var heavy_hit_pitch: float = 0.92
@export var light_combo_db_step: float = 0.7
## Extra priority of the killing thud and of the death cry in a crowded voice pool.
@export var kill_priority_bonus: float = 30.0
@export var death_priority_bonus: float = 20.0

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
## The interval between two breaths is multiplied by a random factor in [min, max].
@export var breath_interval_jitter: Vector2 = Vector2(0.85, 1.2)

@export_group("Landing and falling")
## Landing speed (m/s) from which the hard landing plays.
@export var land_hard_speed: float = 7.0
@export var land_min_speed: float = 2.0
## Level (dB) of a landing at land_min_speed; it rises to 0 at land_hard_speed.
@export var land_soft_db: float = -9.0
@export var body_fall_delay: float = 0.35

@export_group("Local player")
## The unit driven by the local player hears its own steps, gear and breath louder.
@export var local_step_db: float = 3.0
@export var local_breath_db: float = 5.0
@export var local_voice_db: float = 2.0

@export_group("Gear and body")
## Height above the feet (m) where each kind of sound is placed.
@export var head_height: float = 1.6
@export var chest_height: float = 1.2
@export var weapon_height: float = 1.3
@export var fallen_body_height: float = 0.3
@export var step_rustle_height: float = 1.0
## Gear shifting (rustle): when a light attack is pressed, when dodging, when a held attack becomes heavy.
@export var attack_rustle_db: float = -2.0
@export var dodge_rustle_db: float = 2.0
@export var upgrade_rustle_pitch: float = 0.92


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


## Covering class of a slash resistance (FLESH below cloth_resistance).
func covering_for_resistance(resistance: float) -> int:
	if resistance >= plate_resistance:
		return Covering.PLATE
	if resistance >= mail_resistance:
		return Covering.MAIL
	if resistance >= cloth_resistance:
		return Covering.CLOTH
	return Covering.FLESH


## What covers the unit as a whole (rustle, fall of the body): the declared material of the armor,
## else its torso resistance. FLESH without armor.
func armor_material(armor: ArmorData) -> int:
	if armor == null:
		return Covering.FLESH
	match armor.material:
		ArmorData.ArmorMaterial.CLOTH:
			return Covering.CLOTH
		ArmorData.ArmorMaterial.MAIL:
			return Covering.MAIL
		ArmorData.ArmorMaterial.PLATE:
			return Covering.PLATE
	return covering_for_resistance(armor.resistance(Unit.DamageType.SLASH, Unit.Zone.TORSO))


## What the blow actually strikes: the covering of the zone (classified by the armor's slash resistance
## there, never above what the armor is made of), and a helmet rings like plate.
func hit_material(armor: ArmorData, zone: int) -> int:
	if armor == null:
		return Covering.FLESH
	var material := mini(covering_for_resistance(armor.resistance(Unit.DamageType.SLASH, zone)), armor_material(armor))
	if armored_head_is_plate and zone == Unit.Zone.HEAD and (material == Covering.MAIL or material == Covering.PLATE):
		return Covering.PLATE
	return material


func block_role(shield: ShieldData) -> SoundRole:
	return block_metal if shield != null and shield.material == ShieldData.ShieldMaterial.METAL else block_wood
