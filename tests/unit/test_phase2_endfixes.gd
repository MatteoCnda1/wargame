extends TestSuite
## End-of-phase-2 corrections: the holes the mutation run of the review found (damage type, negative
## values, order of resolution, death facts), the contract (UnitCommand round trip, friendly fire flag,
## reproducible game start) and the doubts (weapon lost mid-swing, controller after a respawn, the
## camera never changing the simulation).

const LIGHT := Unit.AttackKind.LIGHT
const HEAVY := Unit.AttackKind.HEAVY
const TORSO := Unit.Zone.TORSO
const EPS := 0.001

var fx: Phase2Fixture
var rules: DamageRules
var sword: WeaponData
var profile: DeathProfile
var _spot: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.grey_shield = true # these tests look at the materials of the grey shield; the modelled ones are in test_phase2b_weapons_in_hand.gd
	await fx.setup(tree)
	# Several tests spawn two units with the same id on purpose (tie-breaks): the duplicate-id error is silent.
	Unit.report_setup_errors = false
	rules = load("res://game/data/combat/damage_rules.tres") as DamageRules
	sword = load("res://game/data/combat/arming_sword.tres") as WeaponData
	profile = load("res://game/data/visual/death_profile.tres") as DeathProfile


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_spot += 1
	return Vector3(-1500.0 + float(_spot) * 30.0, 0.0, 700.0)


func _stats(health: float) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


func _compute(weapon: WeaponData, armor: ArmorData = null, damage_rules: DamageRules = null) -> DamageResult:
	return DamageModel.compute(weapon, damage_rules if damage_rules != null else rules, armor, null, LIGHT, 0, TORSO, false)


func _armor(slash: float, blunt: float, pierce: float) -> ArmorData:
	var armor := ArmorData.new()
	armor.resist_slash = PackedFloat32Array([slash, slash, slash, slash])
	armor.resist_blunt = PackedFloat32Array([blunt, blunt, blunt, blunt])
	armor.resist_pierce = PackedFloat32Array([pierce, pierce, pierce, pierce])
	return armor


func _weapon(slash: float, blunt: float, pierce: float) -> WeaponData:
	var weapon := WeaponData.new()
	weapon.slash_damage = slash
	weapon.blunt_damage = blunt
	weapon.pierce_damage = pierce
	return weapon


# --- Damage model ----------------------------------------------------------------------------------

func test_a_mixed_weapon_hits_with_its_strongest_type() -> bool:
	# Not the last type that has damage, and not the one the armor lets through most.
	check_eq(_compute(_weapon(20.0, 0.0, 10.0)).damage_type, int(Unit.DamageType.SLASH), "slash 20 / pierce 10: slash")
	check_eq(_compute(_weapon(10.0, 0.0, 20.0)).damage_type, int(Unit.DamageType.PIERCE), "slash 10 / pierce 20: pierce")
	check_eq(_compute(_weapon(0.0, 30.0, 10.0)).damage_type, int(Unit.DamageType.BLUNT), "blunt 30 / pierce 10: blunt")
	check_eq(_compute(_weapon(15.0, 0.0, 15.0)).damage_type, int(Unit.DamageType.SLASH), "a tie goes to the first type")
	check_eq(_compute(_weapon(20.0, 0.0, 10.0), _armor(0.8, 0.0, 0.0)).damage_type, int(Unit.DamageType.SLASH), "armor does not change the dominant type of the weapon")
	return true


func test_each_type_is_reduced_by_its_own_resistance_and_added() -> bool:
	var mixed := _weapon(20.0, 0.0, 10.0)
	check(absf(_compute(mixed).damage - 30.0) < EPS, "no armor: 20 + 10")
	check(absf(_compute(mixed, _armor(0.5, 0.0, 0.0)).damage - 20.0) < EPS, "slash halved, pierce intact: 10 + 10")
	check(absf(_compute(mixed, _armor(0.0, 0.0, 0.5)).damage - 25.0) < EPS, "pierce halved, slash intact: 20 + 5")
	return true


func test_resistance_is_bounded_on_both_sides() -> bool:
	check(absf(_compute(sword, _armor(-0.5, 0.0, 0.0)).damage - 30.0) < EPS, "a negative resistance is no weakness: 30, not 45")
	var capped := rules.duplicate() as DamageRules
	capped.max_resistance = 0.5
	check(absf(_compute(sword, _armor(0.99, 0.0, 0.0), capped).damage - 15.0) < EPS, "a resistance of 0.99 under a cap of 0.5 removes half")
	check(absf(_compute(sword, _armor(0.99, 0.0, 0.0)).damage - 3.0) < EPS, "and under the shipped cap of 0.9 it removes 90 %")
	return true


func test_a_negative_multiplier_never_heals() -> bool:
	var weapon := _weapon(30.0, 0.0, 0.0)
	weapon.light_damage_mult = PackedFloat32Array([-2.0])
	check_eq(_compute(weapon).damage, 0.0, "a negative attack multiplier gives no damage, not negative damage")
	var odd_rules := rules.duplicate() as DamageRules
	odd_rules.zone_multipliers = PackedFloat32Array([-1.0, -1.0, -1.0, -1.0])
	check_eq(_compute(sword, null, odd_rules).damage, 0.0, "nor does a negative zone multiplier")
	return true


