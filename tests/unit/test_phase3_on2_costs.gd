extends TestSuite
## Phase 3, task 3 (docs/ROADMAP.md): the two O(n^2) costs of the units.
##  - `UnitThreats.any_near` (a grid of the attackers) gives exactly the answer of the loop over all of them
##    (the old UnitVisual._threat_near, kept here as `_reference`), unit by unit and tick by tick, on 150 units
##    in a fight, packed together, among corpses, at the edge of a weapon's range and with attackers that walk.
##  - The damage zones of mannequins wake up at the same ticks with the grid and without it.
##  - `stamina_changed` goes out once per step while regenerating, and what its listeners perceive (the breath
##    of UnitAudio, the bar and the exhausted flag of a HUD) does not change.

const TUNING_PATH := "res://game/data/visual/unit_visual_tuning.tres"
const STATS_PATH := "res://game/data/units/infantry_stats.tres"
const DUEL_AI_PATH := "res://game/data/ai/duel_ai_hard.tres"
const AUDIO_ORIGIN := Vector3(-2400.0, 0.0, 0.0)

var fx: Phase2Fixture
var tuning: UnitVisualTuning
var _next_id: int = 70000


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true
	await fx.setup(tree)
	tuning = load(TUNING_PATH) as UnitVisualTuning
	UnitThreats.linear_below = 0 # every query goes through the grid
	CombatResolver.new_game()


func after_all() -> void:
	UnitThreats.linear_below = 8
	await fx.teardown()


# ---------------------------------------------------------------- the grid against the loop

## The definition: what UnitVisual._threat_near did before the grid (a loop over every attacker).
func _reference(self_unit: Unit, here: Vector3, arm_reach: float, default_reach: float, margin: float) -> bool:
	for threat: Unit in UnitThreats.attackers:
		if threat == self_unit or not is_instance_valid(threat):
			continue
		var reach: float = UnitThreats.reach_of(threat, arm_reach, default_reach)
		var radius: float = reach + margin
		if here.distance_squared_to(threat.global_position) < radius * radius:
			return true
	return false


## Asks both and counts. `stats` is [asked, near, differences].
func _ask(stats: Array[int], self_unit: Unit, here: Vector3, arm: float = -1.0, dflt: float = -1.0, margin: float = -1.0) -> bool:
	arm = tuning.hit_zone_arm_reach if arm < 0.0 else arm
	dflt = tuning.hit_zone_default_reach if dflt < 0.0 else dflt
	margin = tuning.hit_zone_alert_margin if margin < 0.0 else margin
	var expected := _reference(self_unit, here, arm, dflt, margin)
	var actual := UnitThreats.any_near(self_unit, here, arm, dflt, margin, tuning.hit_zone_threat_drift)
	stats[0] += 1
	if expected:
		stats[1] += 1
	if expected != actual:
		stats[2] += 1
	return actual


func _spawn_crowd(count: int, spacing: float, columns: int, origin: Vector3, with_ai: bool, weapons: bool) -> Array[Unit]:
	var tough := load(STATS_PATH).duplicate() as UnitStats
	tough.max_health = 1.0e9
	var difficulty := load(DUEL_AI_PATH) as DuelAIDifficulty
	var units: Array[Unit] = []
	for i: int in count:
		var controller: UnitController = null
		if with_ai:
			var ai := DuelAIController.new()
			ai.difficulty = difficulty
			controller = ai
		var at := origin + Vector3(float(i % columns) * spacing, 0.0, float(i / columns) * spacing)
		_next_id += 1
		var unit := fx.spawn(at, 0.0 if (i % 2) == 0 else PI, _next_id, controller, i % 2, tough)
		if weapons:
			# Four reaches (arm included): 1.6, 2.1, 3.1 and none (the fallback reach).
			match i % 4:
				0:
					pass
				1:
					var short := unit.equipment.weapon.duplicate() as WeaponData
					short.blade_length = 0.4
					unit.equipment.weapon = short
				2:
					var long_weapon := unit.equipment.weapon.duplicate() as WeaponData
					long_weapon.blade_length = 1.9
					unit.equipment.weapon = long_weapon
				3:
					unit.equipment.weapon = null
		units.append(unit)
	return units


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		if is_instance_valid(unit):
			unit.free()
	CombatResolver.reset()
	UnitThreats.attackers.clear()
	UnitThreats.invalidate()


