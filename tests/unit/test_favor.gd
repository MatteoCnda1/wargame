extends TestSuite
## The Favor of the crowd (docs/TECH.md 5.7): every rule of the scale in a scripted fight (a real swing, a real
## arrow) or, for the rules that depend on the clock alone, on the very events the fight would send; the tiers,
## the limits against abuse, the serialisation and the repeatability of the whole.

const KILL := UnitFavor.Reason.KILL
const KILL_GEAR := UnitFavor.Reason.KILL_GEAR
const HEAD_SHOT := UnitFavor.Reason.HEAD_SHOT
const RIPOSTE := UnitFavor.Reason.RIPOSTE
const STREAK := UnitFavor.Reason.STREAK
const OUTNUMBERED := UnitFavor.Reason.OUTNUMBERED
const LOW_HEALTH := UnitFavor.Reason.LOW_HEALTH
const LONG_FIGHT := UnitFavor.Reason.LONG_FIGHT
const FLEE := UnitFavor.Reason.FLEE
const AWAY := UnitFavor.Reason.AWAY
const FINISH_DOWNED := UnitFavor.Reason.FINISH_DOWNED
const FRIENDLY_HIT := UnitFavor.Reason.FRIENDLY_HIT
const FRIENDLY_KILL := UnitFavor.Reason.FRIENDLY_KILL

var fx: Phase2Fixture
var rules: FavorRules
var _spot: int = 0
var _next_id: int = 1


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true # the simulation is what is tested, not the pose
	await fx.setup(tree)
	rules = load(UnitFavor.RULES_PATH) as FavorRules
	Unit.report_setup_errors = false


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()
	ProjectileSystem.reset()


# --- Helpers ---------------------------------------------------------------------------------------------

## A fresh stretch of floor far from the others (the "away" and "around" rules look at distances).
func _origin() -> Vector3:
	_spot += 1
	return Vector3(-2900.0 + float(_spot) * 100.0, 0.0, 0.0)


func _stats(health: float = 1.0e6) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


func _new_game() -> void:
	CombatResolver.new_game()
	ProjectileSystem.reset()


func _spawn(position: Vector3, yaw: float, army: int, health: float = 1.0e6, controller: UnitController = null) -> Unit:
	var id := _next_id
	_next_id += 1
	return fx.spawn(position, yaw, id, controller if controller != null else DummyController.new(), army, _stats(health))


## Two units face to face, 1.3 m apart: `left` at the origin looking -Z, `right` behind it looking +Z.
func _pair(left_army: int, right_army: int, left_script: ScriptedController, right_health: float,
		right_script: UnitController = null, left_health: float = 1.0e6) -> Array[Unit]:
	var origin := _origin()
	var left := _spawn(origin, 0.0, left_army, left_health, left_script)
	var right := _spawn(origin + Vector3(0.0, 0.0, -1.3), PI, right_army, right_health, right_script)
	return [left, right] as Array[Unit]


func _reasons(unit: Unit) -> Array:
	return unit.favor.journal.map(func(entry: Array) -> int: return entry[1])


func _applied(unit: Unit) -> Array:
	return unit.favor.journal.map(func(entry: Array) -> float: return snappedf(entry[3], 0.001))


func _close(actual: float, expected: float, label: String) -> void:
	check(absf(actual - expected) < 0.001, "%s: expected %.3f, got %.3f" % [label, expected, actual])


## A blow as the resolver reports it. `lethal` kills the target through the unit's own death path.
func _blow(attacker: Unit, target: Unit, tick: int, health: float = 10.0, lethal: bool = false, blocked: bool = false,
		zone: int = Unit.Zone.TORSO, projectile: bool = false) -> HitInfo:
	var info := HitInfo.new()
	info.tick = tick
	info.attacker = attacker
	info.target = target
	info.zone = zone
	info.damage = health
	info.damage_applied = health
	info.blocked = blocked
	info.lethal = lethal
	info.friendly = attacker.army_id == target.army_id
	info.projectile = projectile
	CombatResolver.tick = tick
	if lethal:
		target.combat.kill(info) # blocked (if), hit_received, died: the order of a lethal blow
	else:
		if blocked:
			target.blocked.emit(info)
		target.hit_received.emit(info)
	if projectile:
		attacker.projectile_landed.emit(info)
	else:
		attacker.hit_landed.emit(info)
	return info


