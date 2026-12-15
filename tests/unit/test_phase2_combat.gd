extends TestSuite
## Phase 2: the combat state machine, blocking, staggering, dodging and death.
## Units are ticked by hand (Phase2Fixture.step), so every duration is checked to the tick.

const IDLE := Unit.CombatState.IDLE
const WINDUP := Unit.CombatState.WINDUP
const ACTIVE := Unit.CombatState.ACTIVE
const RECOVERY := Unit.CombatState.RECOVERY
const BLOCKING := Unit.CombatState.BLOCKING
const BLOCK_IMPACT := Unit.CombatState.BLOCK_IMPACT
const DODGING := Unit.CombatState.DODGING
const STAGGERED := Unit.CombatState.STAGGERED
const DEAD := Unit.CombatState.DEAD

var fx: Phase2Fixture
var _lane: int = 0
var _attackers_made: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true # these tests measure the greybox geometry; the mannequin has its own tests in test_phase2_visual
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()


## A fresh lane (far from the others) so tests never see each other's units.
func _next_origin() -> Vector3:
	_lane += 1
	return Vector3(float(_lane) * 30.0, 0.0, 0.0)


## One unit alone, driven by `script`.
func _solo(script: ScriptedController, stats: UnitStats = null) -> Unit:
	return fx.spawn(_next_origin(), 0.0, 100 + _lane, script, 0, stats)


## An attacker at the origin of a fresh lane and a target `distance` metres in front of it, facing it.
func _pair(attacker_script: ScriptedController, target_script: UnitController, distance: float = 1.0, target_stats: UnitStats = null) -> Array[Unit]:
	var origin := _next_origin()
	var attacker := fx.spawn(origin, 0.0, 200 + _lane * 2, attacker_script, 0)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 201 + _lane * 2, target_script, 1, target_stats)
	var units: Array[Unit] = [attacker, target]
	return units


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		unit.free()


func test_light_attack_timings_are_exact() -> bool:
	var unit := _solo(ScriptedController.new().attack(5))
	var started: Array = []
	var changes: Array = []
	unit.attack_started.connect(func(kind: int, combo: int) -> void: started.append([kind, combo]))
	unit.combat_state_changed.connect(func(state: int) -> void: changes.append(state))
	var units: Array[Unit] = [unit]
	var progress: Array[float] = []
	var states: Array[int] = []
	for i: int in 60:
		fx.step(units)
		states.append(unit.combat_state)
		progress.append(unit.state_progress)
	check_eq(Phase2Fixture.runs(states), [[IDLE, 5], [WINDUP, 10], [ACTIVE, 6], [RECOVERY, 16], [IDLE, 23]], "light attack 1: 5 idle, 10 windup, 6 active, 16 recovery")
	check_eq(started, [[Unit.AttackKind.LIGHT, 0]], "attack_started emitted once")
	check_eq(changes, [WINDUP, ACTIVE, RECOVERY, IDLE], "combat_state_changed sequence")
	check(absf(progress[5] - 0.1) < 0.0001, "windup progress starts at 1/10")
	check(absf(progress[14] - 1.0) < 0.0001, "windup progress ends at 1.0")
	check(absf(progress[20] - 1.0) < 0.0001, "active progress ends at 1.0 on the last active tick")
	check(absf(progress[36] - 1.0) < 0.0001, "recovery progress ends at 1.0")
	check_eq(progress[40], 0.0, "idle progress is 0")
	_free(units)
	return true


func test_three_hit_chain_then_reset() -> bool:
	var script := ScriptedController.new().attack(5).attack(30).attack(55).attack(104)
	var unit := _solo(script)
	var started: Array = []
	unit.attack_started.connect(func(kind: int, combo: int) -> void: started.append([kind, combo]))
	var units: Array[Unit] = [unit]
	var states := fx.record_states(units, unit, 150)
	var expected: Array = [
		[IDLE, 5],
		[WINDUP, 10], [ACTIVE, 6], [RECOVERY, 9],   # light 1, cut short by the press at tick 30
		[WINDUP, 10], [ACTIVE, 6], [RECOVERY, 9],   # light 2
		[WINDUP, 14], [ACTIVE, 7], [RECOVERY, 34],  # finisher, long recovery
		[WINDUP, 10],                                # press buffered during the recovery: a new chain, light 1 again
	]
	var runs := Phase2Fixture.runs(states)
	check_eq(runs.slice(0, expected.size()), expected, "3-hit chain state runs")
	check_eq(started.slice(0, 4), [[Unit.AttackKind.LIGHT, 0], [Unit.AttackKind.LIGHT, 1], [Unit.AttackKind.LIGHT, 2], [Unit.AttackKind.LIGHT, 0]], "combo indices 0, 1, 2 then back to 0")
	_free(units)
	return true


