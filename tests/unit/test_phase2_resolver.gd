extends TestSuite
## Phase 2: end-of-tick hit resolution (simultaneous blows, order independence), and the smaller
## rules of the unit: global hit tick, controllers moving between units, corpses, airborne actions,
## turning during a swing, non-finite data.

const IDLE := Unit.CombatState.IDLE
const WINDUP := Unit.CombatState.WINDUP
const STAGGERED := Unit.CombatState.STAGGERED
const DODGING := Unit.CombatState.DODGING

var fx: Phase2Fixture
var _spot: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	# Several tests here keep two runs of the same duel alive at once, with the same unit ids on
	# purpose (the order must not depend on the scene tree): the duplicate-id error is silent.
	Unit.report_setup_errors = false


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_spot += 1
	return Vector3(1000.0 + float(_spot) * 25.0, 0.0, 0.0)


func _stats(health: float) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


## Two units face to face, both swinging at the same tick. `right_first` swaps the creation order
## (the scene tree order); `list_swapped` swaps the order in which the test ticks them.
## Returns what happened to each, tagged by role (L = unit id 100, R = unit id 101).
func _trade(right_first: bool, list_swapped: bool, health: float, heavy: bool, manual: bool = true) -> Dictionary:
	var origin := _origin()
	var script_l := ScriptedController.new().attack(2, 40 if heavy else 1)
	var script_r := ScriptedController.new().attack(2, 40 if heavy else 1)
	var left: Unit
	var right: Unit
	if right_first:
		right = fx.spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 101, script_r, 1, _stats(health), manual)
		left = fx.spawn(origin, 0.0, 100, script_l, 0, _stats(health), manual)
	else:
		left = fx.spawn(origin, 0.0, 100, script_l, 0, _stats(health), manual)
		right = fx.spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 101, script_r, 1, _stats(health), manual)
	var log: Array = []
	for pair: Array in [["L", left], ["R", right]]:
		var tag: String = pair[0]
		var unit: Unit = pair[1]
		unit.hit_received.connect(func(info: HitInfo) -> void: log.append([tag, "hit_received", info.attacker.unit_id, info.zone, snappedf(info.damage_applied, 0.001), info.lethal]))
		unit.hit_landed.connect(func(info: HitInfo) -> void: log.append([tag, "hit_landed", info.target.unit_id]))
		unit.died.connect(func(_info: HitInfo) -> void: log.append([tag, "died"]))
		unit.combat_state_changed.connect(func(state: int) -> void: log.append([tag, "state", unit.sim_tick, state]))
	var units: Array[Unit] = [left, right]
	if list_swapped:
		units = [right, left]
	if manual:
		fx.step(units, 90)
	else:
		await fx.run_ticks(90)
	var result := {"log": log, "left": left, "right": right}
	return result


## What must not depend on the order the units were created or ticked in: the resolution events in
## their global order, and the sequence of states of each unit. (The order in which two units
## announce their own state changes within one tick does follow the tick order: it is not a result.)
func _outcome(log: Array) -> Dictionary:
	var outcome := {"resolution": [], "L": [], "R": []}
	for entry: Array in log:
		if entry[1] == "state":
			(outcome[entry[0]] as Array).append(entry.slice(1))
		else:
			(outcome["resolution"] as Array).append(entry)
	return outcome


func test_a_simultaneous_exchange_is_symmetric() -> bool:
	# Fragile fighters: both land a deadly blow in the same tick, both die.
	var trade := await _trade(false, false, 10.0, false)
	var left: Unit = trade["left"]
	var right: Unit = trade["right"]
	check(left.is_dead and right.is_dead, "two simultaneous deadly blows kill both units (the first one created does not survive)")
	var deaths := (trade["log"] as Array).filter(func(entry: Array) -> bool: return entry[1] == "died")
	check_eq(deaths.size(), 2, "two deaths")
	left.free()
	right.free()
	# Sturdy fighters with heavy blows: both are staggered, both lose the same health.
	trade = await _trade(false, false, 1000.0, true)
	left = trade["left"]
	right = trade["right"]
	var staggered := (trade["log"] as Array).filter(func(entry: Array) -> bool: return entry[1] == "state" and entry[3] == STAGGERED)
	check_eq(staggered.size(), 2, "both heavy blows stagger their victim")
	check(is_equal_approx(left.health_value, right.health_value) and left.health_value < 1000.0, "and both lose the same health (%s and %s)" % [left.health_value, right.health_value])
	left.free()
	right.free()
	return true