## `fresh` copies of the rules, so that a test can change a number without touching the shared resource.
func _own_rules(unit: Unit) -> FavorRules:
	var copy := rules.duplicate() as FavorRules
	unit.favor.rules = copy
	return copy


# --- The data --------------------------------------------------------------------------------------------

func test_the_scale_is_data_with_sane_signs_and_tiers() -> bool:
	check(rules != null, "the scale loads from favor_rules.tres")
	for gain: float in [rules.kill, rules.kill_gear_max, rules.head_shot, rules.riposte, rules.streak,
			rules.outnumbered_per_extra_enemy, rules.low_health, rules.long_fight, rules.commander_kill]:
		check(gain > 0.0, "a reward is positive (%.1f)" % gain)
	for loss: float in [rules.flee, rules.away, rules.finish_downed, rules.friendly_hit, rules.friendly_kill]:
		check(loss < 0.0, "a loss is negative (%.1f)" % loss)
	check(rules.friendly_kill < rules.friendly_hit, "killing an ally costs more than hitting one")
	check(rules.tier_thresholds.size() >= 5, "several tiers")
	for i: int in range(1, rules.tier_thresholds.size()):
		check(rules.tier_thresholds[i] > rules.tier_thresholds[i - 1], "tier %d is above tier %d" % [i + 1, i])
	check_eq(UnitFavor.REASON_NAMES.size(), UnitFavor.Reason.size(), "every reason has a name")
	check_eq(rules.tiers_for(0.0), 0, "no tier at 0")
	check_eq(rules.tiers_for(rules.tier_thresholds[0]), 1, "the first tier at its threshold")
	check_eq(rules.tiers_for(rules.tier_thresholds[1] - 0.01), 1, "and not the second just under it")
	check_eq(rules.tiers_for(1.0e9), rules.tier_thresholds.size(), "all of them at the top")
	return true


func test_every_fighter_carries_a_component_with_its_ids() -> bool:
	_new_game()
	var origin := _origin()
	var unit := fx.spawn(origin, 0.0, 77, DummyController.new(), 3, _stats())
	unit.player_id = 5
	check(unit.favor != null and unit.favor.unit == unit, "the unit has its Favor component")
	check_eq(unit.favor.value, 0.0, "it starts at zero")
	check_eq(unit.favor.dishonor, 0.0, "with no dishonour")
	var data := unit.favor.to_dict()
	check_eq(data["unit_id"], 77, "serialised with the unit id")
	check_eq(data["player_id"], 5, "the player id")
	check_eq(data["army_id"], 3, "and the army id")
	# An AI fighter and a player are the same component (GDD 14).
	var bot := fx.spawn(origin + Vector3(0.0, 0.0, -20.0), 0.0, 78, DuelAIController.new(), 4, _stats())
	check(bot.favor != null, "a bot has one too")
	return true


# --- Gains -----------------------------------------------------------------------------------------------

func test_a_kill_pays_and_a_better_equipped_victim_pays_more() -> bool:
	_new_game()
	# Equal gear: the base only.
	var even := _pair(0, 1, ScriptedController.new().attack(2), 1.0)
	fx.step(even, 60)
	check(even[1].is_dead, "the sword killed")
	_close(even[0].favor.value, rules.kill, "a kill of an equal")
	check_eq(_reasons(even[0]), [KILL], "only the kill is written")
	check_eq(even[1].favor.value, 0.0, "the dead earned nothing")
	# The victim wears full plate, the killer nothing: the armour part of the bonus is whole (half the gear).
	var plate := _pair(0, 1, ScriptedController.new().attack(2), 1.0)
	plate[1].equipment.armor = load("res://game/data/combat/plate_full.tres") as ArmorData
	fx.step(plate, 60)
	check(plate[1].is_dead, "the plate did not save it (1 HP)")
	_close(plate[0].favor.value, rules.kill + 0.5 * rules.kill_gear_max, "a kill of a man in full plate")
	check_eq(_reasons(plate[0]), [KILL, KILL_GEAR], "the base, then the gear")
	# The same plate on the killer: nothing extra.
	var armoured := _pair(0, 1, ScriptedController.new().attack(2), 1.0)
	armoured[0].equipment.armor = load("res://game/data/combat/plate_full.tres") as ArmorData
	armoured[1].equipment.armor = load("res://game/data/combat/plate_full.tres") as ArmorData
	fx.step(armoured, 60)
	_close(armoured[0].favor.value, rules.kill, "the same plate on both: the base only")
	# A worse victim pays no more, never less.
	var worse := _pair(0, 1, ScriptedController.new().attack(2), 1.0)
	worse[0].equipment.armor = load("res://game/data/combat/plate_full.tres") as ArmorData
	fx.step(worse, 60)
	_close(worse[0].favor.value, rules.kill, "a victim in worse gear: the base only")
	for units: Array in [even, plate, armoured, worse]:
		for unit: Unit in units:
			unit.free()
	return true


