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
	# 58 places along x, then the next row along z (the floor is 6000 m wide: past +-3000 units fall).
	return Vector3(-2900.0 + float(_spot % 58) * 100.0, 0.0, -1500.0 + float(_spot / 58) * 100.0)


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


## The tick after a round: what waits for its end (the low-health bonus of a kill) is settled.
func _settle(unit: Unit) -> void:
	CombatResolver.tick += 1
	unit.favor.tick()


## `ticks` of simulation while two far-away fighters keep exchanging blows: the battle goes on elsewhere.
func _step_noisy(units: Array[Unit], noise_a: Unit, noise_b: Unit, ticks: int) -> void:
	var done := 0
	while done < ticks:
		fx.step(units, 300)
		done += 300
		_blow(noise_a, noise_b, CombatResolver.tick, 1.0)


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
	check_eq(_reasons(hurt), [KILL], "the low-health bonus waits for the end of the round")
	_settle(hurt)
	check_eq(_reasons(hurt), [KILL, LOW_HEALTH], "a kill at a quarter of the health")
	var fine := _spawn(origin5 + Vector3(0.0, 0.0, 200.0), 0.0, 0, 100.0)
	fine.health.value = 26.0
	var v6 := _spawn(origin5 + Vector3(0.0, 0.0, 150.0), PI, 1)
	_blow(fine, v6, 100, 5.0, true)
	_settle(fine)
	check_eq(_reasons(fine), [KILL], "26 % is not little")
	return true


func test_a_real_disadvantage_is_needed_for_the_outnumbered_bonus() -> bool:
	_new_game()
	var cases := [[1, 1, false], [3, 1, true], [2, 1, false], [4, 3, false], [5, 3, true], [4, 2, true], [7, 5, false], [6, 4, true]]
	for entry: Array in cases:
		var enemies: int = entry[0] # the victim included
		var allies: int = entry[1] # the killer included
		var origin := _origin()
		var killer := _spawn(origin, 0.0, 0)
		var victim := _spawn(origin + Vector3(0.0, 0.0, -2.0), PI, 1)
		for i: int in enemies - 1:
			_spawn(origin + Vector3(1.0 + 0.5 * i, 0.0, -3.0), PI, 1)
		for i: int in allies - 1:
			_spawn(origin + Vector3(-1.0 - 0.5 * i, 0.0, 1.0), 0.0, 0)
		_blow(killer, victim, 100, 5.0, true)
		check_eq(_reasons(killer).has(OUTNUMBERED), entry[2], "%d enemies against %d allies" % [enemies, allies])
	return true


func test_a_long_balanced_fight_pays_both_fighters_up_to_the_limit() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 1)
	# Alternating blows, 10 each, every 30 ticks, for 2400 ticks.
	for t: int in range(0, 3900, 30):
		_blow(a, b, t, 10.0)
		_blow(b, a, t + 15, 10.0)
	check_eq(_reasons(a), [LONG_FIGHT, LONG_FIGHT, LONG_FIGHT], "three awards and no more, though it goes on (the limit per engagement)")
	check_eq(_reasons(b), [LONG_FIGHT, LONG_FIGHT, LONG_FIGHT], "the other fighter earns the same")
	check_eq(a.favor.journal[0][0], 600, "the first award after 600 ticks of engagement")
	_close(a.favor.value, 3.0 * rules.long_fight, "its value")
	return true


func test_the_same_two_men_do_not_earn_the_long_fight_again_before_the_delay() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 1)
	for t: int in range(0, 1830, 30): # three awards (600, 1200, 1800)
		_blow(a, b, t, 10.0)
		_blow(b, a, t + 15, 10.0)
	check_eq(_reasons(a).count(LONG_FIGHT), 3, "the first fight pays three times")
	# A pause longer than the engagement gap, then the same two parry for ever: nothing more before the delay.
	var resume := 1800 + rules.engagement_gap_ticks + 100
	var until := 1800 + rules.long_fight_opponent_ticks
	for t: int in range(resume, until - 100, 30):
		_blow(a, b, t, 10.0, false, true)
		_blow(b, a, t + 15, 10.0, false, true)
	check_eq(_reasons(a).count(LONG_FIGHT), 3, "parrying for ever for %d ticks: no more" % (until - resume))
	check_eq(_reasons(b).count(LONG_FIGHT), 3, "for either of them")
	for t: int in range(until - 100, until + 300, 30):
		_blow(a, b, t, 10.0, false, true)
		_blow(b, a, t + 15, 10.0, false, true)
	check_eq(_reasons(a).count(LONG_FIGHT), 4, "after the delay it pays again")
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


