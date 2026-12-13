class_name HitReactionRules
extends Resource
## The physical part of a reaction to a blow (the simulation's): how far a blow, a parry and a rebound push the
## fighters, and whether a light blow stops the swing of its victim. Balance data, default instance
## game/data/combat/hit_reaction_rules.tres. What is drawn (the flinch, the head thrown back) is the business of
## the visual: game/data/visual/hit_reaction_profile.tres. The two meet in `HitInfo` and nothing else.
##
## Interruption, decided here and kept as it was before the pushes existed: a blow that is not parried and that is
## heavy staggers its victim (DamageRules.stagger_ticks), which stops whatever the victim was doing, a swing
## included, unless the victim is dodging. A light blow stops nothing (`light_stun_ticks` 0): two fighters who
## swing together trade blows, which is what the duel is balanced on. A light stun is a number to raise, not a rule
## to write.

@export_group("Victim of an unparried blow")
## Speed (m/s) the victim is shoved away from the attacker, by force. The distance is speed x 0.139 m with the
## default decay of ContactRules (a 1.2 m/s shove is 17 cm). Measured against the duel AI: at twice these
## values (0.9 / 2.4) the AI's defence rates on light spam fall from 14 / 26 / 43 % to 7 / 16 / 41 %
## (easy / normal / hard) because every shoved fighter has to close in again; at these values they stay at
## 13 / 24 / 40 %, the noise of the measure.
@export var shove_light: float = 0.45
@export var shove_heavy: float = 1.2
## Per zone [head, torso, arms, legs]: a blow to the arm barely moves the body, a blow to the chest does.
@export var zone_shove_mult: PackedFloat32Array = PackedFloat32Array([1.0, 1.0, 0.6, 0.8])
## Ticks of stun (STAGGERED) a light blow causes. Heavy blows use DamageRules.stagger_ticks.
@export var light_stun_ticks: int = 0

@export_group("Parry")
## Speed (m/s) of the one who parries, pushed back by the blow: a heavy blow makes them take a step back.
@export var parry_shove_light: float = 0.5
@export var parry_shove_heavy: float = 3.0
## The same when the guard breaks (no stamina left).
@export var guard_break_shove: float = 3.6
## Speed (m/s) of the attacker whose blade is stopped by a shield: the rebound.
@export var rebound_light: float = 0.0
@export var rebound_heavy: float = 1.4

@export_group("Direction")
## The push goes away from the attacker, turned towards the way the blade travelled by this much: 0 is straight away
## from the attacker, 1 follows the blade as much as the line between the two.
@export_range(0.0, 2.0) var blade_weight: float = 0.4


func zone_mult(zone: int) -> float:
	if zone < 0 or zone >= zone_shove_mult.size():
		return 1.0
	return zone_shove_mult[zone]