func test_the_gear_comparison_weighs_weapon_armour_and_shield() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -20.0), 0.0, 1)
	check_eq(rules.gear_superiority(b, a), 0.0, "the same gear")
	b.equipment.shield = null
	check_eq(rules.gear_superiority(b, a), 0.0, "a victim with less is not better")
	_close(rules.gear_superiority(a, b), rules.gear_shield_weight / (rules.gear_weapon_weight + rules.gear_armor_weight + rules.gear_shield_weight)
			* minf(1.0, rules.shield_rating(a.equipment.shield) / rules.gear_shield_span), "a shield the killer lacks")
	b.equipment.shield = a.equipment.shield
	var heavy := (a.equipment.weapon.duplicate() as WeaponData)
	heavy.slash_damage = 60.0
	b.equipment.weapon = heavy
	_close(rules.gear_superiority(b, a), 0.3, "a sword twice as hard: the weapon weight (the difference is the whole span)")
	_close(rules.armor_rating(load("res://game/data/combat/plate_full.tres") as ArmorData), 0.6608, "armour rating of the full plate")
	check_eq(rules.armor_rating(null), 0.0, "no armour")
	a.free()
	b.free()
	return true


func test_a_head_shot_pays_once_per_target_and_a_body_shot_nothing() -> bool:
	_new_game()
	var data := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	var origin := _origin()
	var shooter := _spawn(origin, 0.0, 0)
	var target := _spawn(origin + Vector3(0.0, 0.0, -8.0), PI, 1)
	var units: Array[Unit] = [shooter, target]
	# A body shot (1.0 m): nothing.
	ProjectileSystem.launch(shooter, data, origin + Vector3(0.0, 1.0, -0.8), Vector3(0.0, 0.0, -45.0), 0, 1.0)
	fx.step(units, 30)
	check(shooter.favor.journal.is_empty(), "a hit in the body earns nothing")
	# A head shot (1.75 m): the reward.
	ProjectileSystem.launch(shooter, data, origin + Vector3(0.0, 1.75, -0.8), Vector3(0.0, 0.0, -45.0), 1, 1.0)
	fx.step(units, 30)
	check_eq(_reasons(shooter), [HEAD_SHOT], "a head shot")
	_close(shooter.favor.value, rules.head_shot, "its value")
	# The same head again at once: the cooldown keeps it from paying twice.
	ProjectileSystem.launch(shooter, data, origin + Vector3(0.0, 1.75, -0.8), Vector3(0.0, 0.0, -45.0), 2, 1.0)
	fx.step(units, 30)
	_close(shooter.favor.value, rules.head_shot, "no second reward for the same head within the cooldown")
	# After the cooldown it pays again.
	fx.step(units, rules.head_shot_target_cooldown_ticks)
	ProjectileSystem.launch(shooter, data, origin + Vector3(0.0, 1.75, -0.8), Vector3(0.0, 0.0, -45.0), 3, 1.0)
	fx.step(units, 30)
	_close(shooter.favor.value, 2.0 * rules.head_shot, "and pays again after the cooldown")
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()
	return true


func test_a_lethal_head_shot_pays_the_shot_and_the_kill() -> bool:
	_new_game()
	var data := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	var origin := _origin()
	var shooter := _spawn(origin, 0.0, 0)
	var target := _spawn(origin + Vector3(0.0, 0.0, -8.0), PI, 1, 20.0)
	var units: Array[Unit] = [shooter, target]
	ProjectileSystem.launch(shooter, data, origin + Vector3(0.0, 1.75, -0.8), Vector3(0.0, 0.0, -45.0), 0, 1.0)
	fx.step(units, 30)
	check(target.is_dead, "the arrow killed")
	check_eq(_reasons(shooter), [HEAD_SHOT, KILL], "the shot, then the kill")
	_close(shooter.favor.value, rules.head_shot + rules.kill, "both")
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()
	return true