func test_an_arrow_that_kills_an_ally_is_a_loss_and_dishonours() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var friend := _spawn(origin + Vector3(0.0, 0.0, -30.0), 0.0, 0)
	a.favor.value = 60.0
	_blow(a, friend, 100, 5.0, true, false, Unit.Zone.TORSO, true)
	check_eq(_reasons(a), [FRIENDLY_KILL], "an ally killed by an arrow")
	_close(a.favor.value, 60.0 + rules.friendly_kill, "costs the same")
	_close(a.favor.dishonor, rules.friendly_kill_dishonor, "and dishonours")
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
	var last_fight: int = duel[0].favor._last_combat_tick
	_blow(duel[0], other, 500, 10.0)
	check_eq(duel[0].favor.journal.size(), entries, "an event about a corpse is ignored")
	check_eq(duel[0].favor._last_combat_tick, last_fight, "pounding a corpse is not being in a fight (it would hide the away rule)")
	check(duel[0].favor._engagements.get(other.unit_id) == null, "nor an engagement")
	# A dead ally: no friendly-fire loss either.
	var ally_corpse := _spawn(_origin(), 0.0, 0)
	ally_corpse.combat.kill()
	duel[0].favor.value = 40.0
	_blow(duel[0], ally_corpse, 600, 10.0)
	check_eq(duel[0].favor.value, 40.0, "a blow at a dead ally costs nothing")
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


# --- Losses: flight and distance ------------------------------------------------------------------------

## The right unit is struck at tick ~15 (so it is engaged), then does `after`.
func _runner(after: ScriptedController, slot: int = Unit.WeaponSlot.SWORD, hit: bool = true) -> Array[Unit]:
	var attacker := ScriptedController.new()
	if hit:
		attacker.attack(2)
	var units := _pair(0, 1, attacker, 1.0e6, after)
	units[1].favor.value = 30.0
	units[1].equipment.slot = slot
	return units


func test_running_away_from_an_engaged_fight_costs_favor_once() -> bool:
	_new_game()
	# Turn away (yaw 0 looks along -Z, the other fighter is behind) and sprint.
	var flight := ScriptedController.new().look(30, 0.0).move(30, Vector2(0.0, 1.0)).sprint(30, true)
	var units := _runner(flight)
	fx.step(units, 400)
	check_eq(_reasons(units[1]), [FLEE], "one flight, written once (the cooldown holds the next)")
	_close(units[1].favor.value, 30.0 + rules.flee, "its cost")
	check(units[1].favor.journal[0][0] >= 30 + 3 * rules.flee_sample_ticks, "after the samples it takes (%d)" % units[1].favor.journal[0][0])
	check_eq(units[0].favor.value, 0.0, "the one who stayed loses nothing")
	for unit: Unit in units:
		unit.free()
	return true


func test_an_opponent_that_is_far_when_the_watch_starts_is_not_run_from() -> bool:
	_new_game()
	var flight := ScriptedController.new().look(30, 0.0).move(30, Vector2(0.0, 1.0)).sprint(30, true)
	var units := _runner(flight)
	for i: int in 80: # until the first blow has landed
		fx.step(units, 1)
		if units[1].favor._exchange_tick >= 0:
			break
	check(units[1].favor._exchange_tick >= 0, "engaged")
	var gap: Vector3 = units[0].global_position - units[1].global_position
	units[0].global_position = units[1].global_position + gap.normalized() * (rules.flee_start_max_distance + 8.0)
	fx.step(units, 400)
	check(units[1].favor.journal.is_empty(), "he backed off or was thrown back far: walking away afterwards is not a flight")
	for unit: Unit in units:
		unit.free()
	return true


func test_a_bow_taken_out_after_the_exchange_does_not_cancel_the_flight() -> bool:
	_new_game()
	var flight := ScriptedController.new().look(30, 0.0).move(30, Vector2(0.0, 1.0)).sprint(30, true)
	var units := _runner(flight)
	for i: int in 80: # until the exchange (the sword is in hand)
		fx.step(units, 1)
		if units[1].favor._exchange_tick >= 0:
			break
	check(units[1].favor._exchange_tick >= 0, "the exchange happened with the sword in hand")
	units[1].equipment.slot = Unit.WeaponSlot.BOW
	fx.step(units, 400)
	check_eq(_reasons(units[1]), [FLEE], "taking the bow out and running is still a flight")
	for unit: Unit in units:
		unit.free()
	return true