func test_health_lost_is_capped_and_a_dead_unit_is_not_hit_again() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 1100, null, 0, _stats(1000.0))
	var victim := fx.spawn(origin + Vector3(0.0, 0.0, -1.0), PI, 1101, null, 1, _stats(10.0))
	var received: Array[HitInfo] = []
	var deaths: Array[HitInfo] = []
	victim.hit_received.connect(func(info: HitInfo) -> void: received.append(info))
	victim.died.connect(func(info: HitInfo) -> void: deaths.append(info))
	var first := victim.combat.receive_hit(attacker, TORSO, victim.global_position + Vector3.UP, Vector3.BACK, LIGHT, 0, attacker.equipment.weapon)
	check(first != null and first.lethal, "the blow kills")
	check(absf(first.damage - 30.0) < EPS and absf(first.damage_applied - 10.0) < EPS, "damage 30, but only the 10 health left are lost (got %s / %s)" % [first.damage, first.damage_applied])
	check_eq(victim.health_value, 0.0, "health stops at zero")
	var second := victim.combat.receive_hit(attacker, TORSO, victim.global_position + Vector3.UP, Vector3.BACK, LIGHT, 0, attacker.equipment.weapon)
	check(second == null, "a dead unit takes no second blow")
	check_eq(received.size(), 1, "one hit_received")
	check_eq(deaths.size(), 1, "one death")
	attacker.free()
	victim.free()
	return true


# --- Order of resolution -------------------------------------------------------------------------

func _pending(attacker: Unit, target: Unit) -> CombatResolver.PendingHit:
	var hit := CombatResolver.PendingHit.new()
	hit.attacker = attacker
	hit.target = target
	hit.zone = TORSO
	hit.point = target.global_position + Vector3.UP
	hit.kind = LIGHT
	hit.weapon = attacker.equipment.weapon
	return hit


func _resolve_in_order(hits: Array[CombatResolver.PendingHit]) -> Array[Unit]:
	CombatResolver.reset()
	var landed: Array[Unit] = []
	var listened: Array[Unit] = []
	for hit: CombatResolver.PendingHit in hits:
		if not listened.has(hit.attacker):
			listened.append(hit.attacker)
			hit.attacker.hit_landed.connect(func(info: HitInfo) -> void: landed.append(info.target))
	for hit: CombatResolver.PendingHit in hits:
		CombatResolver.queue_hit(hit)
	CombatResolver.end_tick()
	return landed


func test_one_attacker_resolves_its_targets_in_unit_id_order() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 1200, null, 0, _stats(1.0e9))
	var targets: Array[Unit] = []
	for id: int in [1231, 1212, 1220]:
		targets.append(fx.spawn(origin + Vector3(float(targets.size() + 1) * 3.0, 0.0, 0.0), 0.0, id, null, 1, _stats(1.0e9)))
	var forward: Array[CombatResolver.PendingHit] = []
	for target: Unit in targets:
		forward.append(_pending(attacker, target))
	var backward: Array[CombatResolver.PendingHit] = []
	for index: int in range(targets.size() - 1, -1, -1):
		backward.append(_pending(attacker, targets[index]))
	var ids_a: Array = _resolve_in_order(forward).map(func(u: Unit) -> int: return u.unit_id)
	var ids_b: Array = _resolve_in_order(backward).map(func(u: Unit) -> int: return u.unit_id)
	check_eq(ids_a, [1212, 1220, 1231], "targets are hit by ascending unit id")
	check_eq(ids_b, [1212, 1220, 1231], "whatever the order they were queued in")
	attacker.free()
	for target: Unit in targets:
		target.free()
	return true


func test_attackers_resolve_by_unit_id_and_equal_ids_by_instance() -> bool:
	var origin := _origin()
	var late := fx.spawn(origin, 0.0, 1307, null, 0, _stats(1.0e9))
	var early := fx.spawn(origin + Vector3(3.0, 0.0, 0.0), 0.0, 1302, null, 0, _stats(1.0e9))
	var victim := fx.spawn(origin + Vector3(6.0, 0.0, 0.0), 0.0, 1399, null, 1, _stats(1.0e9))
	var order: Array[int] = []
	late.hit_landed.connect(func(_info: HitInfo) -> void: order.append(late.unit_id))
	early.hit_landed.connect(func(_info: HitInfo) -> void: order.append(early.unit_id))
	CombatResolver.reset()
	CombatResolver.queue_hit(_pending(late, victim))
	CombatResolver.queue_hit(_pending(early, victim))
	CombatResolver.end_tick()
	check_eq(order, [1302, 1307], "the lower attacker id resolves first")
	# Two targets with the same id (a setup error in the game, but the order must still be fixed): the
	# one created first resolves first.
	var twin_a := fx.spawn(origin + Vector3(9.0, 0.0, 0.0), 0.0, 1400, null, 1, _stats(1.0e9))
	var twin_b := fx.spawn(origin + Vector3(12.0, 0.0, 0.0), 0.0, 1400, null, 1, _stats(1.0e9))
	check(twin_a.get_instance_id() < twin_b.get_instance_id(), "the fixture created the twins in order")
	var landed := _resolve_in_order([_pending(early, twin_b), _pending(early, twin_a)])
	check(landed.size() == 2 and landed[0] == twin_a and landed[1] == twin_b, "equal ids: the older instance first")
	for unit: Unit in [late, early, victim, twin_a, twin_b]:
		unit.free()
	return true