func test_an_arrow_at_an_ally_costs_and_never_pays() -> bool:
	_new_game()
	var data := load("res://game/data/ranged/arrow_war.tres") as ProjectileData
	var origin := _origin()
	var shooter := _spawn(origin, 0.0, 0)
	shooter.favor.value = 50.0
	var friend := _spawn(origin + Vector3(0.0, 0.0, -8.0), PI, 0)
	var units: Array[Unit] = [shooter, friend]
	ProjectileSystem.launch(shooter, data, origin + Vector3(0.0, 1.75, -0.8), Vector3(0.0, 0.0, -45.0), 0, 1.0)
	fx.step(units, 30)
	check_eq(_reasons(shooter), [FRIENDLY_HIT], "an arrow in the head of a friend: a loss, no head shot")
	_close(shooter.favor.value, 50.0 + rules.friendly_hit, "its value")
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()
	return true


func test_a_parry_followed_by_a_deadly_riposte_pays_and_a_parry_alone_pays_nothing() -> bool:
	_new_game()
	# The right unit holds its guard; the left one swings once (tick 2), is parried, and the right one answers.
	var shielded := ScriptedController.new().block(0, true)
	var left_health := 10.0 # one sword blow kills it
	var parry_only := _pair(0, 1, ScriptedController.new().attack(2), 1.0e6, shielded, left_health)
	fx.step(parry_only, 200)
	check(parry_only[1].favor.journal.is_empty() and parry_only[0].favor.journal.is_empty(), "a parry with no riposte: nobody earns anything")
	check_eq(parry_only[0].health_value, left_health, "the parried swing hurt nobody")
	# The answer comes about 25 ticks after the parry: inside the window.
	# (the parried blow pushes the attacker back: the answer has to step in)
	var answering := ScriptedController.new().block(0, true).move(16, Vector2(0.0, 1.0)).attack(26).stop(34)
	var riposte := _pair(0, 1, ScriptedController.new().attack(2), 1.0e6, answering, left_health)
	var parried: Array = []
	riposte[1].blocked.connect(func(info: HitInfo) -> void: parried.append(info.tick))
	fx.step(riposte, 200)
	check_eq(parried.size(), 1, "the swing was parried once")
	check(riposte[0].is_dead, "and the answer killed")
	check_eq(_reasons(riposte[1]), [KILL, RIPOSTE], "kill, then riposte")
	_close(riposte[1].favor.value, rules.kill + rules.riposte, "the riposte is on top of the kill")
	# The same answer far too late (the guard held for seconds): the kill only.
	var late := _pair(0, 1, ScriptedController.new().attack(2), 1.0e6, ScriptedController.new().block(0, true).move(146, Vector2(0.0, 1.0)).attack(156).stop(164), left_health)
	fx.step(late, 300)
	check(late[0].is_dead, "the late answer killed")
	check_eq(_reasons(late[1]), [KILL], "outside the window: the kill alone")
	for units: Array in [parry_only, riposte, late]:
		for unit: Unit in units:
			unit.free()
	return true


func test_three_distinct_victims_within_ten_seconds_make_a_streak() -> bool:
	_new_game()
	var origin := _origin()
	var killer := _spawn(origin, 0.0, 0)
	var victims: Array[Unit] = []
	for i: int in 5:
		victims.append(_spawn(origin + Vector3(0.0, 0.0, -50.0 - 5.0 * i), 0.0, 1))
	_blow(killer, victims[0], 100, 5.0, true)
	_blow(killer, victims[1], 400, 5.0, true)
	check_eq(_reasons(killer), [KILL, KILL], "two kills: no streak yet")
	_blow(killer, victims[2], 700, 5.0, true) # 600 ticks after the first: the window is inclusive
	check_eq(_reasons(killer), [KILL, KILL, KILL, STREAK], "the third within 600 ticks")
	_close(killer.favor.value, 3.0 * rules.kill + rules.streak, "paid once")
	_blow(killer, victims[3], 750, 5.0, true)
	check_eq(_reasons(killer).count(STREAK), 1, "the fourth does not pay it again: the count starts over")
	killer.favor.value = 0.0
	# Too slow: three kills spread over more than the window.
	var slow := _spawn(origin + Vector3(0.0, 0.0, 100.0), 0.0, 0)
	var slow_victims: Array[Unit] = []
	for i: int in 3:
		slow_victims.append(_spawn(origin + Vector3(40.0, 0.0, -50.0 - 5.0 * i), 0.0, 1))
	_blow(slow, slow_victims[0], 2000, 5.0, true)
	_blow(slow, slow_victims[1], 2400, 5.0, true)
	_blow(slow, slow_victims[2], 2601, 5.0, true)
	check_eq(_reasons(slow), [KILL, KILL, KILL], "601 ticks from the first to the third: no streak")
	return true


