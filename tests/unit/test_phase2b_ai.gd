extends TestSuite
## Phase 2b: the archer and the crossbowman AI (RangedAIController), and the swordsman who covers himself against arrows
## and closes in (DuelAIController against a shooter).

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()
	ProjectileSystem.reset()


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


func _origin() -> Vector3:
	_lane += 1
	ProjectileSystem.reset()
	return Vector3(-2400.0 + 70.0 * _lane, 0.0, 0.0)


func _preset(name: String) -> RangedAIDifficulty:
	return load("res://game/data/ai/ranged_ai_%s.tres" % name) as RangedAIDifficulty


func _archer(origin: Vector3, difficulty: RangedAIDifficulty, seed_value: int, slot: int = Unit.WeaponSlot.BOW) -> Array:
	var ai := RangedAIController.new()
	ai.difficulty = difficulty
	ai.rng_seed = seed_value
	ai.ranged_slot = slot
	var unit := fx.spawn(origin, 0.0, 10, ai, 0, _tough())
	unit.equipment.slot = slot
	unit.ranged.reset()
	unit.solid.reset()
	return [unit, ai]


func _dummy(origin: Vector3, unit_id: int = 900, controller: UnitController = null) -> Unit:
	return fx.spawn(origin, PI, unit_id, controller if controller != null else DummyController.new(), 1, _tough())


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()


## Runs an archer against a target at `distance` and returns [shots, hits, ai, archer, target].
func _fight(difficulty: RangedAIDifficulty, seed_value: int, distance: float, ticks: int, target_controller: UnitController = null, slot: int = Unit.WeaponSlot.BOW, refill: bool = true) -> Dictionary:
	var origin := _origin()
	var pair := _archer(origin, difficulty, seed_value, slot)
	var archer: Unit = pair[0]
	var ai: RangedAIController = pair[1]
	var target := _dummy(origin + Vector3(0.0, 0.0, -distance), 900, target_controller)
	var result := {"shots": 0, "hits": 0}
	archer.projectile_loosed.connect(func(_i: int, _t: float, _m: Vector3, _v: Vector3) -> void: result["shots"] += 1)
	target.hit_received.connect(func(_info: HitInfo) -> void: result["hits"] += 1)
	var units: Array[Unit] = [archer, target]
	for i: int in ticks:
		fx.step(units, 1)
		if refill and i % 120 == 0:
			archer.ranged.set_ammo(&"arrow", 30)
			archer.ranged.set_ammo(&"bolt", 24)
	result["distance"] = archer.global_position.distance_to(target.global_position)
	result["slot"] = archer.equipment.slot
	result["archer_x"] = archer.global_position.x - origin.x
	result["errors"] = ai.shot_errors.duplicate()
	_free(units)
	return result


func test_the_archer_shoots_and_hits_a_still_target() -> bool:
	var result := _fight(_preset("hard"), 5, 35.0, 2400)
	check(result["shots"] >= 6, "it shoots again and again (%d arrows)" % result["shots"])
	check(result["hits"] >= 1, "and hits (%d of %d)" % [result["hits"], result["shots"]])
	check(absf(result["distance"] - 35.0) < 6.0, "from where it stood (%.1f m)" % result["distance"])
	return true


func test_the_archer_raises_the_bow_for_a_distant_target_and_hits_it() -> bool:
	var difficulty := _preset("hard").duplicate() as RangedAIDifficulty
	difficulty.sight_range = 170.0
	difficulty.preferred_distance = 100.0
	difficulty.min_distance = 40.0
	difficulty.max_distance = 140.0
	var origin := _origin()
	var pair := _archer(origin, difficulty, 21)
	var archer: Unit = pair[0]
	var target := _dummy(origin + Vector3(0.0, 0.0, -100.0))
	var pitches: Array[float] = []
	archer.projectile_loosed.connect(func(_i: int, _t: float, _m: Vector3, velocity: Vector3) -> void: pitches.append(asin(velocity.normalized().y)))
	var landings: Array[Vector3] = []
	var on_impact := func(contact: ProjectileSystem.Contact, _info: HitInfo) -> void: landings.append(contact.point)
	ProjectileSystem.events.impact.connect(on_impact)
	var units: Array[Unit] = [archer, target]
	for i: int in 3000:
		fx.step(units, 1)
		if i % 120 == 0:
			archer.ranged.set_ammo(&"arrow", 30)
	ProjectileSystem.events.impact.disconnect(on_impact)
	var near: int = landings.filter(func(point: Vector3) -> bool: return point.distance_to(target.global_position) < 8.0).size()
	check(pitches.size() >= 4, "it shoots at 100 m (%d arrows)" % pitches.size())
	if not pitches.is_empty():
		var data := archer.equipment.active_ranged()
		var low_sights := unit_zeroing(archer, data)
		check(pitches[0] > low_sights + 0.02, "the arrow leaves higher than the sights alone give for 28 m: the AI raises the bow (%.3f rad against %.3f)" % [pitches[0], low_sights])
	check(near >= maxi(2, landings.size() * 2 / 3), "and the arrows land around it, within 8 m (%d of %d)" % [near, landings.size()])
	_free(units)
	return true