func test_combo_window_expires_after_recovery() -> bool:
	# Light 1 recovery ends at tick 36; the window stays open 12 more ticks.
	var inside := _solo(ScriptedController.new().attack(5).attack(47))
	var outside := _solo(ScriptedController.new().attack(5).attack(50))
	var inside_started: Array = []
	var outside_started: Array = []
	inside.attack_started.connect(func(_kind: int, combo: int) -> void: inside_started.append(combo))
	outside.attack_started.connect(func(_kind: int, combo: int) -> void: outside_started.append(combo))
	var units: Array[Unit] = [inside, outside]
	fx.step(units, 80)
	check_eq(inside_started, [0, 1], "a press inside the window continues the chain")
	check_eq(outside_started, [0, 0], "a press after the window starts a new chain")
	_free(units)
	return true


func test_input_buffer_and_early_presses() -> bool:
	var strict_stats := UnitStats.new()
	strict_stats.input_buffer_ticks = 0
	# Light 1 recovery runs from tick 21; the chain window opens at its 4th tick (25).
	var early := _solo(ScriptedController.new().attack(5).attack(22), strict_stats)
	var in_window := _solo(ScriptedController.new().attack(5).attack(26), strict_stats)
	var buffered := _solo(ScriptedController.new().attack(5).attack(22))
	var early_started: Array = []
	var window_started: Array = []
	var buffered_states: Array[int] = []
	early.attack_started.connect(func(_kind: int, combo: int) -> void: early_started.append(combo))
	in_window.attack_started.connect(func(_kind: int, combo: int) -> void: window_started.append(combo))
	var units: Array[Unit] = [early, in_window, buffered]
	for i: int in 60:
		fx.step(units)
		buffered_states.append(buffered.combat_state)
	check_eq(early_started, [0], "without a buffer a press before the chain window is lost")
	check_eq(window_started, [0, 1], "a press inside the window chains at once")
	# With the default 8-tick buffer the same early press waits for the window (tick 25).
	check_eq(buffered_states[24], RECOVERY, "buffered press: still recovering at tick 24")
	check_eq(buffered_states[25], WINDUP, "buffered press: next windup at tick 25, when the window opens")
	_free(units)
	return true


func test_heavy_attack_needs_a_long_hold() -> bool:
	var tap := _solo(ScriptedController.new().attack(5, 12))        # released after 12 ticks: light
	var charged := _solo(ScriptedController.new().attack(5, 40))   # released after 40 ticks: heavy
	var forgotten := _solo(ScriptedController.new().attack(5, 400)) # never released: auto-release
	var tap_kinds: Array = []
	var charged_kinds: Array = []
	var charged_upgrades: Array = []
	tap.attack_started.connect(func(kind: int, _combo: int) -> void: tap_kinds.append(kind))
	charged.attack_started.connect(func(kind: int, _combo: int) -> void: charged_kinds.append(kind))
	charged.attack_upgraded.connect(func(kind: int) -> void: charged_upgrades.append(kind))
	var units: Array[Unit] = [tap, charged, forgotten]
	var tap_states: Array[int] = []
	var charged_states: Array[int] = []
	var forgotten_states: Array[int] = []
	var charged_kind_at_active: Array = []
	for i: int in 200:
		fx.step(units)
		tap_states.append(tap.combat_state)
		charged_states.append(charged.combat_state)
		forgotten_states.append(forgotten.combat_state)
		if charged.combat_state == ACTIVE and charged_kind_at_active.is_empty():
			charged_kind_at_active.append(charged.attack_kind)
	# Tap: the light windup (10) is over at tick 15 but the button is held until tick 17.
	check_eq(Phase2Fixture.runs(tap_states).slice(0, 4), [[IDLE, 5], [WINDUP, 12], [ACTIVE, 6], [RECOVERY, 16]], "released before the threshold: a light attack that waits for the release")
	check_eq(tap_kinds, [Unit.AttackKind.LIGHT], "tap = light only")
	# Charged: held 18 ticks -> heavy, then 24 more ticks of charge; release came at tick 45.
	check_eq(Phase2Fixture.runs(charged_states).slice(0, 4), [[IDLE, 5], [WINDUP, 18 + 24], [ACTIVE, 9], [RECOVERY, 40]], "held past the threshold: heavy attack, 18 + 24 windup, 9 active, 40 recovery")
	check_eq(charged_kinds, [Unit.AttackKind.LIGHT], "attack_started is emitted once, at the press")
	check_eq(charged_upgrades, [Unit.AttackKind.HEAVY], "attack_upgraded(HEAVY) announces the upgrade")
	check_eq(charged_kind_at_active, [Unit.AttackKind.HEAVY], "the active swing is a heavy one")
	check_eq(Phase2Fixture.runs(forgotten_states).slice(0, 2), [[IDLE, 5], [WINDUP, 18 + 24 + 60]], "an attack held forever fires on its own after the maximum hold")
	# A heavy attack does not chain.
	check_eq(charged.combo_index, 0, "heavy attacks use combo index 0")
	_free(units)
	return true