func test_a_streak_counts_distinct_victims_only() -> bool:
	_new_game()
	var origin := _origin()
	var killer := _spawn(origin, 0.0, 0)
	var dummy := _spawn(origin + Vector3(0.0, 0.0, -50.0), 0.0, 1)
	var other := _spawn(origin + Vector3(0.0, 0.0, -60.0), 0.0, 1)
	var own := _own_rules(killer)
	own.repeat_kill_ticks = 0 # the repeat rule off: only the distinct-victims rule is left to stop it
	_blow(killer, dummy, 100, 5.0, true)
	dummy.respawn(dummy.global_transform)
	_blow(killer, dummy, 200, 5.0, true)
	dummy.respawn(dummy.global_transform)
	_blow(killer, dummy, 300, 5.0, true)
	check_eq(_reasons(killer).count(STREAK), 0, "the same victim three times is not three victims")
	_blow(killer, other, 400, 5.0, true)
	check_eq(_reasons(killer).count(STREAK), 0, "two distinct ones in the window")
	return true


func test_the_same_victim_killed_again_soon_pays_nothing() -> bool:
	_new_game()
	var origin := _origin()
	var killer := _spawn(origin, 0.0, 0)
	var dummy := _spawn(origin + Vector3(0.0, 0.0, -50.0), 0.0, 1)
	_blow(killer, dummy, 100, 5.0, true)
	dummy.respawn(dummy.global_transform)
	_blow(killer, dummy, 100 + rules.repeat_kill_ticks - 1, 5.0, true)
	_close(killer.favor.value, rules.kill, "killed again just inside the cooldown: no second reward")
	dummy.respawn(dummy.global_transform)
	_blow(killer, dummy, 100 + rules.repeat_kill_ticks, 5.0, true)
	_close(killer.favor.value, 2.0 * rules.kill, "and again once the cooldown is over")
	return true


func test_outnumbered_and_low_health_kills_pay_extra() -> bool:
	_new_game()
	var origin := _origin()
	# 1 against 3 (the victim and two more): two extra enemies.
	var killer := _spawn(origin, 0.0, 0)
	var victim := _spawn(origin + Vector3(0.0, 0.0, -2.0), PI, 1)
	var more_a := _spawn(origin + Vector3(3.0, 0.0, -2.0), PI, 1)
	var more_b := _spawn(origin + Vector3(-3.0, 0.0, -4.0), PI, 2) # another army: still an enemy
	_blow(killer, victim, 100, 5.0, true)
	check_eq(_reasons(killer), [KILL, OUTNUMBERED], "outnumbered")
	_close(killer.favor.value, rules.kill + 2.0 * rules.outnumbered_per_extra_enemy, "two extra enemies")
	# An ally beside the killer takes one extra enemy away; a far enemy and a dead one do not count.
	var origin2 := _origin()
	var killer2 := _spawn(origin2, 0.0, 0)
	var ally := _spawn(origin2 + Vector3(1.0, 0.0, 0.0), 0.0, 0)
	var victim2 := _spawn(origin2 + Vector3(0.0, 0.0, -2.0), PI, 1)
	var enemy2 := _spawn(origin2 + Vector3(3.0, 0.0, -2.0), PI, 1)
	var far := _spawn(origin2 + Vector3(0.0, 0.0, -2.0 - rules.context_radius - 1.0), PI, 1)
	var dead := _spawn(origin2 + Vector3(-2.0, 0.0, -2.0), PI, 1)
	dead.combat.kill()
	_blow(killer2, victim2, 100, 5.0, true)
	check_eq(_reasons(killer2), [KILL], "the killer and an ally against the victim and one more enemy: even (a far or a dead one does not count)")
	# Even numbers: nothing.
	var origin3 := _origin()
	var killer3 := _spawn(origin3, 0.0, 0)
	var victim3 := _spawn(origin3 + Vector3(0.0, 0.0, -2.0), PI, 1)
	_blow(killer3, victim3, 100, 5.0, true)
	check_eq(_reasons(killer3), [KILL], "one against one")
	# The bonus is capped.
	var origin4 := _origin()
	var killer4 := _spawn(origin4, 0.0, 0)
	var victim4 := _spawn(origin4 + Vector3(0.0, 0.0, -2.0), PI, 1)
	for i: int in 6:
		_spawn(origin4 + Vector3(2.0 + 0.5 * i, 0.0, -3.0), PI, 1)
	_blow(killer4, victim4, 100, 5.0, true)
	_close(killer4.favor.value, rules.kill + rules.outnumbered_cap, "capped")
	# Little health left: a kill from 25 % or under.
	var origin5 := _origin()
	var hurt := _spawn(origin5, 0.0, 0, 100.0)
	hurt.health.value = 25.0
	var v5 := _spawn(origin5 + Vector3(0.0, 0.0, -50.0), PI, 1)
	_blow(hurt, v5, 100, 5.0, true)
	check_eq(_reasons(hurt), [KILL, LOW_HEALTH], "a kill at a quarter of the health")
	var fine := _spawn(origin5 + Vector3(0.0, 0.0, 200.0), 0.0, 0, 100.0)
	fine.health.value = 26.0
	var v6 := _spawn(origin5 + Vector3(0.0, 0.0, 150.0), PI, 1)
	_blow(fine, v6, 100, 5.0, true)
	check_eq(_reasons(fine), [KILL], "26 % is not little")
	return true