func test_what_is_not_a_flight() -> bool:
	_new_game()
	# Holding the guard and standing: not a flight.
	var stand := _runner(ScriptedController.new().block(0, true))
	fx.step(stand, 400)
	check(stand[1].favor.journal.is_empty(), "standing one's ground")
	# Running away without ever having been in the fight (no blow dealt or taken): not engaged.
	var unhurt := _runner(ScriptedController.new().look(30, 0.0).move(30, Vector2(0.0, 1.0)).sprint(30, true), Unit.WeaponSlot.SWORD, false)
	fx.step(unhurt, 400)
	check(unhurt[1].favor.journal.is_empty(), "walking away from a man who never fought it")
	# Running towards the opponent.
	var charge := _runner(ScriptedController.new().move(30, Vector2(0.0, 1.0)).sprint(30, true))
	fx.step(charge, 400)
	check(charge[1].favor.journal.is_empty(), "closing in is not fleeing")
	# A bow in the hands: stepping back to shoot is tactics.
	var archer := _runner(ScriptedController.new().look(30, 0.0).move(30, Vector2(0.0, 1.0)).sprint(30, true), Unit.WeaponSlot.BOW)
	fx.step(archer, 400)
	check(archer[1].favor.journal.is_empty(), "an archer that backs off")
	# A single dodge backwards is a step, not a flight.
	var dodge := _runner(ScriptedController.new().dodge(30, Vector2(0.0, -1.0)))
	fx.step(dodge, 400)
	check(dodge[1].favor.journal.is_empty(), "a dodge")
	# The opponent died: nobody is left to flee from.
	var won := _runner(ScriptedController.new().look(60, 0.0).move(60, Vector2(0.0, 1.0)).sprint(60, true))
	won[0].combat.kill()
	fx.step(won, 400)
	check(won[1].favor.journal.is_empty(), "running away from a corpse")
	for units: Array in [stand, unhurt, charge, archer, dodge, won]:
		for unit: Unit in units:
			unit.free()
	return true


func test_staying_away_from_every_fight_for_long_costs_favor_but_never_before_the_first() -> bool:
	_new_game()
	var origin := _origin()
	# A fighter that never fought, alone for five minutes: nothing to lose.
	var idle := _spawn(origin + Vector3(0.0, 0.0, 400.0), 0.0, 0)
	idle.favor.value = 50.0
	# A fighter that kills at tick ~15 and then stands about with nobody left.
	var duel := _pair(0, 1, ScriptedController.new().attack(2), 1.0)
	duel[0].favor.value = 50.0
	# The battle goes on elsewhere (two far fighters trading blows): there is a living enemy and a fight.
	var far_a := _spawn(origin + Vector3(0.0, 0.0, 700.0), 0.0, 0)
	var far_b := _spawn(origin + Vector3(0.0, 0.0, 698.0), PI, 1)
	var units: Array[Unit] = [idle, duel[0], duel[1], far_a, far_b]
	_step_noisy(units, far_a, far_b, 3000)
	check(duel[1].is_dead, "the enemy is dead")
	check_eq(_reasons(idle), [], "never in a fight: no loss")
	var kills := _reasons(duel[0]).count(KILL)
	check_eq(kills, 1, "one kill")
	var away: Array = duel[0].favor.journal.filter(func(entry: Array) -> bool: return entry[1] == AWAY)
	check_eq(away.size(), 1, "one loss for the 3000 ticks, 45 s after the fight")
	if not away.is_empty():
		check(away[0][0] >= 15 + rules.away_after_ticks and away[0][0] <= 15 + rules.away_after_ticks + rules.away_sample_ticks + 10,
				"at the first sample after 45 s (%d)" % away[0][0])
		_close(duel[0].favor.value, 50.0 + rules.kill + rules.away, "its cost")
	# And again one period later while it lasts.
	_step_noisy(units, far_a, far_b, rules.away_period_ticks)
	check_eq(_reasons(duel[0]).count(AWAY), 2, "charged again after `away_period_ticks`")
	for unit: Unit in units:
		unit.free()
	return true