func test_attack_stamina_costs() -> bool:
	var light := _solo(ScriptedController.new().attack(2))
	var heavy := _solo(ScriptedController.new().attack(2, 40))
	var light_chain := _solo(ScriptedController.new().attack(2).attack(27).attack(55))
	var units: Array[Unit] = [light, heavy, light_chain]
	fx.step(units, 3)
	check(absf(light.stamina_value - 90.0) < 0.001, "a light attack costs 10 stamina (got %s)" % light.stamina_value)
	fx.step(units, 40)
	check(absf(heavy.stamina_value - 74.0) < 0.001 or absf(heavy.stamina_value - 74.0 - 0.0) < 3.0, "a heavy attack costs 10 + 16 (got %s)" % heavy.stamina_value)
	# 10 + 10 + 14 = 34 spent on the chain (a little regeneration may have happened in between).
	fx.step(units, 40)
	check(light_chain.stamina_value <= 66.0 + 10.0 and light_chain.stamina_value >= 60.0, "a 3-hit chain costs about 34 (got %s)" % light_chain.stamina_value)
	_free(units)
	return true


func test_block_raise_and_release() -> bool:
	var unit := _solo(ScriptedController.new().block(5, true).block(20, false))
	var units: Array[Unit] = [unit]
	var states: Array[int] = []
	var progress: Array[float] = []
	for i: int in 30:
		fx.step(units)
		states.append(unit.combat_state)
		progress.append(unit.state_progress)
	check_eq(Phase2Fixture.runs(states), [[IDLE, 5], [BLOCKING, 15], [IDLE, 10]], "blocking lasts while the button is held")
	check(absf(progress[5] - 1.0 / 6.0) < 0.0001, "the shield takes 6 ticks to rise")
	check(absf(progress[10] - 1.0) < 0.0001, "shield fully raised after 6 ticks")
	_free(units)
	return true


func test_shield_reduces_damage_and_costs_stamina() -> bool:
	var units := _pair(ScriptedController.new().attack(2), ScriptedController.new().block(0, true))
	var attacker := units[0]
	var target := units[1]
	var received: Array[HitInfo] = []
	var blocked_signals: Array[HitInfo] = []
	var landed: Array[HitInfo] = []
	target.hit_received.connect(func(info: HitInfo) -> void: received.append(info))
	target.blocked.connect(func(info: HitInfo) -> void: blocked_signals.append(info))
	attacker.hit_landed.connect(func(info: HitInfo) -> void: landed.append(info))
	var states: Array[int] = []
	for i: int in 50:
		fx.step(units)
		states.append(target.combat_state)
	check_eq(received.size(), 1, "one hit received")
	check_eq(blocked_signals.size(), 1, "one blocked signal")
	check_eq(landed.size(), 1, "the attacker was told")
	if received.size() == 1:
		var info := received[0]
		check(info.blocked and not info.block_broken, "the hit was blocked, not broken")
		check_eq(info.zone, int(Unit.Zone.ARMS), "the first light blow, from the right, meets the arm first at 1 m")
		check(absf(info.damage - 2.7) < 0.001, "blocked damage = 0.15 x 30 x 0.6 for the arm (got %s)" % info.damage)
		check(absf(target.health_value - 97.3) < 0.001, "target health 97.3 (got %s)" % target.health_value)
		check(absf(target.stamina_value - 86.0) < 0.5, "blocking costs 14 stamina (got %s)" % target.stamina_value)
		check(info.attacker == attacker and info.target == target, "attacker and target in the info")
	var runs := Phase2Fixture.runs(states)
	check(runs.any(func(run: Array) -> bool: return run[0] == BLOCK_IMPACT and run[1] == 8), "the impact reaction lasts 8 ticks")
	check_eq(states[-1], BLOCKING, "back to blocking after the impact")
	_free(units)
	return true


func test_hit_from_behind_is_not_blocked() -> bool:
	# The target blocks but faces away from the attacker.
	var origin := _next_origin()
	var attacker := fx.spawn(origin, 0.0, 300, ScriptedController.new().attack(2), 0)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.0), 0.0, 301, ScriptedController.new().block(0, true), 1)
	var units: Array[Unit] = [attacker, target]
	var received: Array[HitInfo] = []
	target.hit_received.connect(func(info: HitInfo) -> void: received.append(info))
	fx.step(units, 40)
	check_eq(received.size(), 1, "the hit lands")
	if received.size() == 1:
		check(not received[0].blocked, "the shield does not cover the back")
		check(absf(received[0].damage - 30.0 * [2.0, 1.0, 0.6, 0.7][received[0].zone]) < 0.001, "full damage in the back, no shield reduction (got %s)" % received[0].damage)
	_free(units)
	return true


