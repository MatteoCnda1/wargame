class_name FavorRules
extends Resource
## The scale of the Favor of the crowd (GDD 6): what a fighter earns or loses, the tiers, and the limits against
## abuse. Balance data (game/data/combat/favor_rules.tres): every number lives there, none in the code
## (UnitFavor applies them). Durations are in physics ticks (60 per second), distances in metres.
## The reasoning behind the numbers is in docs/TECH.md 5.7.

@export_group("Kills")
## A kill of an enemy.
@export var kill: float = 10.0
## Added to a kill, times how much better the victim's gear is than the killer's (0 to 1, see gear_superiority).
@export var kill_gear_max: float = 10.0
## The same victim (unit_id) killed again within this time earns nothing (a respawning dummy is not a gold mine).
@export var repeat_kill_ticks: int = 1800
## Reserved: killing a commander. There are no commanders yet (UnitFavor._is_commander always says no).
@export var commander_kill: float = 40.0

@export_group("Gear comparison")
## Weights of the three parts of the gear in "the victim is better equipped" (normalised, any scale).
@export var gear_weapon_weight: float = 0.3
@export var gear_armor_weight: float = 0.5
@export var gear_shield_weight: float = 0.2
## The difference (victim minus killer) that counts as fully better, per part: damage points per swing for the
## weapon, 0..1 mean resistance for the armour, 0..1 damage reduction for the shield.
@export var gear_weapon_span: float = 30.0
@export var gear_armor_span: float = 0.5
@export var gear_shield_span: float = 0.85
## Weight of each hit zone in the mean resistance of an armour [head, torso, arms, legs].
@export var armor_zone_weights: PackedFloat32Array = PackedFloat32Array([0.2, 0.5, 0.15, 0.15])

@export_group("Ranged")
## A bow or crossbow shot that reaches the head and hurts (arrows and bolts only, GDD 6).
@export var head_shot: float = 6.0
## The same victim's head earns again only after this time.
@export var head_shot_target_cooldown_ticks: int = 600
## Most a fighter can earn from head shots per window of `window_ticks` (0 = no limit).
@export var head_shot_window_cap: float = 24.0

@export_group("Skill")
## A lethal blow struck soon after parrying a blow of the same enemy.
@export var riposte: float = 8.0
## From the parry to the lethal blow (the parry reaction, a new swing and its windup take about 25 ticks).
@export var riposte_window_ticks: int = 90
## `streak_kills` distinct victims within `streak_window_ticks`.
@export var streak: float = 20.0
@export var streak_kills: int = 3
@export var streak_window_ticks: int = 600

@export_group("Won against the odds")
## A kill with more enemies than allies around (the victim counts as an enemy, the killer as an ally).
@export var outnumbered_per_extra_enemy: float = 5.0
@export var outnumbered_cap: float = 15.0
## Enemies minus allies must reach this to count, and the enemies must be at least `outnumbered_min_ratio` times
## the allies: a real disadvantage, not the density of a melee (at equal numbers a kill is surrounded by
## three or four enemies and as many allies, one more of either is chance).
@export var outnumbered_min_difference: int = 2
@export var outnumbered_min_ratio: float = 1.5
## Who is "around" (m), living units only.
@export var context_radius: float = 10.0
## A kill with the health of the killer at or under this fraction of its maximum.
@export var low_health: float = 8.0
@export_range(0.0, 1.0) var low_health_fraction: float = 0.25

@export_group("Long balanced fight")
## Earned by both fighters, once per `long_fight_interval_ticks` of an engagement that stays balanced.
@export var long_fight: float = 5.0
@export var long_fight_interval_ticks: int = 600
## At most this many awards per engagement.
@export var long_fight_max_awards: int = 3
## After a long-fight award, the next one against the same opponent waits this long (the pair parrying for
## ever must not climb the tiers): 18000 ticks = 5 minutes.
@export var long_fight_opponent_ticks: int = 18000
## Both fighters must have dealt or taken at least this many blows (a parried blow counts).
@export var long_fight_min_blows: int = 3
## The smaller of the damage dealt and taken must be at least this fraction of the larger one (or the
## difference under `long_fight_slack_health`: two shields trading parries are balanced).
@export_range(0.0, 1.0) var long_fight_balance: float = 0.35
@export var long_fight_slack_health: float = 15.0
## Blows more than this far apart belong to two different engagements.
@export var engagement_gap_ticks: int = 300
@export var long_fight_window_cap: float = 20.0

@export_group("Losses")
## Running away from an engaged fight.
@export var flee: float = -8.0
## Staying away from every fight, once per `away_period_ticks`.
@export var away: float = -2.0
## Finishing a downed enemy: the loss and the dishonour. No kill reward is paid for it.
@export var finish_downed: float = -15.0
@export var finish_downed_dishonor: float = 1.0
## Hitting an ally (a blow, a parried blow, an arrow) and killing one.
@export var friendly_hit: float = -5.0
@export var friendly_kill: float = -25.0
@export var friendly_kill_dishonor: float = 1.0
## Most a fighter loses to friendly fire per window of `window_ticks` (0 = no limit).
@export var friendly_window_cap: float = 60.0