func unit_zeroing(unit: Unit, data: RangedWeaponData) -> float:
	return unit.ranged.zeroing_pitch(data, data.speed_at(1.0))


func test_an_archer_who_must_back_off_lets_the_string_go_instead_of_holding_the_draw() -> bool:
	var origin := _origin()
	var pair := _archer(origin, _preset("hard"), 31)
	var archer: Unit = pair[0]
	var target := _dummy(origin + Vector3(0.0, 0.0, -35.0))
	var units: Array[Unit] = [archer, target]
	var ticks := 0
	while archer.ranged.state != UnitRanged.State.DRAWING and archer.ranged.state != UnitRanged.State.HELD and ticks < 900:
		fx.step(units, 1)
		ticks += 1
	check(archer.ranged.state == UnitRanged.State.DRAWING or archer.ranged.state == UnitRanged.State.HELD, "the archer has begun to draw (%d ticks)" % ticks)
	# The target jumps close: the archer has to back off.
	target.global_position = archer.global_position + Vector3(0.0, 0.0, -10.0)
	fx.step(units, 20)
	check(archer.ranged.state != UnitRanged.State.DRAWING and archer.ranged.state != UnitRanged.State.HELD, "twenty ticks later the string is not held any more (state %d)" % archer.ranged.state)
	_free(units)
	return true


func test_the_crossbowman_shoots_too() -> bool:
	var result := _fight(_preset("hard"), 6, 30.0, 2400, null, Unit.WeaponSlot.CROSSBOW)
	check(result["shots"] >= 3, "it shoots, reloads, shoots (%d bolts)" % result["shots"])
	check(result["hits"] >= 1, "and hits (%d of %d)" % [result["hits"], result["shots"]])
	return true


func test_a_shooter_pressed_by_a_target_backs_off_then_takes_the_sword_out() -> bool:
	var origin := _origin()
	var pair := _archer(origin, _preset("normal"), 7)
	var archer: Unit = pair[0]
	var target := _dummy(origin + Vector3(0.0, 0.0, -10.0))
	var units: Array[Unit] = [archer, target]
	var start := archer.global_position.distance_to(target.global_position)
	fx.step(units, 120)
	var later := archer.global_position.distance_to(target.global_position)
	check(later > start + 2.0, "it backs away from a target at 10 m (%.1f m, then %.1f m)" % [start, later])
	check_eq((pair[1] as RangedAIController).intent, RangedAIController.Intent.RETREAT, "its intent says so")
	# Right on top of it, the sword comes out.
	archer.global_position = origin + Vector3(0.0, 0.0, -target.global_position.z + 0.0)
	archer.global_position = target.global_position + Vector3(0.0, 0.0, 3.0)
	fx.step(units, 90)
	check_eq(archer.equipment.slot, Unit.WeaponSlot.SWORD, "pressed, it takes the sword out")
	_free(units)
	return true


func test_the_dispersion_follows_the_difficulty() -> bool:
	var sigmas: Dictionary = {}
	for name: String in ["easy", "normal", "hard"]:
		var difficulty := _preset(name)
		var errors: Array[Vector2] = []
		for seed_value: int in [11, 12]:
			var result := _fight(difficulty, seed_value, 36.0, 3600)
			errors.append_array(result["errors"])
		var sum := 0.0
		for e: Vector2 in errors:
			sum += e.x * e.x + e.y * e.y
		var sigma := sqrt(sum / (2.0 * maxf(1.0, errors.size())))
		sigmas[name] = rad_to_deg(sigma)
		check(errors.size() >= 20, "%s: enough shots to measure (%d)" % [name, errors.size()])
		check(sigmas[name] > difficulty.dispersion_degrees * 0.6 and sigmas[name] < difficulty.dispersion_degrees * 1.3, "%s: spread %.2f degrees for a setting of %.2f" % [name, sigmas[name], difficulty.dispersion_degrees])
	check(sigmas["easy"] > sigmas["normal"] and sigmas["normal"] > sigmas["hard"], "easy shoots wilder than normal, normal than hard (%s)" % [sigmas])
	return true


func test_a_better_shooter_hits_more_often() -> bool:
	var hits: Dictionary = {}
	for name: String in ["easy", "normal", "hard"]:
		var total := 0
		for seed_value: int in [21, 22]:
			total += int(_fight(_preset(name), seed_value, 40.0, 3600)["hits"])
		hits[name] = total
	check(hits["hard"] > hits["easy"], "hard hits more than easy (%s)" % [hits])
	check(hits["hard"] >= hits["normal"] and hits["normal"] >= hits["easy"], "in order (%s)" % [hits])
	return true