func test_a_light_shield_still_down_does_not_block() -> bool:
	# The shield needs 6 ticks to rise: a hit during the raise goes through.
	var origin := _next_origin()
	var attacker := fx.spawn(origin, 0.0, 310, ScriptedController.new().attack(2), 0)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.0), PI, 311, ScriptedController.new().block(12, true), 1)
	var units: Array[Unit] = [attacker, target]
	var received: Array[HitInfo] = []
	target.hit_received.connect(func(info: HitInfo) -> void: received.append(info))
	fx.step(units, 40)
	check_eq(received.size(), 1, "the hit lands")
	if received.size() == 1:
		check(not received[0].block_broken and target.combat_state != Unit.CombatState.BLOCK_IMPACT, "a shield that is still rising takes the blow with no guard: no impact, nothing pays")
	_free(units)
	return true


func test_block_breaks_at_zero_stamina() -> bool:
	var units := _pair(ScriptedController.new().attack(2), ScriptedController.new().block(0, true))
	var target := units[1]
	var received: Array[HitInfo] = []
	var exhausted_count: Array[int] = [0]
	target.hit_received.connect(func(info: HitInfo) -> void: received.append(info))
	target.exhausted.connect(func() -> void: exhausted_count[0] += 1)
	fx.step(units, 8)
	target.stamina.value = 10.0 # less than the 14 a blocked light hit costs
	var states: Array[int] = []
	for i: int in 120:
		fx.step(units)
		states.append(target.combat_state)
	check_eq(received.size(), 1, "one hit")
	if received.size() == 1:
		check(received[0].blocked and received[0].block_broken, "the block was broken")
	check_eq(target.stamina_value >= 0.0, true, "stamina never goes below zero")
	check_eq(exhausted_count[0], 1, "exhausted emitted once")
	var runs := Phase2Fixture.runs(states)
	check(runs.any(func(run: Array) -> bool: return run[0] == STAGGERED and run[1] == 60), "a broken block staggers for 60 ticks")
	_free(units)
	return true


func test_heavy_hit_staggers_but_light_hit_does_not() -> bool:
	var tough := UnitStats.new()
	tough.max_health = 1000.0
	var heavy_pair := _pair(ScriptedController.new().attack(2, 40), DummyController.new(), 1.0, tough)
	var light_pair := _pair(ScriptedController.new().attack(2), DummyController.new(), 1.0, tough)
	var heavy_states: Array[int] = []
	var light_states: Array[int] = []
	var all_units: Array[Unit] = [heavy_pair[0], heavy_pair[1], light_pair[0], light_pair[1]]
	for i: int in 160:
		fx.step(all_units)
		heavy_states.append(heavy_pair[1].combat_state)
		light_states.append(light_pair[1].combat_state)
	check(Phase2Fixture.runs(heavy_states).any(func(run: Array) -> bool: return run[0] == STAGGERED and run[1] == 36), "an unblocked heavy hit staggers for 36 ticks")
	check(not light_states.has(STAGGERED), "a light hit does not stagger")
	check(heavy_pair[1].health_value < light_pair[1].health_value, "the heavy hit hurts more")
	check(absf(heavy_pair[1].health_value - (1000.0 - 132.0)) < 0.001, "an overhead heavy blow lands on the head: 132 (got %s)" % heavy_pair[1].health_value)
	_free(all_units)
	return true


func test_a_swing_hits_each_target_once() -> bool:
	var origin := _next_origin()
	var attacker := fx.spawn(origin, 0.0, 320, ScriptedController.new().attack(2), 0)
	var near := fx.spawn(origin + Vector3(0.0, 0.0, -1.0), PI, 321, DummyController.new(), 1)
	var landed: Array[HitInfo] = []
	attacker.hit_landed.connect(func(info: HitInfo) -> void: landed.append(info))
	var units: Array[Unit] = [attacker, near]
	fx.step(units, 60)
	check_eq(landed.size(), 1, "one swing, one hit, although the blade crosses several hitboxes over many ticks")
	check_eq(near.health_value, 100.0 - landed[0].damage, "health lost once")
	_free(units)
	return true