func test_a_long_balanced_fight_pays_both_fighters_up_to_the_limit() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 1)
	# Alternating blows, 10 each, every 30 ticks, for 2400 ticks.
	for t: int in range(0, 2400, 30):
		_blow(a, b, t, 10.0)
		_blow(b, a, t + 15, 10.0)
	check_eq(_reasons(a), [LONG_FIGHT, LONG_FIGHT, LONG_FIGHT], "three awards and no more (the limit per engagement)")
	check_eq(_reasons(b), [LONG_FIGHT, LONG_FIGHT, LONG_FIGHT], "the other fighter earns the same")
	check_eq(a.favor.journal[0][0], 600, "the first award after 600 ticks of engagement")
	_close(a.favor.value, 3.0 * rules.long_fight, "its value")
	return true


func test_a_fight_that_is_not_balanced_pays_nothing() -> bool:
	_new_game()
	var origin := _origin()
	# One-sided: only one side strikes.
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 1)
	for t: int in range(0, 2400, 30):
		_blow(a, b, t, 10.0)
	check(a.favor.journal.is_empty() and b.favor.journal.is_empty(), "a massacre is not a long fight")
	# Crushing: both strike, ten times the damage one way.
	var c := _spawn(origin + Vector3(0.0, 0.0, -100.0), 0.0, 0)
	var d := _spawn(origin + Vector3(0.0, 0.0, -101.3), PI, 1)
	for t: int in range(0, 2400, 30):
		_blow(c, d, t, 10.0)
		_blow(d, c, t + 15, 1.0)
	check(c.favor.journal.is_empty() and d.favor.journal.is_empty(), "one fighter taking ten times what it gives is not balanced")
	# Parries only: nobody is hurt, both keep exchanging: balanced.
	var e := _spawn(origin + Vector3(0.0, 0.0, -200.0), 0.0, 0)
	var f := _spawn(origin + Vector3(0.0, 0.0, -201.3), PI, 1)
	for t: int in range(0, 700, 30):
		_blow(e, f, t, 0.0, false, true)
		_blow(f, e, t + 15, 0.0, false, true)
	check_eq(_reasons(e), [LONG_FIGHT], "two guards trading parries for 10 s: a long fight")
	return true


func test_two_engagements_far_apart_in_time_do_not_add_up() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 1)
	for t: int in range(0, 400, 30):
		_blow(a, b, t, 10.0)
		_blow(b, a, t + 15, 10.0)
	# A pause longer than the gap, then another short exchange: 600 ticks since the first blow, 200 since the new start.
	var start := 400 + rules.engagement_gap_ticks + 100
	for t: int in range(start, start + 300, 30):
		_blow(a, b, t, 10.0)
		_blow(b, a, t + 15, 10.0)
	check(a.favor.journal.is_empty(), "the pause started a new engagement: no award")
	return true