func test_the_order_of_the_units_does_not_change_the_outcome() -> bool:
	for health: float in [10.0, 1000.0]:
		for heavy: bool in [false, true]:
			var reference := await _trade(false, false, health, heavy)
			var outcomes: Array = [_outcome(reference["log"])]
			var labels: Array[String] = ["reference"]
			var variants: Array = [[true, false], [false, true], [true, true]]
			var units_to_free: Array = [reference["left"], reference["right"]]
			for variant: Array in variants:
				var other := await _trade(variant[0], variant[1], health, heavy)
				outcomes.append(_outcome(other["log"]))
				labels.append("tree order %s, tick order %s" % ["R,L" if variant[0] else "L,R", "R,L" if variant[1] else "L,R"])
				units_to_free.append_array([other["left"], other["right"]])
			for i: int in range(1, outcomes.size()):
				check_eq(outcomes[i], outcomes[0], "health %s heavy %s, %s: same signals as the reference" % [health, heavy, labels[i]])
			check((outcomes[0]["resolution"] as Array).size() >= 4, "something happened (health %s heavy %s)" % [health, heavy])
			for unit: Unit in units_to_free:
				unit.free()
	return true


func test_the_scene_tree_order_does_not_decide_in_real_physics_frames() -> bool:
	var results: Array = []
	for right_first: bool in [false, true]:
		var trade := await _trade(right_first, false, 10.0, false, false)
		var left: Unit = trade["left"]
		var right: Unit = trade["right"]
		results.append([left.is_dead, right.is_dead, _outcome(trade["log"])])
		left.free()
		right.free()
	check(results[0][0] and results[0][1], "both units die whatever the creation order (tree order L,R)")
	check(results[1][0] and results[1][1], "both units die whatever the creation order (tree order R,L)")
	check_eq(results[1][2], results[0][2], "the same signals in the same order")
	return true


func _queue(attacker: Unit, target: Unit, zone: int = Unit.Zone.TORSO) -> void:
	var hit := CombatResolver.PendingHit.new()
	hit.attacker = attacker
	hit.target = target
	hit.zone = zone
	hit.direction = Vector3.FORWARD
	hit.kind = Unit.AttackKind.LIGHT
	hit.combo = 0
	hit.weapon = attacker.equipment.weapon
	CombatResolver.queue_hit(hit)


func test_blows_are_resolved_in_unit_id_order() -> bool:
	var origin := _origin()
	var ids: Array[int] = [9, 3, 5]
	var attackers: Array[Unit] = []
	for i: int in ids.size():
		attackers.append(fx.spawn(origin + Vector3(float(i) * 2.0, 0.0, 0.0), 0.0, ids[i], null, 0))
	var victim := fx.spawn(origin + Vector3(0.0, 0.0, -3.0), PI, 20, null, 1, _stats(60.0))
	var received: Array[int] = []
	victim.hit_received.connect(func(info: HitInfo) -> void: received.append(info.attacker.unit_id))
	# Queued in the "wrong" order on purpose; 30 damage each: the second one resolved is the lethal one.
	for attacker: Unit in attackers:
		_queue(attacker, victim)
	check_eq(CombatResolver.pending_count(), 3, "three blows wait for the end of the tick")
	check_eq(victim.health_value, 60.0, "nothing is applied before the end of the tick")
	CombatResolver.end_tick()
	check_eq(received, [3, 5], "resolved by attacker unit_id: 3 then 5, who kills; the blow of 9 finds a dead target")
	check(victim.is_dead, "dead")
	check_eq(CombatResolver.pending_count(), 0, "the queue is empty")
	for unit: Unit in attackers:
		unit.free()
	victim.free()
	return true