func test_an_enemy_in_sight_counts_as_being_in_the_fight() -> bool:
	_new_game()
	var duel := _pair(0, 1, ScriptedController.new().attack(2), 1.0)
	duel[0].favor.value = 50.0
	var watcher := _spawn(duel[0].global_position + Vector3(20.0, 0.0, 0.0), PI, 1) # alive, 20 m away, a bystander
	var far_a := _spawn(duel[0].global_position + Vector3(0.0, 0.0, 700.0), 0.0, 0)
	var far_b := _spawn(duel[0].global_position + Vector3(0.0, 0.0, 698.0), PI, 1)
	var units: Array[Unit] = [duel[0], duel[1], watcher, far_a, far_b]
	_step_noisy(units, far_a, far_b, 4000)
	check_eq(_reasons(duel[0]).count(AWAY), 0, "an enemy within %.0f m: not away (4000 ticks)" % rules.away_radius)
	watcher.combat.kill()
	var killed_at := CombatResolver.tick
	_step_noisy(units, far_a, far_b, 3500)
	var away: Array = duel[0].favor.journal.filter(func(entry: Array) -> bool: return entry[1] == AWAY)
	check(not away.is_empty(), "once the enemy near is gone (a far one lives, the battle goes on) it is away after a while")
	if not away.is_empty():
		check(away[0][0] > killed_at, "and never before it was gone (%d after %d)" % [away[0][0], killed_at])
	for unit: Unit in units:
		unit.free()
	return true


func test_two_live_units_cannot_share_the_id_the_favor_tables_are_keyed_on() -> bool:
	_new_game()
	var origin := _origin()
	var first := fx.spawn(origin, 0.0, 9001, DummyController.new(), 0, _stats(1.0e6))
	var second := fx.spawn(origin + Vector3(0.0, 0.0, -5.0), 0.0, 9001, DummyController.new(), 1, _stats(1.0e6))
	check(first.setup_errors.is_empty(), "the first one is accepted")
	check(not second.setup_errors.is_empty(), "the second one with the same unit_id is reported (Unit._owners guards every live unit)")
	first.free()
	second.free()
	return true


func test_nobody_is_charged_when_the_last_enemy_dies_in_a_battle_that_is_still_on() -> bool:
	_new_game()
	for stray: Unit in UnitContacts.units().duplicate(): # units that other tests left alive would be enemies too
		if is_instance_valid(stray):
			stray.free()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var friend := _spawn(origin + Vector3(0.0, 0.0, 60.0), 0.0, 0)
	var enemy := _spawn(origin + Vector3(0.0, 0.0, 62.0), PI, 1)
	a.favor.value = 50.0
	_blow(a, enemy, CombatResolver.tick, 5.0) # a has fought
	var units: Array[Unit] = [a, friend, enemy]
	fx.step(units, 3000)
	_blow(friend, enemy, CombatResolver.tick, 5.0, true) # the last enemy falls: the battle is hot, and over
	fx.step(units, 600)
	check(enemy.is_dead, "the enemy is dead")
	check_eq(_reasons(a).count(AWAY), 0, "a battle with no living enemy left: nobody is away from it")
	for unit: Unit in units:
		unit.free()
	return true


func test_nobody_is_charged_for_staying_away_when_the_battle_is_over_or_quiet() -> bool:
	_new_game()
	# The only enemy dies: no living enemy, no fight to be away from, however long it lasts.
	var duel := _pair(0, 1, ScriptedController.new().attack(2), 1.0)
	duel[0].favor.value = 50.0
	var units: Array[Unit] = [duel[0], duel[1]]
	fx.step(units, 6000)
	check(duel[1].is_dead, "the enemy is dead")
	check_eq(_reasons(duel[0]).count(AWAY), 0, "the winner is not charged for the walk after the fight")
	# An enemy alive far away, but not one blow anywhere for longer than `battle_idle_ticks`: quiet, not away.
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -2.0), PI, 1)
	var far := _spawn(origin + Vector3(0.0, 0.0, 500.0), PI, 1)
	a.favor.value = 50.0
	_blow(a, b, CombatResolver.tick, 5.0)
	var pair: Array[Unit] = [a, b, far]
	fx.step(pair, 5000)
	check_eq(_reasons(a).count(AWAY), 0, "no blow anywhere for %d ticks: the march of two armies is not an absence" % rules.battle_idle_ticks)
	check_eq(CombatResolver.last_blow_tick >= 0, true, "the battle's last blow is known")
	for unit: Unit in units + pair:
		unit.free()
	return true


# --- Tiers ---------------------------------------------------------------------------------------------