func test_a_second_tick_before_end_tick_closes_the_previous_round() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 1500, null, 0, _stats(1.0e9))
	var victim := fx.spawn(origin + Vector3(3.0, 0.0, 0.0), 0.0, 1501, null, 1, _stats(1.0e9))
	var stepped: Array[Unit] = [attacker]
	CombatResolver.reset()
	var start := CombatResolver.tick
	attacker.simulate_tick()
	check_eq(CombatResolver.tick, start, "the first tick of a round does not close it")
	CombatResolver.queue_hit(_pending(attacker, victim))
	attacker.simulate_tick()
	check_eq(CombatResolver.tick, start + 1, "a unit that ticks again starts the next round: the previous one is closed")
	check_eq(CombatResolver.pending_count(), 0, "and what was queued is resolved, one round late")
	check(victim.health_value < 1.0e9, "the blow reached its target")
	attacker.simulate_tick()
	check_eq(CombatResolver.tick, start + 2, "every further tick closes one round")
	check(stepped.size() == 1, "(one unit stepped by hand)")
	attacker.free()
	victim.free()
	return true


# --- Death facts ---------------------------------------------------------------------------------

func test_the_heavy_threshold_is_either_the_kind_or_the_damage() -> bool:
	var limit := profile.heavy_damage
	check(not profile.is_heavy(limit - 0.1, LIGHT), "just under the damage threshold, a light blow is not heavy")
	check(profile.is_heavy(limit, LIGHT), "at the threshold it is")
	check(profile.is_heavy(limit * 3.0, LIGHT), "far over it too")
	check(profile.is_heavy(0.0, HEAVY), "a heavy attack is heavy whatever the damage")
	check(profile.is_heavy(limit * 3.0, HEAVY), "and with a lot of damage")
	check(not profile.is_heavy(0.0, LIGHT), "no damage, light: not heavy")
	return true


func _info(attacker: Unit, victim: Unit, tick: int) -> HitInfo:
	var info := HitInfo.new()
	info.tick = tick
	info.attacker = attacker
	info.target = victim
	info.zone = TORSO
	info.damage = 30.0
	info.attack_kind = LIGHT
	info.direction = (victim.global_position - attacker.global_position).normalized()
	return info


func test_the_death_seed_depends_on_the_tick_of_the_blow_and_the_unit() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 1600, null, 1, _stats(1000.0))
	var victim := fx.spawn(origin + Vector3(0.0, 0.0, -1.2), PI, 1601, null, 0, _stats(1000.0))
	var other := fx.spawn(origin + Vector3(8.0, 0.0, -1.2), PI, 1602, null, 0, _stats(1000.0))
	var visual := victim.visual as UnitVisual
	var seeds: Array[int] = []
	for tick: int in 12:
		seeds.append(visual._gather_death_facts(_info(attacker, victim, tick)).seed_value)
	var distinct: Dictionary = {}
	for value: int in seeds:
		distinct[value] = true
	check(distinct.size() >= 10, "twelve ticks give (almost) twelve different seeds (%d)" % distinct.size())
	check_eq(visual._gather_death_facts(_info(attacker, victim, 5)).seed_value, seeds[5], "the same tick gives the same seed")
	check((other.visual as UnitVisual)._gather_death_facts(_info(attacker, other, 5)).seed_value != seeds[5], "another unit, another seed")
	attacker.free()
	victim.free()
	other.free()
	return true


func test_the_sector_of_a_blow_follows_the_facing_not_the_model() -> bool:
	# The victim looks along its look_yaw; its body is left turned the other way on purpose.
	var origin := _origin()
	var victim := fx.spawn(origin, 0.0, 1700, null, 0, _stats(1000.0))
	var visual := victim.visual as UnitVisual
	var cases: Array = [
		[0.0, DeathRule.Sector.FRONT], [PI, DeathRule.Sector.BACK],
		[PI * 0.5, DeathRule.Sector.LEFT], [-PI * 0.5, DeathRule.Sector.RIGHT],
	]
	for yaw: float in [PI * 0.5, -PI * 0.5, 2.5]:
		victim.look_yaw = yaw
		# Where the unit looks: yaw 0 is -Z, positive turns to the left.
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		for case: Array in cases:
			var from_direction: Vector3 = forward.rotated(Vector3.UP, case[0])
			var attacker := fx.spawn(origin + from_direction * 1.2, 0.0, 1701, null, 1, _stats(1000.0))
			var facts := visual._gather_death_facts(_info(attacker, victim, 3))
			check_eq(facts.sector, case[1], "look yaw %.2f, blow from %.0f degrees to the left of the face: sector" % [yaw, rad_to_deg(case[0])])
			attacker.free()
	victim.free()
	return true


# --- Contract --------------------------------------------------------------------------------------

func test_a_command_survives_its_flat_form() -> bool:
	var cmd := UnitCommand.new()
	cmd.tick = 77
	cmd.unit_id = 12
	cmd.move = Vector2(0.25, -0.5)
	cmd.look_yaw = 1.5
	cmd.look_pitch = -0.25
	cmd.run = false
	cmd.sprint = true
	cmd.crouch = true
	cmd.jump = true
	cmd.attack_pressed = true
	cmd.attack_released = true
	cmd.block = true
	cmd.dodge = true
	cmd.dodge_direction = Vector2(-1.0, 0.0)
	var back := UnitCommand.from_array(cmd.to_array())
	check(back != null, "a valid array gives a command")
	check_eq(back.to_array(), cmd.to_array(), "round trip: every field comes back, in the same place")
	check_eq(UnitCommand.FIELD_COUNT, cmd.to_array().size(), "FIELD_COUNT is the size of the flat form")
	var through_json: Variant = JSON.parse_string(JSON.stringify(cmd.to_array()))
	var from_json := UnitCommand.from_array(through_json as Array)
	check(from_json != null and from_json.to_array() == cmd.to_array(), "and after a JSON round trip (floats written as integers)")
	var zero := UnitCommand.from_array(UnitCommand.new().to_array())
	check(zero != null and zero.run and not zero.sprint, "the default command round trips too")
	return true