func test_the_same_seed_gives_the_same_shots_and_another_seed_does_not() -> bool:
	var first := _fight(_preset("normal"), 31, 36.0, 1500)
	var again := _fight(_preset("normal"), 31, 36.0, 1500)
	var other := _fight(_preset("normal"), 32, 36.0, 1500)
	check_eq(first["errors"], again["errors"], "same seed, same errors")
	check(first["errors"] != other["errors"], "another seed, other errors")
	check_eq(first["hits"], again["hits"], "same hits")
	return true


func test_it_leads_a_target_that_crosses() -> bool:
	var base := _preset("hard").duplicate() as RangedAIDifficulty
	base.dispersion_degrees = 0.2
	var results: Dictionary = {}
	for lead: float in [0.0, 1.0]:
		var difficulty := base.duplicate() as RangedAIDifficulty
		difficulty.lead_factor = lead
		var total := 0
		for seed_value: int in [41, 42]:
			var walker := ScriptedController.new().look(0, PI).move(0, Vector2(1.0, 0.0)).run(0, false)
			total += int(_fight(difficulty, seed_value, 30.0, 1800, walker)["hits"])
		results[lead] = total
	check(results[1.0] > results[0.0], "leading hits a walking target more often (%s)" % [results])
	return true


# --- The swordsman against a shooter -----------------------------------------------------------------------

func _swordsman_fight(guard_chance: float, seed_value: int) -> Dictionary:
	var origin := _origin()
	var pair := _archer(origin, _preset("hard"), seed_value)
	var archer: Unit = pair[0]
	var archer_ai: RangedAIController = pair[1]
	archer_ai.difficulty = _preset("hard").duplicate() as RangedAIDifficulty
	archer_ai.difficulty.pressed_distance = 0.5 # it stays at the bow
	archer_ai.difficulty.min_distance = 1.0
	archer_ai.difficulty.preferred_distance = 40.0
	archer_ai.difficulty.max_distance = 80.0
	var swordsman_ai := DuelAIController.new()
	var difficulty := (load("res://game/data/ai/duel_ai_hard.tres") as DuelAIDifficulty).duplicate() as DuelAIDifficulty
	difficulty.arrow_guard_chance = guard_chance
	swordsman_ai.difficulty = difficulty
	swordsman_ai.rng_seed = seed_value
	var swordsman := fx.spawn(origin + Vector3(0.0, 0.0, -60.0), PI, 900, swordsman_ai, 1, _tough())
	var result := {"wounds": 0, "blocked": 0, "guard_at_impact": 0}
	swordsman.hit_received.connect(func(info: HitInfo) -> void:
		if info.projectile and not info.blocked:
			result["wounds"] += 1)
	swordsman.blocked.connect(func(info: HitInfo) -> void:
		if info.projectile:
			result["blocked"] += 1)
	var units: Array[Unit] = [archer, swordsman]
	var closest := 1000.0
	for i: int in 1500:
		fx.step(units, 1)
		if i % 100 == 0:
			archer.ranged.set_ammo(&"arrow", 30)
		closest = minf(closest, archer.global_position.distance_to(swordsman.global_position))
	result["closest"] = closest
	_free(units)
	return result


func test_the_swordsman_runs_at_the_archer_and_covers_himself_with_the_shield() -> bool:
	# An arrow takes a few seconds to nock and draw: several fights, so that the count of wounds means something.
	var covered := {"closest": 0.0, "blocked": 0, "wounds": 0}
	var careless := {"closest": 0.0, "blocked": 0, "wounds": 0}
	for seed_value: int in [51, 52, 53]:
		var with_guard := _swordsman_fight(1.0, seed_value)
		var without := _swordsman_fight(0.0, seed_value)
		covered["closest"] = maxf(covered["closest"], with_guard["closest"])
		careless["closest"] = maxf(careless["closest"], without["closest"])
		for key: String in ["blocked", "wounds"]:
			covered[key] += with_guard[key]
			careless[key] += without[key]
	check(covered["closest"] < 4.0, "he reaches the archer (%.1f m)" % covered["closest"])
	check(covered["blocked"] >= 1, "his shield stops arrows (%d)" % covered["blocked"])
	check(careless["blocked"] == 0 or careless["blocked"] < covered["blocked"], "without the reflex it stops fewer (%d against %d)" % [careless["blocked"], covered["blocked"]])
	check(careless["wounds"] > covered["wounds"], "and takes more wounds (%d against %d)" % [careless["wounds"], covered["wounds"]])
	return true