func test_attackers_never_hit_themselves_or_the_air() -> bool:
	var attacker := _solo(ScriptedController.new().attack(2).attack(28).attack(56))
	var landed: Array[HitInfo] = []
	attacker.hit_landed.connect(func(info: HitInfo) -> void: landed.append(info))
	var units: Array[Unit] = [attacker]
	fx.step(units, 120)
	check_eq(landed.size(), 0, "a swing in empty space hits nothing, not even its owner")
	check_eq(attacker.health_value, 100.0, "no self damage")
	_free(units)
	return true


func test_dodge_costs_stamina_and_gives_invulnerability_frames() -> bool:
	var origin := _next_origin()
	var attacker := fx.spawn(origin, 0.0, 330, null, 0)
	var dodger := fx.spawn(origin + Vector3(0.0, 0.0, -1.0), PI, 331, ScriptedController.new().dodge(2, Vector2(0.0, -1.0)), 1)
	var units: Array[Unit] = [attacker, dodger]
	var states: Array[int] = []
	var verdicts: Array = []
	var sword := attacker.equipment.weapon
	for i: int in 30:
		fx.step(units)
		states.append(dodger.combat_state)
		var info := dodger.combat.receive_hit(attacker, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.LIGHT, 0, sword)
		verdicts.append(info != null)
		if info != null:
			dodger.health.value = 100.0 # restore: this loop probes every tick
	check_eq(Phase2Fixture.runs(states).slice(0, 3), [[IDLE, 2], [DODGING, 20], [IDLE, 8]], "a dodge lasts 20 ticks")
	# Dodge entered at tick 2. i-frames: state ticks 3 .. 12 -> ticks 5 .. 14. A probe after a tick sees the state_ticks of that tick.
	check_eq(verdicts[3], true, "vulnerable in the first ticks of the dodge")
	check_eq(verdicts[6], false, "invulnerable inside the window")
	check_eq(verdicts[13], false, "still invulnerable at the end of the window")
	check_eq(verdicts[17], true, "vulnerable again after the window")
	check(dodger.stamina_value < 100.0, "the dodge cost stamina")
	check_eq(int(round(100.0 - dodger.stamina_value)), 18, "dodge costs 18 stamina")
	_free(units)
	return true


func test_dodge_directions_are_snapped_to_four() -> bool:
	var inputs: Array = [Vector2(0.0, 0.0), Vector2(0.2, 1.0), Vector2(-1.0, 0.3), Vector2(0.9, -0.8), Vector2(1.0, 0.0)]
	var expected: Array = [Vector2(0.0, -1.0), Vector2(0.0, 1.0), Vector2(-1.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 0.0)]
	var units: Array[Unit] = []
	for direction: Vector2 in inputs:
		units.append(_solo(ScriptedController.new().dodge(1, direction)))
	fx.step(units, 3)
	for i: int in inputs.size():
		check_eq(units[i].dodge_direction, expected[i], "dodge %s snaps to %s" % [inputs[i], expected[i]])
	_free(units)
	return true


func test_death() -> bool:
	var units := _pair(ScriptedController.new().attack(2), ScriptedController.new().block(0, false).attack(60))
	var attacker := units[0]
	var victim := units[1]
	victim.health.value = 10.0
	victim.equipment.shield = null # a carried shield at the side would stop the blade: this test is about death
	var died: Array[HitInfo] = []
	var received: Array[HitInfo] = []
	var health_events: Array = []
	var order: Array[String] = []
	victim.died.connect(func(info: HitInfo) -> void:
		died.append(info)
		order.append("died"))
	victim.hit_received.connect(func(info: HitInfo) -> void:
		received.append(info)
		order.append("hit_received"))
	victim.combat_state_changed.connect(func(state: int) -> void: order.append("state %d" % state))
	victim.health_changed.connect(func(value: float, max_value: float) -> void: health_events.append([value, max_value]))
	fx.step(units, 40)
	check_eq(died.size(), 1, "died emitted once")
	check_eq(received.size(), 1, "the killing blow was announced as a hit")
	check_eq(order, ["state %d" % DEAD, "hit_received", "died"], "death: DEAD state, then hit_received, then died (the ragdoll starts on died)")
	check_eq(victim.combat_state, DEAD, "state is DEAD")
	check(victim.is_dead, "is_dead")
	check_eq(victim.health_value, 0.0, "health is zero")
	check_eq(health_events.back(), [0.0, 100.0], "health_changed(0, 100)")
	if died.size() == 1:
		check(died[0].lethal and died[0].attacker == attacker, "lethal info")
	check_eq(victim.collision_layer, 0, "a corpse no longer blocks units")
	for hitbox: Hitbox in victim.hitboxes.hitboxes:
		check_eq(hitbox.collision_layer, 0, "hitbox %s disabled" % hitbox.name)
	# The controller (it presses attack at tick 60) has no effect any more.
	var before := victim.global_position
	fx.step(units, 80)
	check_eq(victim.combat_state, DEAD, "still dead")
	check_eq(victim.global_position, before, "the corpse stays put")
	check_eq(victim.combat.receive_hit(attacker, Unit.Zone.HEAD, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.HEAVY, 0, attacker.equipment.weapon), null, "a dead unit cannot be hit")
	check_eq(attacker.health_value, 100.0, "the dead unit never struck back")
	_free(units)
	return true