## Ticks the units one after the other, and asks both methods about every unit right after its own tick
## (the attackers that ticked before it are one step further than the others: what the real visual sees).
func _fight(units: Array[Unit], ticks: int, stats: Array[int], extra: Callable = Callable()) -> void:
	for tick: int in ticks:
		for unit: Unit in units:
			if not is_instance_valid(unit):
				continue
			unit.simulate_tick()
			_ask(stats, unit, unit.global_position)
		CombatResolver.end_tick()
		for unit: Unit in units:
			if is_instance_valid(unit):
				unit.hitboxes.flush_transforms()
		if extra.is_valid():
			extra.call(tick)


func test_grid_equals_loop_in_a_fight_of_150() -> bool:
	CombatResolver.new_game()
	var rebuilds_before := UnitThreats.rebuilds
	UnitThreats.max_drift_seen = 0.0
	UnitThreats.drift_violations = 0
	# 75 duels, 6 m apart inside a pair and 9 m between the pairs, with four different reaches: the
	# fighters of the neighbouring duels see each other's blades.
	var units := _spawn_crowd(150, 4.5, 15, Vector3(-30.0, 0.0, -20.0), true, true)
	var stats: Array[int] = [0, 0, 0]
	var most_attackers: Array[int] = [0]
	_fight(units, 420, stats, func(_tick: int) -> void: most_attackers[0] = maxi(most_attackers[0], UnitThreats.attackers.size()))
	print("  fight of 150: %d questions, %d near, %d differences, up to %d attackers at once, %d grids, drift seen %.3f m" % [
			stats[0], stats[1], stats[2], most_attackers[0], UnitThreats.rebuilds - rebuilds_before, UnitThreats.max_drift_seen])
	check_eq(stats[2], 0, "the grid gives the answer of the loop for 150 fighters over 420 ticks")
	check(stats[1] > 500, "the fight asked many 'near' questions (%d)" % stats[1])
	check(stats[0] - stats[1] > 500, "and many 'far' ones (%d)" % (stats[0] - stats[1]))
	check(most_attackers[0] > 8, "with more attackers than the plain loop would handle by itself (%d)" % most_attackers[0])
	check(UnitThreats.rebuilds - rebuilds_before >= 300, "the grid was rebuilt every round")
	check_eq(UnitThreats.drift_violations, 0, "no attacker walked further than the drift in a round")
	check(UnitThreats.max_drift_seen < tuning.hit_zone_threat_drift * 0.5, "the drift of a round (%.3f m) is well under what the grid allows (%.2f m)" % [UnitThreats.max_drift_seen, tuning.hit_zone_threat_drift])
	_free(units)
	return true