func test_a_damaged_flat_command_is_refused() -> bool:
	var good := UnitCommand.new().to_array()
	check(UnitCommand.from_array([]) == null, "empty array")
	check(UnitCommand.from_array(good.slice(0, 15)) == null, "one field short")
	var long := good.duplicate()
	long.append(0)
	check(UnitCommand.from_array(long) == null, "one field too many")
	var wrong := good.duplicate()
	wrong[2] = "left"
	check(UnitCommand.from_array(wrong) == null, "a string where a float goes")
	wrong = good.duplicate()
	wrong[6] = 1
	check(UnitCommand.from_array(wrong) == null, "an integer where a bool goes")
	wrong = good.duplicate()
	wrong[0] = 1.5
	check(UnitCommand.from_array(wrong) == null, "a fractional number where the tick goes")
	for huge: float in [1.0e300, 1.0e19, 9.1e15, -1.0e300, INF, NAN]:
		wrong = good.duplicate()
		wrong[0] = huge
		check(UnitCommand.from_array(wrong) == null, "a tick of %s is not a number an int can hold" % huge)
		wrong = good.duplicate()
		wrong[1] = huge
		check(UnitCommand.from_array(wrong) == null, "nor is a unit id of %s" % huge)
	wrong = good.duplicate()
	wrong[0] = 9007199254740992.0
	var largest := UnitCommand.from_array(wrong)
	check(largest != null and largest.tick == 9007199254740992, "2^53, the last whole number a float counts exactly, is kept")
	var wild := good.duplicate()
	wild[2] = 40.0
	wild[3] = 30.0
	wild[5] = 99.0
	var cleaned := UnitCommand.from_array(wild)
	check(cleaned != null and cleaned.move.length() <= 1.0001 and absf(cleaned.look_pitch) <= PI * 0.5 + EPS, "huge values are clamped like any command")
	return true


func test_a_blow_between_units_of_one_army_is_flagged_friendly() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 1800, null, 3, _stats(1000.0))
	var ally := fx.spawn(origin + Vector3(3.0, 0.0, 0.0), 0.0, 1801, null, 3, _stats(1000.0))
	var enemy := fx.spawn(origin + Vector3(6.0, 0.0, 0.0), 0.0, 1802, null, 4, _stats(1000.0))
	var friendly := ally.combat.receive_hit(attacker, TORSO, ally.global_position, Vector3.BACK, LIGHT, 0, attacker.equipment.weapon)
	var hostile := enemy.combat.receive_hit(attacker, TORSO, enemy.global_position, Vector3.BACK, LIGHT, 0, attacker.equipment.weapon)
	check(friendly.friendly, "same army: friendly")
	check(not hostile.friendly, "another army: not friendly")
	check_eq(friendly.to_array()[11], true, "the flag travels in the flat form")
	check_eq(hostile.to_array()[11], false, "in both cases")
	var anonymous := enemy.combat.receive_hit(null, TORSO, enemy.global_position, Vector3.BACK, LIGHT, 0, attacker.equipment.weapon)
	check(anonymous == null or not anonymous.friendly, "a blow with no attacker is never friendly")
	for unit: Unit in [attacker, ally, enemy]:
		unit.free()
	return true


## A fixed duel played on hand-stepped units: returns what must repeat from one game to the next.
func _duel(toggle_cameras: bool) -> Dictionary:
	CombatResolver.new_game()
	var origin := _origin()
	var fighter := fx.spawn(origin, 0.0, 1900, ScriptedController.new().attack(2).attack(28).attack(54), 0, _stats(1.0e9))
	var opponent := fx.spawn(origin + Vector3(0.0, 0.0, -1.4), PI, 1901, ScriptedController.new(), 1, _stats(60.0))
	var units: Array[Unit] = [fighter, opponent]
	var hits: Array = []
	var states: Array = []
	fighter.hit_landed.connect(func(info: HitInfo) -> void: hits.append(info.to_array()))
	for i: int in 200:
		if toggle_cameras:
			# What V does to the local player's unit, at the worst moments: in the middle of every swing.
			(fighter.visual as UnitVisual).set_first_person((i / 5) % 2 == 0)
			(opponent.visual as UnitVisual).set_first_person((i / 7) % 2 == 1)
		fx.step(units)
		states.append([fighter.combat_state, opponent.combat_state, snappedf(opponent.health_value, 0.001), snappedf(opponent.stamina_value, 0.001), snappedf(fighter.stamina_value, 0.001)])
	var seed_value := 0
	if (opponent.visual as UnitVisual).death_facts() != null:
		seed_value = (opponent.visual as UnitVisual).death_facts().seed_value
	var result := {"hits": hits, "states": states, "seed": seed_value, "dead": opponent.is_dead, "tick": CombatResolver.tick}
	fighter.free()
	opponent.free()
	return result