func test_receive_hit_table_with_armor_zone_and_block() -> bool:
	var sword := load("res://game/data/combat/arming_sword.tres") as WeaponData
	var rows: Array = [
		# armor, zone, kind, combo, expected damage
		["", Unit.Zone.HEAD, Unit.AttackKind.LIGHT, 0, 60.0],
		["", Unit.Zone.LEGS, Unit.AttackKind.LIGHT, 1, 21.0],
		["gambeson", Unit.Zone.TORSO, Unit.AttackKind.LIGHT, 0, 26.4],
		["mail", Unit.Zone.TORSO, Unit.AttackKind.HEAVY, 0, 66.0 * 0.45],
		["mail", Unit.Zone.ARMS, Unit.AttackKind.LIGHT, 2, 40.5 * 0.6 * 0.55],
		["plate_partial", Unit.Zone.HEAD, Unit.AttackKind.HEAVY, 0, 132.0 * 0.4],
		["plate_full", Unit.Zone.LEGS, Unit.AttackKind.LIGHT, 0, 21.0 * 0.25],
	]
	for row: Array in rows:
		var origin := _next_origin()
		var attacker := fx.spawn(origin, 0.0, 400, null, 0)
		var target := fx.spawn(origin + Vector3(0.0, 0.0, -3.0), PI, 401, null, 1)
		if row[0] != "":
			target.equipment.armor = load("res://game/data/combat/%s.tres" % row[0]) as ArmorData
		var units: Array[Unit] = [attacker, target]
		fx.step(units, 2)
		var info := target.combat.receive_hit(attacker, row[1], Vector3.ZERO, Vector3.FORWARD, row[2], row[3], sword)
		check(info != null and absf(info.damage - float(row[4])) < 0.001, "armor '%s' zone %d kind %d combo %d: expected %s" % [row[0], row[1], row[2], row[3], row[4]])
		check(absf(100.0 - target.health_value - float(row[4])) < 0.001, "target lost the damage in the row %s" % [row])
		_free(units)
	# Blocked: target raises its shield for 8 ticks, then takes a head hit.
	var origin := _next_origin()
	var attacker := fx.spawn(origin, 0.0, 410, null, 0)
	var blocker := fx.spawn(origin + Vector3(0.0, 0.0, -3.0), PI, 411, ScriptedController.new().block(0, true), 1)
	var units: Array[Unit] = [attacker, blocker]
	fx.step(units, 8)
	var info := blocker.combat.receive_hit(attacker, Unit.Zone.HEAD, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.HEAVY, 0, sword)
	check(info != null and info.blocked, "blocked head hit")
	check(absf(info.damage - 132.0 * 0.15) < 0.001, "blocked heavy head hit = 19.8 (got %s)" % info.damage)
	check(absf(blocker.stamina_value - (100.0 - 14.0 * 2.2)) < 0.5, "and it cost 30.8 stamina (got %s)" % blocker.stamina_value)
	_free(units)
	return true


# --- Tests written to kill specific mutations (see docs/REVIEWS.md) ---------------------------------

## Counts how many times the unit asks for a command.
class CountingController extends UnitController:
	var calls: int = 0

	func produce(unit: Unit, tick: int) -> UnitCommand:
		calls += 1
		return super.produce(unit, tick)


## A unit that blocks, facing +Z (yaw PI), at a fresh lane, with the shield fully raised.
func _blocker(stats: UnitStats = null) -> Unit:
	var origin := _next_origin()
	var blocker := fx.spawn(origin, PI, 600 + _lane, ScriptedController.new().block(0, true), 1, stats)
	fx.step([blocker] as Array[Unit], 12)
	return blocker


## An attacker standing `angle_deg` away from the blocker's facing (0 = in front, 180 = behind).
func _attacker_at(blocker: Unit, angle_deg: float) -> Unit:
	var offset := Vector3(sin(deg_to_rad(angle_deg)), 0.0, cos(deg_to_rad(angle_deg))) * 3.0
	var attacker := fx.spawn(blocker.global_position + offset, 0.0, 7000 + _attackers_made, null, 0)
	_attackers_made += 1
	var units: Array[Unit] = [attacker]
	fx.step(units, 2)
	return attacker