func test_a_tier_fires_once_and_a_lost_tier_is_not_given_back() -> bool:
	_new_game()
	var unit := _spawn(_origin(), 0.0, 0)
	var own := _own_rules(unit)
	own.gain_window_cap = 0.0
	var reached: Array = []
	unit.favor_tier_reached.connect(func(tier: int, value: float) -> void: reached.append([tier, value]))
	var changes: Array = []
	unit.favor_changed.connect(func(value: float, delta: float, reason: int) -> void: changes.append([value, delta, reason]))
	var favor := unit.favor
	favor._apply(KILL, own.tier_thresholds[0] - 0.1, 1)
	check(reached.is_empty(), "just under the first threshold: no tier")
	check_eq(favor.tier, 0, "tier 0")
	favor._apply(KILL, 0.2, 2)
	check_eq(reached.size(), 1, "the first tier fires")
	check_eq(reached[0][0], 1, "it is tier 1")
	_close(reached[0][1], own.tier_thresholds[0] + 0.1, "with the Favor it was reached at")
	favor._apply(FLEE, -20.0, 3)
	check_eq(favor.tier, 1, "losing Favor takes no tier away")
	_close(favor.value, own.tier_thresholds[0] + 0.1 - 20.0, "the Favor is lower")
	favor._apply(KILL, 20.0, 4)
	check_eq(reached.size(), 1, "back over the first threshold: nothing fires again")
	favor._apply(KILL, own.tier_thresholds[1], 5)
	check_eq(reached.size(), 2, "the second tier fires")
	# A very large gain crosses all the tiers left, one signal each, in order.
	favor._apply(KILL, 10000.0, 6)
	check_eq(reached.size(), own.tier_thresholds.size(), "every tier reached once")
	for i: int in reached.size():
		check_eq(reached[i][0], i + 1, "in order (%d)" % (i + 1))
	favor._apply(FLEE, -1.0e6, 7)
	check_eq(favor.value, 0.0, "the Favor cannot go below zero")
	check_eq(favor.tier, own.tier_thresholds.size(), "and the tiers stay")
	favor._apply(KILL, 10000.0, 8)
	check_eq(reached.size(), own.tier_thresholds.size(), "climbing all the way again fires nothing")
	check_eq(favor.next_threshold(), -1.0, "no tier left to look for")
	# Only real changes are announced.
	check(changes.all(func(change: Array) -> bool: return change[1] != 0.0), "favor_changed carries only real changes")
	check_eq(changes[0][2], KILL, "with the reason")
	return true


func test_the_next_threshold_follows_the_tier() -> bool:
	_new_game()
	var unit := _spawn(_origin(), 0.0, 0)
	check_eq(unit.favor.next_threshold(), rules.tier_thresholds[0], "the first threshold at the start")
	unit.favor._apply(KILL, rules.tier_thresholds[0], 1)
	check_eq(unit.favor.next_threshold(), rules.tier_thresholds[1], "then the second")
	return true


# --- Limits against abuse ----------------------------------------------------------------------------------

func test_the_overall_cap_limits_a_window_and_a_new_window_starts_again() -> bool:
	_new_game()
	var origin := _origin()
	var killer := _spawn(origin, 0.0, 0)
	var own := _own_rules(killer)
	own.gain_window_cap = 25.0
	var victims: Array[Unit] = []
	for i: int in 6:
		victims.append(_spawn(origin + Vector3(0.0, 0.0, -50.0 - 5.0 * i), 0.0, 1))
	for i: int in 4:
		_blow(killer, victims[i], 100 + 10 * i, 5.0, true)
	_close(killer.favor.value, 25.0, "four kills inside the cap of 25")
	var capped: Array = killer.favor.journal.filter(func(entry: Array) -> bool: return entry[1] == KILL and entry[3] == 0.0)
	check(not capped.is_empty(), "the capped ones are in the journal with 0 applied")
	_blow(killer, victims[4], 100 + own.window_ticks, 5.0, true)
	_close(killer.favor.value, 35.0, "a window later the next kill pays again")
	return true


func test_head_shots_are_capped_per_window() -> bool:
	_new_game()
	var origin := _origin()
	var shooter := _spawn(origin, 0.0, 0)
	for i: int in 6:
		var target := _spawn(origin + Vector3(0.0, 0.0, -50.0 - 5.0 * i), 0.0, 1)
		_blow(shooter, target, 100 + 10 * i, 30.0, false, false, Unit.Zone.HEAD, true)
	_close(shooter.favor.value, rules.head_shot_window_cap, "six head shots at six men: no more than the cap")
	return true