@export_group("Engagement and flight")
## A fighter is engaged for this long after its last blow dealt or taken (melee only).
@export var engaged_ticks: int = 360
## While engaged, the position is sampled this often.
@export var flee_sample_ticks: int = 30
## Flight = this many samples in a row of moving away on purpose, over at least `flee_distance` in all.
@export var flee_samples_needed: int = 3
@export var flee_distance: float = 6.0
## A sample counts as moving away when the step is at least this long (m) and its direction has at least this
## cosine with the line from the opponent (0.5 = within 60 degrees).
@export var flee_min_step: float = 1.2
@export_range(0.0, 1.0) var flee_min_alignment: float = 0.5
## After a flight is charged, the next one is charged no sooner than this.
@export var flee_cooldown_ticks: int = 600
## A flight is watched only if the opponent is within this distance (m) when the watch starts: one that
## backs off or was thrown back is not chased by a fighter who then walks away.
@export var flee_start_max_distance: float = 5.0

@export_group("Away from the fights")
## A fighter that has been in a fight is "away" after this long without a blow, an arrow loosed or received,
## and with no enemy within `away_radius`.
@export var away_after_ticks: int = 2700
@export var away_period_ticks: int = 1200
@export var away_radius: float = 30.0
## Nobody is charged while the whole battle is quiet: no blow anywhere for this long (the fight is over, or the
## armies are marching towards each other), or no living enemy left (CombatResolver.last_blow_tick).
@export var battle_idle_ticks: int = 900
## How often an idle fighter looks at itself.
@export var away_sample_ticks: int = 120

@export_group("Limits")
## Tumbling window of the caps above and of the overall cap.
@export var window_ticks: int = 3600
## Most a fighter can earn per window, whatever the reasons (0 = no limit): a net against a hole in the rules.
@export var gain_window_cap: float = 400.0
## Per-target records (cooldowns, parries, kills) older than this are forgotten.
@export var memory_ticks: int = 3600
@export var log_capacity: int = 64

@export_group("Tiers")
## Favor needed for the 1st, 2nd... tier. Each tier is reached once per game (UnitFavor header).
@export var tier_thresholds: PackedFloat32Array = PackedFloat32Array([25.0, 60.0, 105.0, 160.0, 225.0, 300.0, 385.0, 480.0])


## How far the victim's gear is above the killer's, from 0 (as good or worse) to 1 (far better), mixing weapon,
## armour and shield with their weights.
func gear_superiority(victim: Unit, killer: Unit) -> float:
	var total_weight := maxf(0.0, gear_weapon_weight) + maxf(0.0, gear_armor_weight) + maxf(0.0, gear_shield_weight)
	if total_weight <= 0.0:
		return 0.0
	var weapon := _part(weapon_rating(victim) - weapon_rating(killer), gear_weapon_span)
	var armor := _part(armor_rating(victim.equipment.armor) - armor_rating(killer.equipment.armor), gear_armor_span)
	var shield := _part(shield_rating(victim.equipment.shield) - shield_rating(killer.equipment.shield), gear_shield_span)
	return clampf((weapon * maxf(0.0, gear_weapon_weight) + armor * maxf(0.0, gear_armor_weight)
			+ shield * maxf(0.0, gear_shield_weight)) / total_weight, 0.0, 1.0)


## Damage points of one blow or shot of what the unit holds (the bow or crossbow when brought out, else the sword).
func weapon_rating(unit: Unit) -> float:
	var equipment := unit.equipment
	var ranged := equipment.active_ranged()
	if ranged != null and ranged.projectile != null:
		var data := ranged.projectile
		return maxf(0.0, data.slash_damage) + maxf(0.0, data.blunt_damage) + maxf(0.0, data.pierce_damage)
	var weapon := equipment.weapon
	if weapon == null:
		return 0.0
	return maxf(0.0, weapon.slash_damage) + maxf(0.0, weapon.blunt_damage) + maxf(0.0, weapon.pierce_damage)


## Mean resistance of an armour over the damage types and (weighted) over the zones, 0 for no armour.
func armor_rating(armor: ArmorData) -> float:
	if armor == null:
		return 0.0
	var sum := 0.0
	var weights := 0.0
	for zone: int in 4:
		var weight := armor_zone_weights[zone] if zone < armor_zone_weights.size() else 0.25
		weight = maxf(0.0, weight)
		var resistance := 0.0
		for damage_type: int in 3:
			resistance += clampf(armor.resistance(damage_type, zone), 0.0, 1.0)
		sum += weight * resistance / 3.0
		weights += weight
	return sum / weights if weights > 0.0 else 0.0


func shield_rating(shield: ShieldData) -> float:
	return clampf(shield.damage_reduction, 0.0, 1.0) if shield != null else 0.0


## The number of tiers whose threshold `favor` reaches.
func tiers_for(favor: float) -> int:
	var count := 0
	for threshold: float in tier_thresholds:
		if favor >= threshold:
			count += 1
		else:
			break
	return count


static func _part(difference: float, span: float) -> float:
	return clampf(difference / span, 0.0, 1.0) if span > 0.0 else (1.0 if difference > 0.0 else 0.0)