func test_block_arc_is_140_degrees() -> bool:
	var blocker := _blocker()
	var sword := blocker.equipment.weapon
	var expected: Dictionary = {0.0: true, 45.0: true, 66.0: true, 74.0: false, 90.0: false, 135.0: false, 180.0: false}
	for angle: float in expected:
		var attacker := _attacker_at(blocker, angle)
		var info := blocker.combat.receive_hit(attacker, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.LIGHT, 0, sword)
		check_eq(info.blocked, expected[angle], "an attacker %d degrees off the facing is %s" % [int(angle), "blocked" if expected[angle] else "not blocked"])
		blocker.health.value = 100.0
		blocker.stamina.value = 100.0
		attacker.free()
	blocker.free()
	return true


func test_dodge_invulnerability_window_is_exact() -> bool:
	var dodger := _solo(ScriptedController.new().dodge(2, Vector2(0.0, -1.0)))
	var units: Array[Unit] = [dodger]
	var protected_ticks: Array[int] = []
	for i: int in 30:
		fx.step(units)
		if dodger.combat.is_invulnerable():
			protected_ticks.append(dodger.combat.state_ticks)
	check_eq(protected_ticks, [3, 4, 5, 6, 7, 8, 9, 10, 11, 12], "invulnerable during the dodge state ticks 3..12, not one more, not one less")
	_free(units)
	return true


func test_a_heavy_blow_does_not_stagger_a_dodging_unit() -> bool:
	var dodger := _solo(ScriptedController.new().dodge(2, Vector2(0.0, -1.0)))
	var attacker := _solo(null)
	var units: Array[Unit] = [dodger, attacker]
	fx.step(units, 3)
	check_eq(dodger.combat_state, DODGING, "the dodge has started")
	check(not dodger.combat.is_invulnerable(), "and its first ticks are not protected")
	var info := dodger.combat.receive_hit(attacker, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.HEAVY, 0, attacker.equipment.weapon)
	check(info != null and info.damage_applied > 0.0, "the blow lands")
	fx.step(units, 3)
	check_eq(dodger.combat_state, DODGING, "but the dodge goes on: a dodging unit is not staggered")
	_free(units)
	return true


func test_a_stagger_drops_the_buffered_presses() -> bool:
	var patient := UnitStats.new()
	patient.input_buffer_ticks = 300
	# Both units press during their active swing frames (ticks 12..17), where the press can only be buffered.
	var presser := _solo(ScriptedController.new().attack(2).attack(14), patient)
	var dodger := _solo(ScriptedController.new().attack(2).dodge(14), patient)
	var attacker := _solo(null)
	var units: Array[Unit] = [presser, dodger, attacker]
	fx.step(units, 16)
	check_eq(presser.combat_state, ACTIVE, "the presser is in the active phase of its swing")
	for victim: Unit in [presser, dodger]:
		victim.combat.receive_hit(attacker, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.HEAVY, 0, attacker.equipment.weapon)
	var presser_states: Array[int] = []
	var dodger_states: Array[int] = []
	for i: int in 120:
		fx.step(units)
		presser_states.append(presser.combat_state)
		dodger_states.append(dodger.combat_state)
	check(presser_states.has(STAGGERED), "staggered")
	check(not presser_states.has(WINDUP), "the attack pressed before the stagger is not played after it")
	check(not dodger_states.has(DODGING), "the dodge pressed before the stagger is not played after it")
	_free(units)
	return true


func test_a_block_impact_never_replaces_a_pending_stagger() -> bool:
	var blocker := _blocker()
	var behind := _attacker_at(blocker, 180.0)
	var front := _attacker_at(blocker, 0.0)
	var sword := blocker.equipment.weapon
	var first := blocker.combat.receive_hit(behind, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.HEAVY, 0, sword)
	var second := blocker.combat.receive_hit(front, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.LIGHT, 0, sword)
	check(first != null and not first.blocked, "the heavy blow from behind goes through")
	check(second != null and second.blocked, "the light blow in front is parried, in the same tick")
	var units: Array[Unit] = [blocker]
	fx.step(units)
	check_eq(blocker.combat_state, STAGGERED, "the stagger wins over the block impact")
	var states: Array[int] = []
	for i: int in 60:
		fx.step(units)
		states.append(blocker.combat_state)
	check(not states.has(BLOCK_IMPACT), "no block impact afterwards")
	for unit: Unit in [blocker, behind, front]:
		unit.free()
	return true