func test_a_dead_fighter_earns_and_loses_nothing_but_a_simultaneous_blow_counts() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 1)
	var c := _spawn(origin + Vector3(0.0, 0.0, -50.0), 0.0, 1)
	_blow(b, a, 100, 5.0, true) # a is dead
	check_eq(_reasons(b).count(KILL), 1, "b killed a")
	# In the same round a also lands a lethal blow on c (its swing was already in the resolver queue).
	_blow(a, c, 100, 5.0, true)
	check_eq(_reasons(a).count(KILL), 1, "a blow of the same round still pays a dead fighter")
	_settle(a)
	check(not _reasons(a).has(LOW_HEALTH), "but a dead man had no health left to be proud of (it would depend on the order of the blows)")
	var entries := a.favor.journal.size()
	var d := _spawn(origin + Vector3(0.0, 0.0, -60.0), 0.0, 1)
	_blow(a, d, 101, 5.0, true)
	check_eq(a.favor.journal.size(), entries, "a later blow of the dead pays nothing")
	# A real simultaneous exchange: two fragile men strike each other in the same tick.
	var duel := _pair(0, 1, ScriptedController.new().attack(2), 1.0, ScriptedController.new().attack(2), 1.0)
	fx.step(duel, 80)
	check(duel[0].is_dead and duel[1].is_dead, "both died in the same round")
	_close(duel[0].favor.value, rules.kill, "the first one is paid for its kill")
	_close(duel[1].favor.value, rules.kill, "so is the second, the same")
	for unit: Unit in duel:
		unit.free()
	return true


func test_favor_signals_carry_the_value_the_delta_and_the_reason() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 1)
	var seen: Array = []
	a.favor_changed.connect(func(value: float, delta: float, reason: int) -> void: seen.append([value, delta, reason]))
	_blow(a, b, 100, 5.0, true)
	check_eq(seen.size(), 1, "one change")
	check_eq(seen[0], [rules.kill, rules.kill, KILL], "value, delta, reason")
	check_eq(UnitFavor.reason_name(KILL), "kill", "a readable reason")
	check(UnitFavor.describe(a.favor.journal[0]).contains("kill"), "and a readable journal line")
	return true


# --- Serialisation and repeatability ------------------------------------------------------------------------

func _busy_fighter() -> Array[Unit]:
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 1)
	var c := _spawn(origin + Vector3(3.0, 0.0, -2.0), 0.0, 1)
	for t: int in range(0, 700, 30):
		_blow(a, b, t, 10.0)
		_blow(b, a, t + 15, 10.0, false, t % 60 == 0)
	_blow(a, c, 900, 5.0, true)
	_blow(a, b, 910, 5.0, false, false, Unit.Zone.HEAD, true)
	return [a, b, c] as Array[Unit]


func test_the_state_round_trips_through_plain_data_and_bytes() -> bool:
	_new_game()
	var fighters := _busy_fighter()
	var a := fighters[0]
	check(a.favor.value > 0.0, "something happened (%.1f)" % a.favor.value)
	a.favor.dishonor = 2.0
	var data := a.favor.to_dict()
	var restored := bytes_to_var(var_to_bytes(data)) as Dictionary
	check_eq(restored, data, "the bytes give the same data back")
	check_eq(data["version"], UnitFavor.SERIAL_VERSION, "versioned")
	check(not (data["parries"] as Dictionary).is_empty() and not (data["engagements"] as Dictionary).is_empty(), "the test state has parries and engagements to carry")
	var origin := _origin()
	var copy := _spawn(origin, 0.0, 0)
	check(copy.favor.from_dict(restored), "accepted")
	check_eq(copy.favor._parries, a.favor._parries, "the parries came back (a riposte is still possible)")
	check_eq(copy.favor._kill_ticks, a.favor._kill_ticks, "and the kills (the cooldown on the same victim)")
	check_eq(copy.favor.to_dict()["value"], data["value"], "same Favor")
	check_eq(copy.favor.to_dict()["dishonor"], 2.0, "same dishonour")
	var again := copy.favor.to_dict()
	again["unit_id"] = data["unit_id"] # the ids belong to the unit
	check_eq(again, data, "every field, windows and records included")
	return true