func test_a_new_game_repeats_the_same_ticks_and_the_same_deaths() -> bool:
	var first := _duel(false)
	CombatResolver.end_tick() # the program keeps running between two games: the tick moves on...
	CombatResolver.end_tick()
	var second := _duel(false)
	check((first["hits"] as Array).size() >= 1, "the fixed duel lands blows (%d)" % (first["hits"] as Array).size())
	check_eq(first["dead"], true, "and kills the fragile opponent")
	check_eq(second["hits"], first["hits"], "...but new_game() brings the global tick back: the same hits, with the same HitInfo.tick")
	check_eq(second["seed"], first["seed"], "and the same death seed")
	check(int(first["seed"]) != 0, "(a seed that is not the empty one)")
	check_eq(second["states"], first["states"], "and the same states, tick by tick")
	CombatResolver.new_game()
	check_eq(CombatResolver.tick, 0, "new_game() starts at tick 0")
	check_eq(CombatResolver.pending_count(), 0, "with nothing pending")
	return true


func test_switching_the_camera_never_changes_the_simulation() -> bool:
	var plain := _duel(false)
	var toggled := _duel(true)
	check((toggled["hits"] as Array).size() >= 2, "(the duel does land blows: %d)" % (toggled["hits"] as Array).size())
	check_eq(toggled["hits"], plain["hits"], "the same blows land at the same ticks, with the camera switching every few ticks")
	check_eq(toggled["states"], plain["states"], "the same states, health and stamina on every tick")
	check_eq(toggled["seed"], plain["seed"], "the same death")
	return true


func test_the_first_person_arm_leaves_a_swing_before_the_swing_can_matter() -> bool:
	# The right arm of the first-person view blends back to the animation in blend_out_seconds; the
	# blade of a blow follows the animation. As long as this is shorter than the shortest windup the
	# arm is back in the animated pose before the blade starts to count.
	var view := load("res://game/data/visual/first_person_view.tres") as FirstPersonView
	var shortest_windup := 1000
	for ticks: int in sword.light_windup_ticks:
		shortest_windup = mini(shortest_windup, ticks)
	check(view.blend_out_seconds * 60.0 < float(shortest_windup), "blend_out %.2f s is shorter than the shortest windup (%d ticks)" % [view.blend_out_seconds, shortest_windup])
	return true


# --- Doubts ----------------------------------------------------------------------------------------

func test_a_unit_that_loses_its_weapon_mid_swing_drops_the_swing() -> bool:
	for target_state: int in [Unit.CombatState.WINDUP, Unit.CombatState.ACTIVE, Unit.CombatState.RECOVERY]:
		var origin := _origin()
		var fighter := fx.spawn(origin, 0.0, 2000, ScriptedController.new().attack(2), 0, _stats(1.0e9))
		var units: Array[Unit] = [fighter]
		var guard := 0
		while fighter.combat_state != target_state and guard < 120:
			fx.step(units)
			guard += 1
		check_eq(fighter.combat_state, target_state, "the swing reached state %d" % target_state)
		fighter.equipment.weapon = null
		fx.step(units, 3)
		check_eq(fighter.combat_state, Unit.CombatState.IDLE, "weapon gone during state %d: back to idle, no crash" % target_state)
		check_eq(fighter.combo_index, 0, "and the combo is forgotten")
		fighter.free()
	return true


func test_the_player_controller_follows_the_unit_after_a_respawn() -> bool:
	var origin := _origin()
	var controller := PlayerController.new()
	var unit := fx.spawn(origin, 0.5, 2100, controller, 0, _stats(1000.0))
	controller._yaw = 2.0
	controller._pitch = 0.7
	controller._attack_down = true
	unit.respawn(Transform3D(Basis(Vector3.UP, 1.0), origin))
	check(absf(controller._yaw - unit.look_yaw) < EPS and absf(unit.look_yaw - 1.0) < EPS, "the look yaw of the controller is the one the unit was put back with")
	check_eq(controller._pitch, 0.0, "the pitch is level again")
	check(not controller._attack_down, "a held attack button does not carry over")
	unit.free()
	return true


## A unit without a Visual node (a server has no use for one): it must tick, take a blow, die and come back.
func test_a_unit_without_a_visual_ticks_dies_and_respawns() -> bool:
	var origin := _origin()
	var scene := load("res://game/units/unit.tscn") as PackedScene
	var made: Array[Unit] = []
	for index: int in 2:
		var unit := scene.instantiate() as Unit
		var visual := unit.get_node("Visual")
		unit.remove_child(visual)
		visual.free()
		unit.unit_id = 2400 + index
		unit.army_id = index
		unit.auto_tick = false
		unit.stats = _stats(10.0)
		unit.position = origin + Vector3(0.0, 0.0, -1.0 * float(index))
		unit.rotation.y = PI * float(index)
		fx.root.add_child(unit)
		made.append(unit)
	var attacker := made[0]
	var victim := made[1]
	check(attacker.visual == null, "(the unit has no visual)")
	check_eq(attacker.setup_errors.size(), 0, "a unit with no Visual is valid: the simulation never reads one (TECH 5.10)")
	attacker.set_controller(ScriptedController.new().attack(2).attack(28).move(60, Vector2(0.0, 1.0)).attack(90))
	fx.step(made, 150) # swings, walks, with nothing to draw and no blade to trace
	check(attacker.sim_tick == 150 and attacker.combo_index >= 0, "150 ticks ran without a visual")
	check_eq(attacker.get_socket(&"head"), null, "no socket")
	check(attacker.weapon_trace_points().is_empty(), "no blade to trace")
	check_eq(attacker.seen().round_index, CombatResolver.tick - 1, "other units can still read it (snapshot)")
	# Nothing to draw and no skeleton, and the blade still hits: the baked blow sweeps the hit volumes (the 10 health point victim dies of it).
	check(victim.is_dead, "a blow of a unit with no visual kills a unit with no visual")
	fx.step(made, 120) # the corpse falls and settles
	check(victim.is_dead and victim.is_settled, "dead and settled without a visual")
	victim.respawn(Transform3D(Basis(Vector3.UP, 0.3), origin + Vector3(2.0, 0.0, 0.0)))
	check(not victim.is_dead and victim.health_value > 0.0, "and it comes back")
	fx.step(made, 30)
	check(victim.sim_tick > 120, "and ticks again")
	for unit: Unit in made:
		unit.free()
	return true