func test_hit_info_carries_the_global_tick_and_the_health_really_lost() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 30, null, 0)
	var victim := fx.spawn(origin + Vector3(0.0, 0.0, -3.0), PI, 31, null, 1, _stats(100.0))
	var units: Array[Unit] = [victim]
	fx.step(units, 11) # the victim has its own clock: 11 ticks old
	victim.health.value = 10.0
	var infos: Array[HitInfo] = []
	victim.hit_received.connect(func(info: HitInfo) -> void: infos.append(info))
	var round := CombatResolver.tick
	_queue(attacker, victim, Unit.Zone.HEAD)
	CombatResolver.end_tick()
	check_eq(infos.size(), 1, "one blow")
	if infos.size() == 1:
		check_eq(infos[0].tick, round, "HitInfo.tick is the global simulation tick of the blow")
		check(infos[0].tick != victim.sim_tick, "not the victim's own counter (%d)" % victim.sim_tick)
		check(absf(infos[0].damage - 60.0) < 0.001, "damage is what the model computed: 60 on the head")
		check(absf(infos[0].damage_applied - 10.0) < 0.001, "damage_applied is the 10 health points that were left")
		check(infos[0].lethal, "lethal")
	check_eq(CombatResolver.tick, round + 1, "the global tick moved on")
	attacker.free()
	victim.free()
	return true


func test_of_two_targets_sharing_a_unit_id_in_one_sweep_the_blow_hits_one_and_always_the_same() -> bool:
	# Two targets side by side, both in reach of the same blow and with the same unit_id: the blow stops at the first body it meets (docs/TECH.md 5.13), so one is
	# hit, never both, and the same one whatever the order in which they were created (the order of the candidates is by time, then place, never by id or by
	# the order of the list).
	var sides: Array[int] = []
	for flip: bool in [false, true]:
		var origin := _origin()
		var attacker := fx.spawn(origin, 0.0, 40, ScriptedController.new().attack(2, 40), 0, _stats(1000.0))
		var left_position := origin + Vector3(-0.2, 0.0, -0.9)
		var right_position := origin + Vector3(0.2, 0.0, -0.9)
		var first := fx.spawn(right_position if flip else left_position, PI, 777, null, 1, _stats(1000.0))
		var second := fx.spawn(left_position if flip else right_position, PI, 777, null, 1, _stats(1000.0))
		var left := second if flip else first
		var right := first if flip else second
		var units: Array[Unit] = [attacker, first, second]
		fx.step(units, 90)
		var hit_left := left.health_value < 1000.0
		var hit_right := right.health_value < 1000.0
		check(hit_left != hit_right, "one of the two is hit, not both and not none (left %s, right %s)" % [hit_left, hit_right])
		sides.append(0 if hit_left else 1)
		for unit: Unit in units:
			unit.free()
	check_eq(sides[0], sides[1], "the same side is hit whichever of the two was created first")
	return true


func test_a_controller_follows_the_unit_it_was_given_to() -> bool:
	var origin := _origin()
	var first := fx.spawn(origin, 0.0, 50, null, 0)
	var second := fx.spawn(origin + Vector3(10.0, 0.0, 0.0), 0.0, 51, null, 0)
	var controller := ScriptedController.new().move(0, Vector2(0.0, 1.0))
	first.set_controller(controller)
	var changes: Array = []
	first.controller_changed.connect(func(new_controller: UnitController) -> void: changes.append(new_controller))
	var returned := second.set_controller(controller)
	check(returned == null, "the second unit had no controller")
	check(first.controller == null, "the first unit lost the controller it had given away")
	check_eq(changes, [null], "and was told (controller_changed(null))")
	check(second.controller == controller and controller.get_parent() == second, "the controller is now in the second unit")
	check(controller.attached_unit == second, "it knows its unit")
	var units: Array[Unit] = [first, second]
	fx.step(units, 20)
	check(first.last_command.move == Vector2.ZERO, "the first unit stands still")
	check(second.last_command.move == Vector2(0.0, 1.0), "the second walks")
	first.free()
	second.free()
	return true