func test_a_restored_state_goes_on_exactly_like_the_original() -> bool:
	_new_game()
	var fighters := _busy_fighter()
	var a := fighters[0]
	var b := fighters[1]
	var origin := _origin()
	var copy := _spawn(origin, 0.0, 0)
	check(copy.favor.from_dict(a.favor.to_dict()), "restored")
	_close(copy.favor.value, a.favor.value, "the same Favor at the start")
	var twin := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 1)
	var prey_a := _spawn(origin + Vector3(40.0, 0.0, 0.0), 0.0, 1)
	var prey_copy := _spawn(origin + Vector3(50.0, 0.0, 0.0), 0.0, 1)
	for t: int in range(1000, 1200, 30):
		_blow(a, b, t, 10.0)
		_blow(b, a, t + 15, 10.0)
		_blow(copy, twin, t, 10.0)
		_blow(twin, copy, t + 15, 10.0)
	_blow(a, prey_a, 1300, 5.0, true)
	_blow(copy, prey_copy, 1300, 5.0, true)
	check_eq(copy.favor.value, a.favor.value, "the same Favor after the same events")
	var fresh := copy.favor.journal.size()
	check(fresh >= 1, "the continuation earned something (%d entries)" % fresh)
	var tail := func(unit: Unit) -> Array:
		return unit.favor.journal.slice(unit.favor.journal.size() - fresh).map(func(e: Array) -> Array: return [e[0], e[1], e[2], e[3]])
	check_eq(tail.call(copy), tail.call(a), "and the same entries, tick for tick")
	check_eq(copy.favor.tier, a.favor.tier, "and the same tier")
	return true


func test_only_a_fight_with_an_enemy_resets_the_away_counter() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var ally := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 0)
	var enemy := _spawn(origin + Vector3(0.0, 0.0, 2.0), PI, 1)
	_blow(a, enemy, 100, 5.0)
	check_eq(a.favor._last_combat_tick, 100, "a blow on an enemy is a fight")
	_blow(a, ally, 2600, 5.0)
	check_eq(a.favor._last_combat_tick, 100, "a blow on an ally is not")
	_blow(ally, a, 2650, 5.0)
	check_eq(a.favor._last_combat_tick, 100, "nor is a blow received from an ally")
	a.projectile_loosed.emit(0, 1.0, Vector3.ZERO, Vector3.ZERO)
	check_eq(a.favor._last_combat_tick, 100, "nor an arrow shot into the air")
	_blow(a, ally, 2700, 5.0, false, false, Unit.Zone.TORSO, true)
	check_eq(a.favor._last_combat_tick, 100, "nor an arrow that hit an ally")
	_blow(a, enemy, 2800, 5.0, false, false, Unit.Zone.TORSO, true)
	check_eq(a.favor._last_combat_tick, 2800, "an arrow that hit an enemy is")
	for unit: Unit in [a, ally, enemy]:
		unit.free()
	return true


func test_the_state_survives_a_json_round_trip_with_string_keys() -> bool:
	_new_game()
	var fighters := _busy_fighter()
	var a := fighters[0]
	var data := a.favor.to_dict()
	var parsed: Variant = JSON.parse_string(JSON.stringify(data))
	check(parsed is Dictionary, "the JSON parses")
	var copy := _spawn(_origin(), 0.0, 0)
	check(copy.favor.from_dict(parsed as Dictionary), "accepted although every key is a string and every number a float")
	check_eq(copy.favor._parries, a.favor._parries, "the parries came back with integer keys")
	check_eq(copy.favor._kill_ticks, a.favor._kill_ticks, "and the kills")
	check_eq(copy.favor._cooldowns, a.favor._cooldowns, "and the cooldowns")
	check_eq(copy.favor._streak_ids, a.favor._streak_ids, "and the streak")
	var lopsided := data.duplicate(true)
	lopsided["streak_ids"] = [1, 2, 3]
	lopsided["streak_ticks"] = [10]
	var other := _spawn(_origin(), 0.0, 0)
	check(not other.favor.from_dict(lopsided), "a streak with more victims than ticks is refused")
	return true


func test_a_new_game_clears_every_table_that_depends_on_the_clock() -> bool:
	_new_game()
	var fighters := _busy_fighter()
	var a := fighters[0]
	var f: UnitFavor = a.favor
	var prey := _spawn(_origin() + Vector3(40.0, 0.0, 0.0), 0.0, 1)
	_blow(a, prey, 1300, 5.0, true)
	f._cooldowns[1] = 1300
	f._caps[UnitFavor.Group.ALL] = PackedFloat64Array([1300.0, 5.0])
	f._streak_ids = PackedInt32Array([5])
	f._streak_ticks = PackedInt32Array([1300])
	f._parries[9] = 1290
	check(not f._kill_ticks.is_empty() and not f._engagements.is_empty() and not f._parries.is_empty(), "something to clear")
	var kept := f.value
	CombatResolver.new_game()
	f.tick()
	check(f._kill_ticks.is_empty(), "kill cooldowns cleared")
	check(f._parries.is_empty(), "parries cleared")
	check(f._cooldowns.is_empty(), "cooldowns cleared")
	check(f._engagements.is_empty(), "engagements cleared")
	check(f._caps.is_empty(), "windows cleared")
	check(f._streak_ids.is_empty() and f._streak_ticks.is_empty(), "streak cleared")
	check_eq(f.value, kept, "the Favor itself is kept")
	return true