func test_grid_equals_loop_in_a_tight_formation_with_corpses() -> bool:
	CombatResolver.new_game()
	var stats: Array[int] = [0, 0, 0]
	# 150 men 0.8 m apart in three ranks; 18 of them, at the left end, wind up a blow and shuffle about, then some die in the middle of it.
	var units := _spawn_crowd(150, 0.8, 50, Vector3(200.0, 0.0, 200.0), false, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var attackers: Array[Unit] = []
	for i: int in 150:
		if i % 50 < 12 and i % 2 == 0: # the left end of the formation
			attackers.append(units[i])
	for unit: Unit in attackers:
		UnitThreats.set_threat(unit, true)
	for tick: int in 120:
		for unit: Unit in units:
			if not unit.is_inside_tree():
				continue
			# What a tick does to a position: a step, never more than the speed of a sprint.
			unit.global_position += Vector3(rng.randf_range(-0.1, 0.1), 0.0, rng.randf_range(-0.1, 0.1))
			_ask(stats, unit, unit.global_position)
		if tick % 7 == 3:
			# Somebody stops threatening, somebody else starts, one dies, one leaves the tree.
			UnitThreats.set_threat(attackers[tick % attackers.size()], false)
			UnitThreats.set_threat(units[(tick * 11) % 12 + 50 * (tick % 3)], true)
		if tick == 40:
			for i: int in 20:
				units[i * 7].combat.kill()
		if tick == 60:
			var leaving := UnitThreats.attackers[3]
			leaving.get_parent().remove_child(leaving)
			check(not UnitThreats.attackers.has(leaving), "an attacker that leaves the tree leaves the registry")
			leaving.queue_free()
			units.erase(leaving)
		CombatResolver.end_tick()
	print("  formation of 150: %d questions, %d near, %d differences" % [stats[0], stats[1], stats[2]])
	check_eq(stats[2], 0, "the grid gives the answer of the loop in a tight formation with corpses")
	check(stats[1] > 2000 and stats[0] - stats[1] > 2000, "both answers are common (%d near of %d)" % [stats[1], stats[0]])
	_free(units)
	return true


func test_grid_equals_loop_at_the_edge_of_the_range() -> bool:
	CombatResolver.new_game()
	var stats: Array[int] = [0, 0, 0]
	var units := _spawn_crowd(12, 40.0, 4, Vector3(-300.0, 0.0, 300.0), false, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for unit: Unit in units:
		UnitThreats.set_threat(unit, true)
	var radii: Array[float] = []
	for unit: Unit in units:
		radii.append(UnitThreats.reach_of(unit, tuning.hit_zone_arm_reach, tuning.hit_zone_default_reach) + tuning.hit_zone_alert_margin)
	var probe: Unit = null # nobody: the points are free
	# The first question builds the grid; then everybody walks (less than the drift), and the points
	# at exactly the radius, a hair inside and a hair outside of each blade are asked about.
	_ask(stats, probe, Vector3.ZERO)
	var edge_near: int = 0
	var edge_total: int = 0
	for round_index: int in 6:
		for unit: Unit in units:
			var step := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized() * rng.randf_range(0.0, 0.5)
			unit.global_position += step
		for i: int in units.size():
			var center := units[i].global_position
			for k: int in 48:
				var angle := TAU * float(k) / 48.0 + float(round_index)
				for scale: float in [0.999999, 1.0, 1.0000001, 0.99, 1.01, 0.5, 1.5]:
					var point := center + Vector3(cos(angle), rng.randf_range(-0.2, 0.2) * 0.0, sin(angle)) * radii[i] * scale
					edge_total += 1
					if _ask(stats, probe, point):
						edge_near += 1
		# A cell border: points on the lines of the grid itself.
		for i: int in units.size():
			var center := units[i].global_position
			var at := Vector3(roundf(center.x / 4.0) * 4.0, 0.0, roundf(center.z / 4.0) * 4.0)
			_ask(stats, probe, at)
			_ask(stats, units[i], at + Vector3(0.001, 0.0, 0.0))
	print("  edge of the range: %d questions, %d near, %d differences" % [stats[0], stats[1], stats[2]])
	check_eq(stats[2], 0, "the grid gives the answer of the loop on the radius of every weapon, +- 1e-6, and across cell borders")
	check(edge_near > 1000 and edge_total - edge_near > 1000, "points on both sides of every radius (%d near of %d)" % [edge_near, edge_total])
	check_eq(UnitThreats.drift_violations, 0, "no drift violation counted for walks under the drift")
	_free(units)
	return true


func test_grid_follows_other_tunings_and_odd_positions() -> bool:
	CombatResolver.new_game()
	var stats: Array[int] = [0, 0, 0]
	var units := _spawn_crowd(40, 3.0, 8, Vector3(0.0, 0.0, -400.0), false, true)
	for unit: Unit in units:
		UnitThreats.set_threat(unit, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for k: int in 400:
		var unit := units[k % units.size()]
		var here := unit.global_position + Vector3(rng.randf_range(-6.0, 6.0), 0.0, rng.randf_range(-6.0, 6.0))
		# A different tuning every few questions: the grid is rebuilt for it, or the loop answers.
		match k % 4:
			0:
				_ask(stats, unit, here)
			1:
				_ask(stats, unit, here, 0.2, 1.0, 0.5)
			2:
				_ask(stats, unit, here, 1.5, 3.0, 4.0)
			3:
				_ask(stats, null, here, 0.7, 2.0, 1.8)
	# Far away, and not finite: the plain loop answers, never a wrong cell.
	_ask(stats, units[0], Vector3(1.0e9, 0.0, 1.0e9))
	_ask(stats, units[0], Vector3(NAN, 0.0, 0.0))
	_ask(stats, units[0], Vector3(INF, 0.0, 3.0))
	# An attacker at a position the grid cannot place is still found by the points next to it.
	var wild := units[7]
	var wild_position := wild.global_position
	wild.global_position = Vector3(NAN, 0.0, 0.0)
	_ask(stats, units[1], units[1].global_position)
	wild.global_position = Vector3(5.0e8, 0.0, 5.0e8)
	UnitThreats.invalidate()
	_ask(stats, units[1], units[1].global_position)
	_ask(stats, units[1], Vector3(5.0e8, 0.0, 5.0e8 + 1.0))
	wild.global_position = wild_position
	UnitThreats.invalidate()
	print("  other tunings and odd positions: %d questions, %d near, %d differences" % [stats[0], stats[1], stats[2]])
	check_eq(stats[2], 0, "the grid gives the answer of the loop for other tunings, positions that are not finite and new weapons")
	_free(units)
	return true


func test_grid_sees_a_longer_weapon_given_in_the_middle_of_a_round() -> bool:
	CombatResolver.new_game()
	var stats: Array[int] = [0, 0, 0]
	# Attackers 60 m from each other: only the blade of the unit itself can reach the points around it.
	var units := _spawn_crowd(12, 60.0, 4, Vector3(-500.0, 0.0, -500.0), false, false)
	for unit: Unit in units:
		UnitThreats.set_threat(unit, true)
	var spear := units[5].equipment.weapon
	var ring_near: int = 0
	for k: int in 16:
		ring_near += 1 if _ask(stats, null, units[5].global_position + _ring(k, 7.0)) else 0
	var long_spear := spear.duplicate() as WeaponData
	long_spear.blade_length = 5.0 # reach 5.2 + 0.7 + 1.8 = 7.7 m
	units[5].equipment.weapon = long_spear
	var after: int = 0
	for k: int in 16:
		after += 1 if _ask(stats, null, units[5].global_position + _ring(k, 7.0)) else 0
	check_eq(ring_near, 0, "a sword (reach 3.6 m) does not reach the points 7 m away")
	check_eq(after, 16, "all 16 points 7 m from a 5 m blade given this round are seen")
	# A new attacker with a longer weapon than the grid was built for.
	var newcomer := units[9]
	UnitThreats.set_threat(newcomer, false)
	var huge := newcomer.equipment.weapon.duplicate() as WeaponData
	huge.blade_length = 15.0 # reach 15.9 + 1.8 = 17.7 m: wider than the cells of the grid built for the swords and the 7.7 m reach above
	newcomer.equipment.weapon = huge
	_ask(stats, null, Vector3.ZERO) # the grid is built for the swords of the others
	UnitThreats.set_threat(newcomer, true)
	var seen: int = 0
	for k: int in 16:
		seen += 1 if _ask(stats, null, newcomer.global_position + _ring(k, 17.0)) else 0
	check_eq(seen, 16, "all 16 points 17 m from a 15 m blade that starts to swing this round are seen")
	check_eq(stats[2], 0, "and the grid agrees with the loop everywhere")
	_free(units)
	return true


func test_an_attacker_that_walks_less_than_the_drift_is_found_at_the_edge_of_its_range() -> bool:
	CombatResolver.new_game()
	var stats: Array[int] = [0, 0, 0]
	var units := _spawn_crowd(2, 500.0, 2, Vector3(-800.0, 0.0, 800.0), false, false)
	var attacker := units[0]
	UnitThreats.set_threat(attacker, true)
	UnitThreats.set_threat(units[1], true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var radius := UnitThreats.reach_of(attacker, tuning.hit_zone_arm_reach, tuning.hit_zone_default_reach) + tuning.hit_zone_alert_margin
	var near: int = 0
	var trials: int = 400
	for trial: int in trials:
		# Where the attacker is when the grid sees it: anywhere in a cell. Then it walks 0.9 m (the drift is 1 m) and
		# a point at the edge of its range, on the far side of the walk, asks.
		attacker.global_position = Vector3(-800.0 + rng.randf_range(0.0, 20.0), 0.0, 800.0 + rng.randf_range(0.0, 20.0))
		UnitThreats.invalidate()
		_ask(stats, null, Vector3.ZERO)
		var direction := Vector3(1.0, 0.0, 0.0) if trial % 2 == 0 else Vector3(0.0, 0.0, 1.0)
		if (trial / 2) % 2 == 1:
			direction = -direction
		attacker.global_position += direction * 0.9
		near += 1 if _ask(stats, null, attacker.global_position + direction * radius * 0.9999) else 0
	check_eq(near, trials, "every point just inside the range of an attacker that walked 0.9 m is seen")
	check_eq(stats[2], 0, "and the grid agrees with the loop")
	check_eq(UnitThreats.drift_violations, 0, "a walk of 0.9 m is under the drift")
	_free(units)
	return true


func _ring(k: int, distance: float) -> Vector3:
	var angle := TAU * (float(k) + 0.37) / 16.0
	return Vector3(cos(angle), 0.0, sin(angle)) * distance


func test_a_walk_past_the_drift_is_counted() -> bool:
	CombatResolver.new_game()
	var stats: Array[int] = [0, 0, 0]
	var units := _spawn_crowd(10, 30.0, 5, Vector3(0.0, 0.0, 600.0), false, false)
	for unit: Unit in units:
		UnitThreats.set_threat(unit, true)
	UnitThreats.drift_violations = 0
	_ask(stats, null, Vector3.ZERO)
	CombatResolver.end_tick() # next round: the grid is built again and compares
	units[0].global_position += Vector3(5.0, 0.0, 0.0) # a teleport inside a round
	_ask(stats, null, Vector3.ZERO)
	check_eq(UnitThreats.drift_violations, 1, "an attacker that walked 5 m in a round (drift 1 m) is counted and warned about")
	UnitThreats.drift_violations = 0
	_free(units)
	return true


# ---------------------------------------------------------------- the zones of the mannequins

## Runs `pairs` duels of mannequins for `ticks` ticks and returns [zones, hits]: for every tick and unit, whether its
## damage zones were awake (one character per unit), and a hash of the hits that landed.
func _zones_run(pairs: int, ticks: int) -> Array:
	CombatResolver.new_game()
	var tough := load(STATS_PATH).duplicate() as UnitStats
	tough.max_health = 1.0e9
	var difficulty := load(DUEL_AI_PATH) as DuelAIDifficulty
	var units: Array[Unit] = []
	var scene := UnitSpawner.UNIT_SCENE
	for i: int in pairs:
		var origin := Vector3(float(i % 4) * 7.0 + 900.0, 0.0, float(i / 4) * 7.0 + 900.0)
		for side: int in 2:
			var ai := DuelAIController.new()
			ai.difficulty = difficulty
			var unit := UnitSpawner.spawn(fx.root, origin + Vector3(0.0, 0.0, 1.5 if side == 0 else -1.5), 0.0 if side == 0 else PI,
					90000 + i * 2 + side, side, ai, 0, false, tough, scene)
			units.append(unit)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	var hits: Array[int] = [0]
	for unit: Unit in units:
		unit.hit_landed.connect(func(info: HitInfo) -> void:
			hits[0] += 1
			digest.update(var_to_bytes([unit.unit_id, info.tick, info.zone, info.damage])))
	var zone_log := PackedStringArray()
	var woke: int = 0
	for tick: int in ticks:
		fx.step(units, 1)
		var line := ""
		for unit: Unit in units:
			var visual := unit.visual as UnitVisual
			var active: bool = visual != null and visual._zones != null and visual._zones.active
			line += "1" if active else "0"
			woke += 1 if active else 0
		zone_log.append(line)
	for unit: Unit in units:
		unit.free()
	CombatResolver.reset()
	UnitThreats.attackers.clear()
	UnitThreats.invalidate()
	return ["\n".join(zone_log), digest.finish().hex_encode() + ":" + str(hits[0]), woke]


func test_zones_wake_at_the_same_ticks_with_and_without_the_grid() -> bool:
	UnitThreats.linear_below = 0
	var rebuilds_before := UnitThreats.rebuilds
	var with_grid := _zones_run(10, 240)
	check(UnitThreats.rebuilds - rebuilds_before > 100, "the first run really used the grid (%d builds)" % (UnitThreats.rebuilds - rebuilds_before))
	UnitThreats.linear_below = 1000000
	var rebuilds_mid := UnitThreats.rebuilds
	var without_grid := _zones_run(10, 240)
	check_eq(UnitThreats.rebuilds - rebuilds_mid, 0, "the second run used the plain loop only")
	UnitThreats.linear_below = 0
	print("  zones of 20 mannequins over 240 ticks: awake %d times, %s" % [with_grid[2], str(with_grid[1])])
	check_eq(with_grid[0], without_grid[0], "the damage zones of every mannequin are awake at the same ticks with the grid and with the loop")
	check_eq(with_grid[1], without_grid[1], "and the same blows land")
	check(with_grid[2] > 100, "zones did wake up in the fight (%d)" % with_grid[2])
	check((with_grid[1] as String).split(":")[1].to_int() > 0, "some blows landed")
	return true


# ---------------------------------------------------------------- stamina_changed

class HudProbe extends RefCounted:
	## What a HUD does with the signal: keeps the last value, and the tick at which it saw `exhausted` change.
	var unit: Unit
	var emissions: int = 0
	var last_value: float = -1.0
	var shown_exhausted: bool = false
	var shown_changes: Array[int] = []
	var tick: int = 0

	func _init(watched: Unit) -> void:
		unit = watched
		last_value = watched.stamina.value
		watched.stamina_changed.connect(_on_changed)
		# The HUD also redraws on `exhausted`, which is how it learns that the unit became exhausted.
		watched.exhausted.connect(_on_exhausted)

	func _on_exhausted() -> void:
		if unit.stamina.exhausted != shown_exhausted:
			shown_exhausted = unit.stamina.exhausted
			shown_changes.append(tick)

	func _on_changed(value: float, _max_value: float) -> void:
		emissions += 1
		last_value = value
		if unit.stamina.exhausted != shown_exhausted:
			shown_exhausted = unit.stamina.exhausted
			shown_changes.append(tick)


## Two idle units that differ only by the step of the signal; the first is the old behaviour (every tick).
func _stamina_pair(max_stamina: float, step: float, ids: int) -> Array[Unit]:
	var out: Array[Unit] = []
	for k: int in 2:
		var stats := load(STATS_PATH).duplicate() as UnitStats
		stats.max_stamina = max_stamina
		stats.stamina_signal_step = 0.0 if k == 0 else step
		var unit := UnitSpawner.spawn(fx.root, AUDIO_ORIGIN + Vector3(float(ids * 3 + k) * 2.0, 0.0, 0.0), 0.0, 80000 + ids * 2 + k, 0, null, 0, false, stats, UnitSpawner.UNIT_SCENE)
		out.append(unit)
	return out


## Spends all stamina, then lets it come back for 700 ticks. Returns, for each unit, the per-tick states of its
## UnitAudio breath, and its HUD probe.
func _drive_stamina(max_stamina: float, step: float, ids: int) -> Dictionary:
	var pair := _stamina_pair(max_stamina, step, ids)
	var probes: Array[HudProbe] = []
	var breaths: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]
	var values: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
	for unit: Unit in pair:
		probes.append(HudProbe.new(unit))
	var gap: float = 0.0 # worst difference between the value and the last one a listener got
	for tick: int in 700:
		if tick == 5 or tick == 450:
			for unit: Unit in pair:
				unit.stamina.consume(max_stamina * (1.0 if tick == 5 else 0.55))
		for k: int in 2:
			probes[k].tick = tick
		fx.step(pair, 1)
		for k: int in 2:
			var audio := pair[k].get_node("Audio") as UnitAudio
			breaths[k].append(1 if audio.is_breathing() else 0)
			values[k].append(pair[k].stamina.value)
			if k == 1:
				gap = maxf(gap, absf(pair[k].stamina.value - probes[k].last_value))
	var result := {"breaths": breaths, "probes": probes, "values": values, "gap": gap, "units": pair}
	return result


func _free_pair(result: Dictionary) -> void:
	for unit: Unit in result["units"]:
		unit.free()
	CombatResolver.reset()


func _first_change(bytes: PackedByteArray, from: int, to_value: int) -> int:
	for i: int in range(from, bytes.size()):
		if bytes[i] == to_value:
			return i
	return -1


func test_stamina_listeners_perceive_the_same_with_fewer_signals() -> bool:
	CombatResolver.new_game()
	var run := _drive_stamina(100.0, 1.0, 1)
	var old_breath: PackedByteArray = run["breaths"][0]
	var new_breath: PackedByteArray = run["breaths"][1]
	var old_probe := run["probes"][0] as HudProbe
	var new_probe := run["probes"][1] as HudProbe
	var old_values: PackedFloat32Array = run["values"][0]
	var new_values: PackedFloat32Array = run["values"][1]
	check_eq(new_values, old_values, "the exact stamina is the same at every tick: only the signals are fewer")
	check_eq(new_breath, old_breath, "the breath of UnitAudio starts and stops at exactly the same ticks")
	check(_first_change(new_breath, 0, 1) > 0 and _first_change(new_breath, _first_change(new_breath, 0, 1), 0) > 0, "the breath did start and stop (the test sees something)")
	check_eq(new_probe.shown_changes, old_probe.shown_changes, "a HUD sees `exhausted` change at the same ticks (%s)" % str(old_probe.shown_changes))
	check_eq(new_probe.last_value, old_probe.last_value, "and ends on the same value, the full bar")
	check(old_probe.emissions > 400, "the old way emitted every tick of the regeneration (%d)" % old_probe.emissions)
	check(new_probe.emissions < old_probe.emissions / 2, "the step emits fewer than half as often (%d against %d)" % [new_probe.emissions, old_probe.emissions])
	check(run["gap"] < 1.0, "a listener never lags the exact value by a whole step (%.3f)" % run["gap"])
	print("  stamina_changed over 700 ticks: %d emissions instead of %d; breath ticks %d, HUD exhausted changes %s" % [
			new_probe.emissions, old_probe.emissions, _first_change(new_breath, 0, 1), str(new_probe.shown_changes)])
	_free_pair(run)
	return true


func test_stamina_breath_with_thresholds_between_steps() -> bool:
	CombatResolver.new_game()
	# 77.5 points: the recovery threshold of the breath (50 %) is 38.75, inside a step, and the full bar is not a multiple of the step. The listener hears
	# about it at the next step, 3 ticks at the very most after the loop would have.
	var run := _drive_stamina(77.5, 1.0, 2)
	var old_breath: PackedByteArray = run["breaths"][0]
	var new_breath: PackedByteArray = run["breaths"][1]
	var started_old := _first_change(old_breath, 0, 1)
	var started_new := _first_change(new_breath, 0, 1)
	var stopped_old := _first_change(old_breath, started_old, 0)
	var stopped_new := _first_change(new_breath, started_new, 0)
	check_eq(started_new, started_old, "the breath starts at the same tick (spending always signals)")
	check(stopped_old > 0 and stopped_new >= stopped_old and stopped_new - stopped_old <= 3, "and stops at most 3 ticks later (%d against %d)" % [stopped_new, stopped_old])
	check_eq((run["probes"][1] as HudProbe).last_value, 77.5, "a HUD ends on the full bar even when it is not a whole number of steps")
	check_eq((run["probes"][1] as HudProbe).shown_changes, (run["probes"][0] as HudProbe).shown_changes, "the HUD sees `exhausted` change at the same ticks")
	_free_pair(run)
	return true


func test_stamina_signals_when_something_is_spent_and_when_it_resets() -> bool:
	CombatResolver.new_game()
	var pair := _stamina_pair(100.0, 1.0, 3)
	var unit := pair[1]
	var probe := HudProbe.new(unit)
	unit.stamina.consume(3.0)
	check_eq(probe.emissions, 1, "spending signals at once")
	check_eq(probe.last_value, 97.0, "with the new value")
	unit.stamina.consume(0.1)
	check_eq(probe.emissions, 2, "even a spending of a tenth of a point")
	unit.stamina.reset()
	check_eq(probe.emissions, 3, "a reset signals")
	check_eq(probe.last_value, 100.0, "the full bar")
	# Not spending: nothing to say at full stamina.
	fx.step(pair, 120)
	check_eq(probe.emissions, 3, "a full unit emits nothing")
	_free_pair({"units": pair})
	return true


func test_stamina_regeneration_signals_relative_to_what_spending_signalled() -> bool:
	CombatResolver.new_game()
	var pair := _stamina_pair(100.0, 1.0, 4)
	var unit := pair[1]
	var probe := HudProbe.new(unit)
	unit.stamina.consume(3.0) # 97.0, signalled
	fx.step(pair, 41) # the first regeneration tick (delay 40): 97.37, still inside the step 97..98
	check_eq(probe.emissions, 1, "the first regenerated tenth of a point says nothing: the listeners hold 97.0 from the spending")
	fx.step(pair, 2) # 97.73, then 98.10: a new step
	check_eq(probe.emissions, 2, "and the next step is announced once it is crossed")
	check(absf(probe.last_value - unit.stamina.value) < 1.0, "a listener never lags the exact value by a whole step")
	_free_pair({"units": pair})
	return true