func test_a_corpse_stops_simulating_and_stops_emitting() -> bool:
	var origin := _origin()
	var body := fx.spawn(origin, 0.0, 60, ScriptedController.new(), 0, null, false)
	await fx.run_ticks(3)
	var stamina_signals: Array[int] = [0]
	body.stamina_changed.connect(func(_value: float, _max: float) -> void: stamina_signals[0] += 1)
	body.combat.kill()
	body.stamina.value = 10.0
	await fx.run_ticks(5)
	check_eq(body.stamina_value, 10.0, "a dead unit's stamina does not regenerate")
	check(body.is_physics_processing(), "the body is still being simulated while it falls")
	await fx.run_ticks(120)
	check(body.is_settled, "after the settle time the corpse is settled")
	check(not body.is_physics_processing(), "and it no longer runs every tick")
	check_eq(stamina_signals[0], 0, "no stamina_changed after death")
	body.respawn(Transform3D(Basis.IDENTITY, origin))
	check(body.is_physics_processing() and not body.is_settled, "respawn wakes the unit up")
	await fx.run_ticks(3)
	check(not body.is_dead and body.sim_tick > 0, "and it lives again")
	body.free()
	return true


func test_attack_and_dodge_wait_for_the_ground() -> bool:
	var patient := _stats(100.0)
	patient.input_buffer_ticks = 100
	var in_air := _stats(100.0)
	in_air.attack_in_air = true
	in_air.dodge_in_air = true
	var origin := _origin()
	var strict_attacker := fx.spawn(origin, 0.0, 70, ScriptedController.new().jump(2).attack(8), 0)
	var patient_attacker := fx.spawn(origin + Vector3(5.0, 0.0, 0.0), 0.0, 71, ScriptedController.new().jump(2).attack(8), 0, patient)
	var free_attacker := fx.spawn(origin + Vector3(10.0, 0.0, 0.0), 0.0, 72, ScriptedController.new().jump(2).attack(8), 0, in_air)
	var patient_dodger := fx.spawn(origin + Vector3(15.0, 0.0, 0.0), 0.0, 73, ScriptedController.new().jump(2).dodge(8, Vector2(1.0, 0.0)), 0, patient)
	var free_dodger := fx.spawn(origin + Vector3(20.0, 0.0, 0.0), 0.0, 74, ScriptedController.new().jump(2).dodge(8, Vector2(1.0, 0.0)), 0, in_air)
	var units: Array[Unit] = [strict_attacker, patient_attacker, free_attacker, patient_dodger, free_dodger]
	var first_action: Dictionary = {}
	var airborne_at_start: Dictionary = {}
	for i: int in 100:
		fx.step(units)
		for unit: Unit in units:
			if unit.combat_state != IDLE and not first_action.has(unit):
				first_action[unit] = i
				airborne_at_start[unit] = unit.is_airborne
	check(not first_action.has(strict_attacker), "a press made in the air is lost when the buffer is short")
	check(first_action.has(patient_attacker) and not airborne_at_start[patient_attacker], "a buffered press starts on the ground, after the landing")
	check(first_action.get(patient_attacker, 0) > 30, "which is well after the jump (tick %s)" % first_action.get(patient_attacker, -1))
	check(first_action.has(free_attacker) and first_action[free_attacker] < 15, "attacking in the air is a rule of the stats (tick %s)" % first_action.get(free_attacker, -1))
	check(first_action.has(patient_dodger) and first_action[patient_dodger] > 30, "a buffered dodge waits for the ground")
	check(first_action.has(free_dodger) and first_action[free_dodger] < 15, "dodging in the air is a rule of the stats")
	for unit: Unit in units:
		unit.free()
	return true