func test_a_new_game_makes_every_unit_unticked_again() -> bool:
	var origin := _origin()
	var unit := fx.spawn(origin, 0.0, 2500)
	var units: Array[Unit] = [unit]
	fx.step(units, 6)
	check_eq(unit.seen().round_index, CombatResolver.tick - 1, "it has ticked: the snapshot is the end of the last round")
	CombatResolver.new_game()
	unit.global_position = origin + Vector3(3.0, 0.0, 0.0) # moved between two games
	check_eq(unit.seen().position, unit.global_position, "after new_game() it is read live again, not from the old game's snapshot")
	check_eq(unit.seen().round_index, -1, "as it stood before the first round of the new game")
	fx.step(units, 1)
	unit.global_position = origin + Vector3(6.0, 0.0, 0.0)
	check_eq(unit.seen().position, origin + Vector3(3.0, 0.0, 0.0), "once it has ticked it is the published state that is read")
	unit.free()
	return true


func test_the_collision_layer_constant_is_the_one_of_the_unit_scenes() -> bool:
	for path: String in ["res://game/units/unit.tscn", "res://game/units/unit_greybox.tscn"]:
		var scene := load(path) as PackedScene
		var unit := scene.instantiate() as Unit
		check_eq(unit.collision_layer, Unit.COLLISION_LAYER, "%s: collision layer is Unit.COLLISION_LAYER" % path)
		unit.free()
	return true


# --- Scenery ---------------------------------------------------------------------------------------

## Two fighters 1.3 m apart, the first one swinging three times. `wall` is the box standing between
## them (its size and its offset along the line between them), or null. Returns the blows that landed.
func _swings_across(wall_size: Vector3, wall_offset: Vector3) -> int:
	var origin := _origin()
	var fighter := fx.spawn(origin, 0.0, 2200, ScriptedController.new().attack(2).attack(28).attack(54), 0, _stats(1.0e9))
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 2201, null, 1, _stats(1.0e9))
	var wall: StaticBody3D = null
	if wall_size != Vector3.ZERO:
		wall = StaticBody3D.new()
		wall.collision_layer = 1
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = wall_size
		shape.shape = box
		wall.add_child(shape)
		wall.position = origin + Vector3(0.0, wall_size.y * 0.5, -0.65) + wall_offset
		fx.root.add_child(wall)
		await tree.physics_frame
		await tree.physics_frame
	var landed: Array[HitInfo] = []
	fighter.hit_landed.connect(func(info: HitInfo) -> void: landed.append(info))
	var units: Array[Unit] = [fighter, target]
	fx.step(units, 100)
	fighter.free()
	target.free()
	if wall != null:
		wall.free()
	return landed.size()


func test_a_blade_does_not_cut_through_a_wall() -> bool:
	var open := await _swings_across(Vector3.ZERO, Vector3.ZERO)
	check(open >= 2, "with nothing between them the swings land (%d)" % open)
	var through_wall := await _swings_across(Vector3(4.0, 3.0, 0.2), Vector3.ZERO)
	check_eq(through_wall, 0, "with a 0.2 m wall between the two fighters, not one blow lands")
	var beside := await _swings_across(Vector3(0.2, 3.0, 0.2), Vector3(2.0, 0.0, 0.0))
	check(beside >= 2, "a pillar two metres to the side does not matter (%d)" % beside)
	return true


func _slab(top_centre: Vector3, tilt: float, size: Vector3, layer: int) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.basis = Basis(Vector3.RIGHT, tilt)
	body.position = top_centre
	fx.root.add_child(body)
	return body


## The first blow of a fighter against a target 1.3 m away, from where the ray of the scenery is cast.
func test_ground_that_grazes_the_impact_point_is_not_a_wall() -> bool:
	var origin := _origin()
	var fighter := fx.spawn(origin, 0.0, 2600, ScriptedController.new().attack(2), 0, _stats(1.0e9))
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 2601, null, 1, _stats(1.0e9))
	var landed: Array[HitInfo] = []
	fighter.hit_landed.connect(func(info: HitInfo) -> void: landed.append(info))
	var units: Array[Unit] = [fighter, target]
	fx.step(units, 60)
	check(not landed.is_empty(), "(the first blow lands)")
	var point: Vector3 = landed[0].point
	var space := fighter.get_world_3d().direct_space_state
	check(not MeleeSweep._scenery_between(fighter, point), "(nothing in the way)")
	# A target on a slope: the ground rises to its legs and its surface passes 1.5 cm over the impact point.
	var ramp := _slab(point, deg_to_rad(15.0), Vector3(2.0, 0.04, 2.0), 1)
	ramp.position = point + ramp.basis.y * (0.015 - 0.02)
	await tree.physics_frame
	await tree.physics_frame
	space = fighter.get_world_3d().direct_space_state
	check(not MeleeSweep._scenery_between(fighter, point), "ground 1.5 cm above the impact point does not stop a blow to the legs")
	ramp.position = point + ramp.basis.y * (0.12 - 0.02)
	await tree.physics_frame
	await tree.physics_frame
	space = fighter.get_world_3d().direct_space_state
	check(MeleeSweep._scenery_between(fighter, point), "but ground 12 cm above it does")
	ramp.free()
	fighter.free()
	target.free()
	return true