func test_a_staggered_unit_cannot_walk() -> bool:
	var walker := _solo(ScriptedController.new().move(0, Vector2(0.0, 1.0)))
	var attacker := _solo(null)
	var units: Array[Unit] = [walker, attacker]
	fx.step(units, 30)
	check(walker.velocity.length() > 3.5, "it was running (%s m/s)" % walker.velocity.length())
	walker.combat.receive_hit(attacker, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.HEAVY, 0, attacker.equipment.weapon)
	fx.step(units, 10)
	check_eq(walker.combat_state, STAGGERED, "staggered")
	var z_before := walker.global_position.z
	fx.step(units, 25)
	check_eq(walker.combat_state, STAGGERED, "still staggered")
	check(absf(walker.global_position.z - z_before) < 0.05, "the controller still asks to walk, the unit does not move (%s m)" % absf(walker.global_position.z - z_before))
	check(walker.velocity.length() < 0.01, "no speed")
	_free(units)
	return true


func test_the_shield_is_still_up_when_an_impact_ends() -> bool:
	var blocker := _blocker()
	var attacker := _attacker_at(blocker, 0.0)
	var sword := blocker.equipment.weapon
	check(blocker.combat.receive_hit(attacker, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.LIGHT, 0, sword).blocked, "the first blow is parried")
	var units: Array[Unit] = [blocker]
	var states: Array[int] = []
	for i: int in 30:
		fx.step(units)
		states.append(blocker.combat_state)
		if states.size() > 1 and states[-1] == BLOCKING and states[-2] == BLOCK_IMPACT:
			break
	check_eq(blocker.combat_state, BLOCKING, "the impact is over, the unit is blocking again")
	check(absf(blocker.state_progress - 1.0) < 0.0001, "with the shield fully raised (progress %s)" % blocker.state_progress)
	var second := blocker.combat.receive_hit(attacker, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.LIGHT, 0, sword)
	check(second.blocked, "a second blow, on the very first tick after the impact, is parried too")
	blocker.free()
	attacker.free()
	return true


func test_an_exhausted_unit_cannot_charge_a_heavy_attack() -> bool:
	var tired := _solo(ScriptedController.new().attack(2, 80))
	tired.stamina.value = 5.0
	var upgrades: Array = []
	var kinds_at_active: Array = []
	tired.attack_upgraded.connect(func(kind: int) -> void: upgrades.append(kind))
	var units: Array[Unit] = [tired]
	for i: int in 90:
		fx.step(units)
		if tired.combat_state == ACTIVE and kinds_at_active.is_empty():
			kinds_at_active.append(tired.attack_kind)
	check(tired.stamina.exhausted or tired.stamina_value < 25.0, "the swing used up the stamina")
	check_eq(upgrades, [], "no heavy charge while exhausted")
	check_eq(kinds_at_active, [Unit.AttackKind.LIGHT], "the swing is released as a light one")
	_free(units)
	return true


func test_the_controller_of_a_dead_unit_is_not_asked() -> bool:
	var counter := CountingController.new()
	var unit := _solo(null)
	unit.set_controller(counter)
	var units: Array[Unit] = [unit]
	fx.step(units, 5)
	check_eq(counter.calls, 5, "asked once per tick while alive")
	unit.combat.kill()
	fx.step(units, 100)
	check_eq(counter.calls, 5, "never asked again once dead")
	_free(units)
	return true


func test_signal_order_on_a_lethal_blow() -> bool:
	for blocked: bool in [false, true]:
		var units := _pair(ScriptedController.new().attack(2), ScriptedController.new().block(0, blocked), 1.0)
		var attacker := units[0]
		var victim := units[1]
		if not blocked:
			victim.equipment.shield = null # a carried shield at the side would stop the blade: the unblocked case is about the body
		victim.health.value = 1.0
		fx.step(units, 8) # the shield is up, nothing has landed yet
		var order: Array[String] = []
		victim.stamina_changed.connect(func(_v: float, _m: float) -> void: order.append("stamina_changed"))
		victim.health_changed.connect(func(_v: float, _m: float) -> void: order.append("health_changed"))
		victim.combat_state_changed.connect(func(state: int) -> void: order.append("state %s" % Unit.CombatState.keys()[state]))
		victim.blocked.connect(func(_i: HitInfo) -> void: order.append("blocked"))
		victim.hit_received.connect(func(_i: HitInfo) -> void: order.append("hit_received"))
		victim.died.connect(func(_i: HitInfo) -> void: order.append("died"))
		attacker.hit_landed.connect(func(_i: HitInfo) -> void: order.append("hit_landed"))
		var landed := false
		for i: int in 50:
			fx.step(units)
			if victim.is_dead:
				landed = true
				break
		check(landed, "the victim died (blocked: %s)" % blocked)
		var expected: Array[String] = ["health_changed", "state DEAD", "hit_received", "died", "hit_landed"]
		if blocked:
			expected = ["stamina_changed", "health_changed", "state DEAD", "blocked", "hit_received", "died", "hit_landed"]
		check_eq(order, expected, "signals of a lethal blow (blocked: %s)" % blocked)
		_free(units)
	return true