func test_turning_is_limited_during_a_swing() -> bool:
	var origin := _origin()
	var free_turner := fx.spawn(origin, 0.0, 80, ScriptedController.new().look(2, PI), 0)
	var swinger := fx.spawn(origin + Vector3(10.0, 0.0, 0.0), 0.0, 81, ScriptedController.new().attack(2).look(5, PI), 0)
	var behind := fx.spawn(origin + Vector3(10.0, 0.0, 1.0), 0.0, 82, null, 1, _stats(1000.0)) # right behind the swinger
	var units: Array[Unit] = [free_turner, swinger, behind]
	var worst_windup := 0.0
	var worst_active := 0.0
	var previous := swinger.look_yaw
	for i: int in 30:
		var state_before := swinger.combat_state # the rule applies to the state the tick starts in
		fx.step(units)
		var turned := absf(angle_difference(previous, swinger.look_yaw))
		previous = swinger.look_yaw
		if state_before == WINDUP:
			worst_windup = maxf(worst_windup, turned)
		elif state_before == Unit.CombatState.ACTIVE:
			worst_active = maxf(worst_active, turned)
		if i == 4:
			check(absf(angle_difference(free_turner.look_yaw, PI)) < 0.0001, "an idle unit turns as fast as the mouse")
	check(worst_windup > 0.05 and worst_windup <= deg_to_rad(swinger.stats.windup_turn_rate_deg) / 60.0 + 0.0001, "windup: at most %s degrees per tick (got %s)" % [swinger.stats.windup_turn_rate_deg / 60.0, rad_to_deg(worst_windup)])
	check(worst_active > 0.01 and worst_active <= deg_to_rad(swinger.stats.active_turn_rate_deg) / 60.0 + 0.0001, "active: at most %s degrees per tick (got %s)" % [swinger.stats.active_turn_rate_deg / 60.0, rad_to_deg(worst_active)])
	check_eq(behind.health_value, 1000.0, "a half turn ordered during the swing does not sweep the unit standing behind")
	for unit: Unit in units:
		unit.free()
	return true


func test_non_finite_balance_data_cannot_reach_the_health_bar() -> bool:
	var sword := (load("res://game/data/combat/arming_sword.tres") as WeaponData).duplicate() as WeaponData
	var shield := (load("res://game/data/combat/round_shield.tres") as ShieldData).duplicate() as ShieldData
	var armor := (load("res://game/data/combat/mail.tres") as ArmorData).duplicate() as ArmorData
	var rules := (load("res://game/data/combat/damage_rules.tres") as DamageRules).duplicate() as DamageRules
	sword.slash_damage = NAN
	var result := DamageModel.compute(sword, rules, armor, shield, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO, true)
	check_eq(result.damage, 0.0, "a NaN weapon damage gives no damage")
	sword.slash_damage = 30.0
	sword.heavy_damage_mult = INF
	result = DamageModel.compute(sword, rules, armor, shield, Unit.AttackKind.HEAVY, 0, Unit.Zone.TORSO, false)
	check(is_finite(result.damage) and result.damage >= 0.0, "an infinite multiplier stays finite and positive (got %s)" % result.damage)
	sword.heavy_damage_mult = 2.2
	sword.slash_damage = -50.0
	result = DamageModel.compute(sword, rules, armor, null, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO, false)
	check_eq(result.damage, 0.0, "a negative damage is no damage (it would heal)")
	sword.slash_damage = 30.0
	shield.damage_reduction = NAN
	result = DamageModel.compute(sword, rules, null, shield, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO, true)
	check(is_finite(result.damage) and result.damage >= 0.0, "a NaN shield reduction stays finite")
	shield.damage_reduction = 3.0
	result = DamageModel.compute(sword, rules, null, shield, Unit.AttackKind.LIGHT, 0, Unit.Zone.TORSO, true)
	check_eq(result.damage, 0.0, "a reduction above 1 cannot make damage negative")
	armor.resist_slash = PackedFloat32Array([NAN, 5.0, -3.0, 0.2])
	rules.max_resistance = NAN
	for zone: int in 4:
		result = DamageModel.compute(sword, rules, armor, null, Unit.AttackKind.LIGHT, 0, zone, false)
		check(is_finite(result.damage) and result.damage >= 0.0, "garbage resistances (zone %d) give a finite, non-negative damage (%s)" % [zone, result.damage])

	var unit := fx.spawn(_origin(), 0.0, 90, null, 0)
	var before := unit.health_value
	for bad: float in [NAN, INF, -INF, -25.0, 0.0]:
		check_eq(unit.health.apply_damage(bad), 0.0, "apply_damage(%s) does nothing" % bad)
		unit.health.heal(bad)
		unit.stamina.consume(bad)
	check_eq(unit.health_value, before, "health unchanged by non-finite values")
	check_eq(unit.stamina_value, 100.0, "stamina unchanged by non-finite values")
	var emitted: Array[int] = [0]
	unit.health_changed.connect(func(_v: float, _m: float) -> void: emitted[0] += 1)
	unit.health.apply_damage(NAN)
	check_eq(emitted[0], 0, "and no signal")
	unit.free()
	return true