func test_equipment_lying_on_the_ground_never_stops_a_blow() -> bool:
	var origin := _origin()
	var profile_gear := load("res://game/data/visual/dropped_gear.tres") as DroppedGearProfile
	var fighter := fx.spawn(origin, 0.0, 2700, ScriptedController.new().attack(2).attack(28).attack(54), 0, _stats(1.0e9))
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 2701, null, 1, _stats(1.0e9))
	# A shield as tall as a wall, standing between them, frozen where it is (nothing falls in this test).
	var piece := DroppedGear.drop_shield(fx.root, Transform3D(Basis.IDENTITY, origin + Vector3(0.0, 1.5, -0.65)), Vector3.ZERO, Vector3.ZERO, profile_gear, Vector2(4.0, 3.0))
	piece.freeze = true
	await tree.physics_frame
	await tree.physics_frame
	check_eq(piece.collision_layer & rules.scenery_mask, 0, "the gear layer is not one the scenery ray looks at")
	var space := fighter.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(origin + Vector3(0.0, 1.5, 1.0), origin + Vector3(0.0, 1.5, -2.0), DroppedGear.LAYER_GEAR)
	check(not space.intersect_ray(query).is_empty(), "(the piece is really there: a ray on its own layer finds it)")
	var landed: Array[HitInfo] = []
	fighter.hit_landed.connect(func(info: HitInfo) -> void: landed.append(info))
	var units: Array[Unit] = [fighter, target]
	fx.step(units, 100)
	check(landed.size() >= 2, "blows land through a shield lying between the two (%d)" % landed.size())
	piece.free()
	fighter.free()
	target.free()
	return true


# --- First person guards -----------------------------------------------------------------------------

const VIEW_PATHS: Array[String] = [
	"res://game/data/visual/first_person_view.tres",
	"res://game/data/visual/first_person_view_high.tres",
]


func test_the_first_person_guards_spell_out_every_value() -> bool:
	# A .tres only stores what differs from the script's default: a changed default would silently move
	# the view. Both guards write all of their exported fields.
	var names: Array[String] = []
	for property: Dictionary in FirstPersonView.new().get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_STORAGE and not String(property["name"]).begins_with("resource_") and property["name"] != "script" \
				and (int(property["usage"]) & PROPERTY_USAGE_EDITOR):
			names.append(String(property["name"]))
	check_eq(names.size(), 16, "FirstPersonView has 16 exported fields")
	for path: String in VIEW_PATHS:
		var text := FileAccess.get_file_as_string(path)
		for field: String in names:
			check(text.contains("\n%s = " % field), "%s sets %s" % [path.get_file(), field])
	return true


func test_the_default_guard_looks_over_the_rim() -> bool:
	# Chosen by the developer on 13/12/2026: by default the raised shield keeps its rim under the eyes
	# (the opponent stays visible over it); the high guard, in front of the face, is the alternative.
	var shield := load("res://game/data/combat/round_shield.tres") as ShieldData
	var default_view := load(VIEW_PATHS[0]) as FirstPersonView
	var high := load(VIEW_PATHS[1]) as FirstPersonView
	check(UnitVisual.DEFAULT_VIEW == default_view, "the unit visual uses %s by default" % VIEW_PATHS[0].get_file())
	var default_top := default_view.shield_parry_position.y + shield.height * 0.5
	var high_top := high.shield_parry_position.y + shield.height * 0.5
	check(default_top < 0.0, "default guard: the rim stays under the eyes (%.2f m)" % default_top)
	check(high_top > 0.2, "high guard: the shield rises above the eye line (rim at %.2f m)" % high_top)
	check(default_view.shield_parry_position.z <= -0.4, "and the default shield is not closer than the high one")
	check_eq(FirstPersonView.new().shield_parry_position, default_view.shield_parry_position, "the script default matches the default guard")
	for field: String in ["shield_rest_position", "shield_rest_tilt_degrees", "sword_rest_position", "sword_parry_position", "parry_raise_seconds", "blend_out_seconds"]:
		check_eq(high.get(field), default_view.get(field), "the two guards differ only by the raised shield, not %s" % field)
	check(default_view.blend_out_seconds * 60.0 < 10.0, "the arm still hands back to the animation before the shortest windup")
	return true