func test_a_friendly_blow_costs_and_a_friendly_kill_costs_more_and_dishonours() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var friend := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 0)
	a.favor.value = 60.0
	_blow(a, friend, 100, 10.0)
	check_eq(_reasons(a), [FRIENDLY_HIT], "a blow at an ally")
	_close(a.favor.value, 60.0 + rules.friendly_hit, "its cost")
	_blow(a, friend, 200, 0.0, false, true) # parried by the ally: still a blow at an ally
	check_eq(_reasons(a), [FRIENDLY_HIT, FRIENDLY_HIT], "a parried blow too")
	_blow(a, friend, 300, 5.0, true)
	check_eq(_reasons(a), [FRIENDLY_HIT, FRIENDLY_HIT, FRIENDLY_KILL], "the kill is a loss, not a reward")
	_close(a.favor.value, 60.0 + 2.0 * rules.friendly_hit + rules.friendly_kill, "and what it costs")
	_close(a.favor.dishonor, rules.friendly_kill_dishonor, "killing an ally is dishonourable")
	check_eq(friend.favor.value, 0.0, "the victim earns nothing")
	# The real thing: a swing at an ally in a scripted duel.
	var duel := _pair(0, 0, ScriptedController.new().attack(2), 1.0e6)
	duel[0].favor.value = 30.0
	fx.step(duel, 60)
	check_eq(_reasons(duel[0]), [FRIENDLY_HIT], "a real swing at a man of the same army")
	_close(duel[0].favor.value, 30.0 + rules.friendly_hit, "costs the scale's price")
	for unit: Unit in duel:
		unit.free()
	return true


func test_friendly_fire_losses_are_capped_per_window() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var friend := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 0)
	a.favor.value = 200.0
	for i: int in 20:
		_blow(a, friend, 100 + i, 10.0)
	_close(a.favor.value, 200.0 - rules.friendly_window_cap, "20 blows at an ally cost no more than the cap in one window")
	_blow(a, friend, 100 + rules.window_ticks + 5, 10.0)
	_close(a.favor.value, 200.0 - rules.friendly_window_cap + rules.friendly_hit, "a new window, a new loss")
	return true


func test_a_corpse_earns_and_costs_nothing() -> bool:
	_new_game()
	# The simulation never reports a blow at a corpse...
	var duel := _pair(0, 1, ScriptedController.new().attack(2).attack(80).attack(160), 1.0)
	fx.step(duel, 40)
	check(duel[1].is_dead, "dead")
	var after_kill := duel[0].favor.value
	var entries := duel[0].favor.journal.size()
	fx.step(duel, 200)
	check_eq(duel[0].favor.value, after_kill, "two more swings through the body earned nothing")
	check_eq(duel[0].favor.journal.size(), entries, "and wrote nothing")
	# ...and if one ever did, it is ignored all the same (a blow at a dead unit that is not the killing blow).
	var other := _spawn(_origin(), 0.0, 1)
	other.combat.kill()
	_blow(duel[0], other, 500, 10.0)
	check_eq(duel[0].favor.journal.size(), entries, "an event about a corpse is ignored")
	for unit: Unit in duel:
		unit.free()
	return true


func test_finishing_a_downed_enemy_costs_and_dishonours_and_pays_no_kill() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	a.favor.value = 50.0
	var down := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 1)
	check(not down.is_downed, "nobody is downed by default (no such state yet)")
	down.is_downed = true
	_blow(a, down, 100, 10.0) # hurting a downed man is not the finish
	check(a.favor.journal.is_empty(), "a blow at a downed enemy that does not kill: nothing")
	_blow(a, down, 200, 5.0, true)
	check_eq(_reasons(a), [FINISH_DOWNED], "the finish: a loss and no kill")
	_close(a.favor.value, 50.0 + rules.finish_downed, "the loss")
	_close(a.favor.dishonor, rules.finish_downed_dishonor, "and the dishonour")
	var standing := _spawn(origin + Vector3(0.0, 0.0, -50.0), 0.0, 1)
	_blow(a, standing, 300, 5.0, true)
	_close(a.favor.dishonor, rules.finish_downed_dishonor, "killing a man on his feet adds none")
	return true


func test_the_commander_and_the_direction_of_blows_are_only_hooks() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 1)
	check(not a.favor._is_commander(b), "no commanders yet: the hook says no")
	_blow(a, b, 100, 5.0, true)
	_close(a.favor.value, rules.kill, "a kill pays the base, nothing for a position (face, flank, back come with the morale hooks)")
	check(rules.commander_kill > 0.0, "the value of a commander is in the scale already")
	return true