func test_a_voluntary_jump_counts_as_airborne_at_once() -> bool:
	# The attack pressed on the tick right after the jump must wait for the ground, even with the
	# one tick of grace given to a unit that merely loses the floor.
	var origin := _origin()
	var jumper := fx.spawn(origin, 0.0, 600, ScriptedController.new().jump(2).attack(3), 0)
	var walker := fx.spawn(origin + Vector3(5.0, 0.0, 0.0), 0.0, 601, ScriptedController.new().attack(3), 0)
	var units: Array[Unit] = [jumper, walker]
	var jumps: Array[int] = []
	jumper.jumped.connect(func() -> void: jumps.append(jumper.sim_tick))
	fx.step(units, 4)
	check_eq(jumps.size(), 1, "the unit jumped")
	check(jumper.is_airborne, "airborne on the tick after take-off")
	check_eq(jumper.combat_state, IDLE, "the attack pressed one tick after the jump does not start")
	check(walker.combat_state != IDLE, "the same press on the ground does")
	# A unit that only loses the floor for one tick keeps the grace.
	var bumped := fx.spawn(origin + Vector3(10.0, 0.0, 0.0), 0.0, 602, null, 0)
	var more: Array[Unit] = [bumped]
	fx.step(more, 3)
	bumped.locomotion._air_ticks = 1
	check(not bumped.is_airborne, "one tick without ground alone is not airborne")
	bumped.locomotion._air_ticks = 2
	check(bumped.is_airborne, "two are")
	# Landing ends it.
	for i: int in 120:
		fx.step(units)
	check(not jumper.is_airborne, "back on the floor, no longer airborne")
	for unit: Unit in [jumper, walker, bumped]:
		unit.free()
	return true


func test_two_live_units_cannot_share_an_id() -> bool:
	var origin := _origin()
	var first := fx.spawn(origin, 0.0, 610)
	var second := fx.spawn(origin + Vector3(3.0, 0.0, 0.0), 0.0, 610)
	var third := fx.spawn(origin + Vector3(6.0, 0.0, 0.0), 0.0, 611)
	check_eq(first.setup_errors.size(), 0, "the first unit with an id is fine")
	check(second.setup_errors.size() == 1 and second.setup_errors[0].contains("unit_id"), "a second live unit with the same id is reported (%s)" % [second.setup_errors])
	check_eq(third.setup_errors.size(), 0, "another id is fine")
	first.free()
	var again := fx.spawn(origin, 0.0, 610)
	check_eq(again.setup_errors.size(), 0, "the id is free again once its unit is gone")
	for unit: Unit in [second, third, again]:
		unit.free()
	return true


func test_a_blow_on_a_freed_unit_does_not_disturb_the_others() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 620, null, 0)
	var victim := fx.spawn(origin + Vector3(0.0, 0.0, -1.0), PI, 621, null, 1, _stats(100.0))
	var gone := fx.spawn(origin + Vector3(8.0, 0.0, 0.0), 0.0, 622, null, 1, _stats(100.0))
	var units: Array[Unit] = [attacker, victim]
	fx.step(units, 2)
	var weapon: WeaponData = attacker.equipment.weapon
	for target: Unit in [gone, victim, gone]:
		var hit := CombatResolver.PendingHit.new()
		hit.attacker = attacker
		hit.target = target
		hit.zone = Unit.Zone.TORSO
		hit.weapon = weapon
		CombatResolver.queue_hit(hit)
	gone.free()
	CombatResolver.end_tick()
	check(victim.health_value < 100.0, "the blow on the live unit is applied")
	check_eq(CombatResolver.pending_count(), 0, "the queue is empty")
	attacker.free()
	victim.free()
	return true