func test_the_shield_of_the_first_person_view_is_drawn_over_the_world() -> bool:
	var origin := _origin()
	var mine := fx.spawn(origin, 0.0, 2300, null, 0, _stats(1000.0))
	var other := fx.spawn(origin + Vector3(4.0, 0.0, 0.0), 0.0, 2301, null, 0, _stats(1000.0))
	var surfaces := func(unit: Unit) -> Array[BaseMaterial3D]:
		var found: Array[BaseMaterial3D] = []
		for node: Node in (unit.visual as UnitVisual)._shield_node.find_children("*", "MeshInstance3D", true, false):
			var mesh_instance := node as MeshInstance3D
			found.append(mesh_instance.get_active_material(0) as BaseMaterial3D)
		return found
	var third: Array[BaseMaterial3D] = surfaces.call(mine)
	# The front (rim, face, boss) and the back (ShieldBack: planks, iron rim, straps, rivets, grip...).
	check(third.size() >= 3 + 8, "the shield has a front and a built back (%d surfaces)" % third.size())
	check(third.all(func(m: BaseMaterial3D) -> bool: return not m.no_depth_test), "third person: depth tested like everything")
	(mine.visual as UnitVisual).set_first_person(true)
	var first: Array[BaseMaterial3D] = surfaces.call(mine)
	check(first.all(func(m: BaseMaterial3D) -> bool: return m.no_depth_test), "first person: no depth test, the shield covers what is behind and in front of it")
	# The player sees the back of the shield: boss (furthest) first, then the face, the rim (nearest) last.
	var by_name: Dictionary = {}
	for node: Node in (mine.visual as UnitVisual)._shield_node.find_children("*", "MeshInstance3D", true, false):
		by_name[node.name] = (node as MeshInstance3D).get_active_material(0).render_priority
	check(by_name["Boss"] >= 100 and by_name["Face"] == by_name["Boss"] + 1 and by_name["Rim"] == by_name["Face"] + 1, "drawn late, furthest part first, the rim last (%s)" % [by_name])
	check(first.all(func(m: BaseMaterial3D) -> bool: return m.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER), "and it still fades if the lens ever gets that close")
	var others: Array[BaseMaterial3D] = surfaces.call(other)
	check(others.all(func(m: BaseMaterial3D) -> bool: return not m.no_depth_test), "another unit's shield is untouched")
	check(others.all(func(m: BaseMaterial3D) -> bool: return not first.has(m)), "and shares nothing with the overdrawn one")
	# Switching again and again does not pile anything up, and the way back restores the shared materials.
	for i: int in 4:
		(mine.visual as UnitVisual).set_first_person(true)
		(mine.visual as UnitVisual).set_first_person(false)
	var back: Array[BaseMaterial3D] = surfaces.call(mine)
	check(back.all(func(m: BaseMaterial3D) -> bool: return not m.no_depth_test), "back in third person: depth tested again")
	check_eq(back, third, "...with the very same shared materials as before")
	# Going back to first person finds the copies made the first time instead of duplicating again.
	(mine.visual as UnitVisual).set_first_person(true)
	var again: Array[BaseMaterial3D] = surfaces.call(mine)
	check_eq(again, first, "the overdrawn materials are made once per unit and found again")
	(mine.visual as UnitVisual).set_first_person(true)
	check_eq(surfaces.call(mine), first, "(and a second call in a row changes nothing)")
	var shield_tuning: UnitVisualTuning = (mine.visual as UnitVisual).tuning
	check(not shield_tuning.own_shield_unshaded and shield_tuning.own_shield_fill > 0.0, "the shield is lit, with a fill (no flat unshaded disc)")
	check(first.all(func(m: BaseMaterial3D) -> bool: return m.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED and m.emission_enabled), "lit but never dark: every part glows with its own colour, whichever way the sun and the player's shadow fall")
	check(first.all(func(m: BaseMaterial3D) -> bool: return is_equal_approx(m.emission_energy_multiplier, shield_tuning.own_shield_fill)), "by the amount the tuning gives")
	check(others.all(func(m: BaseMaterial3D) -> bool: return m.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED), "(another unit's shield is lit)")
	# The sword is drawn after the shield: the shield never hides the blade. The sword is a modelled one: three levels of detail whose surfaces are
	# ShaderMaterials; the overdrawn copy has a shader with `depth_test_disabled` and a draw order of its own (WeaponOverdraw).
	var last_shield: int = 0
	for priority: int in by_name.values():
		last_shield = maxi(last_shield, priority)
	var sword_surfaces: Array[ShaderMaterial] = []
	for node: Node in (mine.visual as UnitVisual)._sword.find_children("*", "MeshInstance3D", true, false):
		for surface: int in (node as MeshInstance3D).mesh.get_surface_count():
			sword_surfaces.append((node as MeshInstance3D).get_active_material(surface) as ShaderMaterial)
	check(sword_surfaces.size() >= 3 and not sword_surfaces.has(null), "(the sword has its three levels of detail, every surface a shader: %d)" % sword_surfaces.size())
	check(sword_surfaces.all(func(m: ShaderMaterial) -> bool: return m != null and m.shader.code.contains("depth_test_disabled") and m.render_priority > last_shield), "the sword is drawn over the world, after the whole shield")
	var priorities: Dictionary = {}
	for m: ShaderMaterial in sword_surfaces:
		priorities[m.render_priority] = true
	check_eq(priorities.size(), sword_surfaces.size(), "each surface of the sword has its own place in the order, even where two share a material")
	check(sword_surfaces.all(func(m: ShaderMaterial) -> bool: return ProximityFade.shader_fades(m) and float(m.get_shader_parameter(&"proximity_fade_max")) > 0.0), "and it still fades if the lens ever gets that close")
	(mine.visual as UnitVisual).set_first_person(false)
	var sword_back: Array[ShaderMaterial] = []
	for node: Node in (mine.visual as UnitVisual)._sword.find_children("*", "MeshInstance3D", true, false):
		for surface: int in (node as MeshInstance3D).mesh.get_surface_count():
			sword_back.append((node as MeshInstance3D).get_active_material(surface) as ShaderMaterial)
	check(sword_back.all(func(m: ShaderMaterial) -> bool: return m != null and not m.shader.code.contains("depth_test_disabled")), "third person: the sword is depth tested again")
	(mine.visual as UnitVisual).set_first_person(true)
	var tuning := (mine.visual as UnitVisual).tuning
	check(tuning.own_shield_overdraw, "the shipped tuning turns it on")
	mine.free()
	other.free()
	return true