func test_a_blow_received_from_an_ally_opens_no_engagement() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var ally := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 0)
	_blow(ally, a, 1000, 10.0)
	check(a.favor._engagements.is_empty(), "no engagement with an ally")
	check_eq(a.favor._exchange_tick, -1, "and no melee exchange to watch for a flight")
	return true


func test_data_of_the_wrong_shape_or_version_is_refused() -> bool:
	_new_game()
	var unit := _spawn(_origin(), 0.0, 0)
	unit.favor.value = 12.0
	var good := unit.favor.to_dict()
	var wrong_version := good.duplicate(true)
	wrong_version["version"] = 99
	check(not unit.favor.from_dict(wrong_version), "an unknown version")
	var missing := good.duplicate(true)
	missing.erase("parries")
	check(not unit.favor.from_dict(missing), "a missing table")
	var bad_record := good.duplicate(true)
	(bad_record["engagements"] as Dictionary)[5] = [1.0, 2.0]
	check(not unit.favor.from_dict(bad_record), "an engagement record of the wrong size")
	check(not unit.favor.from_dict({}), "an empty dictionary")
	check_eq(unit.favor.value, 12.0, "nothing changed after the refusals")
	return true


## The same fight twice: two armies of two duel AIs on a flat floor. `reverse` creates and ticks them in the opposite order.
func _melee(reverse: bool) -> Array:
	_new_game()
	var origin := Vector3(-2900.0, 0.0, 400.0) # always the same place: the positions are part of the state
	var specs: Array = [
		[1, 0, Vector3(0.0, 0.0, 6.0), 0.0], [2, 0, Vector3(4.0, 0.0, 6.0), 0.0],
		[3, 1, Vector3(0.0, 0.0, -6.0), PI], [4, 1, Vector3(4.0, 0.0, -6.0), PI],
	]
	if reverse:
		specs.reverse()
	var units: Array[Unit] = []
	for spec: Array in specs:
		var controller := DuelAIController.new()
		controller.difficulty = load("res://game/data/ai/duel_ai_hard.tres") as DuelAIDifficulty
		controller.rng_seed = 700 + int(spec[0])
		var unit := fx.spawn(origin + (spec[2] as Vector3), float(spec[3]), int(spec[0]), controller, int(spec[1]), _stats(100.0))
		units.append(unit)
	var ordered: Array[Unit] = units.duplicate()
	ordered.sort_custom(func(a: Unit, b: Unit) -> bool: return a.unit_id < b.unit_id)
	fx.step(units, 3000)
	var out: Array = []
	for unit: Unit in ordered:
		var entry: Array = [unit.unit_id, unit.favor.to_dict(), unit.favor.journal.map(func(e: Array) -> Array: return [e[0], e[1], e[2], e[3]])]
		out.append(entry)
		unit.free()
	return out


func test_the_same_fight_gives_the_same_favor_tick_for_tick() -> bool:
	var first := _melee(false)
	var second := _melee(false)
	check_eq(first, second, "two runs of the same melee: the same Favor, journal and windows")
	var total := 0.0
	var entries := 0
	for unit_entry: Array in first:
		total += float(unit_entry[1]["value"])
		entries += (unit_entry[2] as Array).size()
	check(entries >= 2, "something was earned (%d entries, %.1f Favor)" % [entries, total])
	check_eq(_melee(true), first, "created and ticked in the opposite order")
	return true


# --- The overlay and the hooks ------------------------------------------------------------------------------

func test_the_overlay_shows_favor_tier_and_the_journal() -> bool:
	_new_game()
	var origin := _origin()
	var a := _spawn(origin, 0.0, 0)
	var b := _spawn(origin + Vector3(0.0, 0.0, -2.0), 0.0, 1)
	var overlay := DebugOverlay.new()
	check_eq(overlay.favor_lines().size(), 0, "nothing without a watched unit")
	overlay.watch_favor(a)
	_blow(a, b, 100, 5.0, true)
	var lines := overlay.favor_lines()
	check(lines.size() >= 2, "a summary and the journal")
	check(lines[0].contains("Favor 10.0") and lines[0].contains("tier 0/%d" % rules.tier_thresholds.size()), "total and tier: %s" % lines[0])
	check(lines[0].contains("next 25"), "and the next threshold: %s" % lines[0])
	check(lines[1].contains("kill") and lines[1].contains("+10.0"), "the gain with its reason: %s" % lines[1])
	overlay.free()
	return true
