extends TestSuite
## Deaths according to the fatal blow (docs/TECH.md §5.2): which variant a blow picks (the table of
## rules, on plain facts and on real units), how the corpse ends up lying (on its back after a blow
## from the front, on its belly after a blow from the back), and what must keep working (no NaN, the
## ragdoll cap, the freeze, the sword that falls).

const LIBRARY_PATH := "res://assets/animations/humanoid_v1.res"
const HEAD := 0
const TORSO := 1
const ARMS := 2
const LEGS := 3
const Sector = DeathRule.Sector

var fx: Phase2Fixture
var profile: DeathProfile
var _spot: int = 0
## Ticks every ragdoll of every batch of the suite took to lie down (see test_the_bodies_lie_down_in_a_realistic_time).
var _all_lay_ticks: Array[int] = []


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	profile = load("res://game/data/visual/death_profile.tres") as DeathProfile


func after_all() -> void:
	await fx.teardown()


func _origin() -> Vector3:
	_spot += 1
	return Vector3(-2500.0 + float(_spot) * 30.0, 0.0, 0.0)


func _stats(health: float) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


func _facts(sector: int, zone: int = TORSO, heavy: bool = false, moving: bool = false, seed_value: int = 0) -> DeathFacts:
	var facts := DeathFacts.new()
	facts.has_blow = true
	facts.sector = sector
	facts.zone = zone
	facts.heavy = heavy
	facts.moving = moving
	facts.seed_value = seed_value
	return facts


# --- The table of rules on plain facts --------------------------------------------------------------

func test_the_profile_is_complete() -> bool:
	check(profile != null, "death_profile.tres loads")
	if profile == null:
		return true
	check(profile.variants.size() >= 8, "at least 8 variants (%d)" % profile.variants.size())
	var library := load(LIBRARY_PATH) as AnimationLibrary
	var seen: Dictionary = {}
	for variant: DeathVariant in profile.variants:
		check(not seen.has(variant.id), "variant id %s is unique" % variant.id)
		seen[variant.id] = true
		check(library.has_animation(variant.clip), "%s plays a clip of the library (%s)" % [variant.id, variant.clip])
		if library.has_animation(variant.clip):
			var length: float = library.get_animation(variant.clip).length
			check(variant.ragdoll_at > 0.0 and variant.ragdoll_at < length, "%s hands over to the ragdoll inside its clip (%.2f of %.2f s)" % [variant.id, variant.ragdoll_at, length])
		check(variant.push_scale > 0.0 and variant.impact_share >= 0.0 and variant.impact_share <= 1.0, "%s has a sane push" % variant.id)
	check(profile.variant(profile.fallback) != null, "the fallback variant exists")
	for rule: DeathRule in profile.rules:
		for id: StringName in rule.variants:
			check(profile.variant(id) != null, "a rule names a variant that exists (%s)" % id)
	check(profile.clips().size() >= 8, "at least 8 different clips (%d)" % profile.clips().size())
	# The last rule accepts everything: whatever the facts, something is chosen.
	for sector: int in [Sector.FRONT, Sector.BACK, Sector.LEFT, Sector.RIGHT]:
		for zone: int in [HEAD, TORSO, ARMS, LEGS]:
			for heavy: bool in [false, true]:
				for moving: bool in [false, true]:
					check(profile.choose(_facts(sector, zone, heavy, moving)) != null, "a variant for sector %d zone %d heavy %s moving %s" % [sector, zone, heavy, moving])
	return true


func test_the_variant_follows_the_direction_of_the_blow() -> bool:
	var light := {Sector.FRONT: &"from_front", Sector.BACK: &"from_back", Sector.LEFT: &"from_left", Sector.RIGHT: &"from_right"}
	var heavy := {Sector.FRONT: &"heavy_front", Sector.BACK: &"heavy_back", Sector.LEFT: &"heavy_left", Sector.RIGHT: &"heavy_right"}
	for sector: int in light:
		check_eq(profile.choose(_facts(sector, TORSO, false)).id, light[sector], "light torso blow, sector %d" % sector)
		check_eq(profile.choose(_facts(sector, ARMS, false)).id, light[sector], "light arm blow, sector %d" % sector)
		check_eq(profile.choose(_facts(sector, TORSO, true)).id, heavy[sector], "heavy torso blow, sector %d" % sector)
	# The sides share the clips but a heavy blow shoves harder and hands over sooner.
	check(profile.variant(&"heavy_left").push_scale > profile.variant(&"from_left").push_scale, "a heavy blow from the left shoves harder")
	check(profile.variant(&"heavy_left").ragdoll_at < profile.variant(&"from_left").ragdoll_at, "...and hands over sooner")
	return true


func test_the_variant_follows_the_zone_and_the_state() -> bool:
	for sector: int in [Sector.FRONT, Sector.BACK, Sector.LEFT, Sector.RIGHT]:
		check(String(profile.choose(_facts(sector, HEAD)).id).begins_with("head_"), "a head blow collapses the head (sector %d)" % sector)
		check(String(profile.choose(_facts(sector, HEAD, true)).id).begins_with("head_"), "...heavy or not (sector %d)" % sector)
		check(String(profile.choose(_facts(sector, LEGS)).id).begins_with("legs_"), "a legs blow drops the knees (sector %d)" % sector)
		check(String(profile.choose(_facts(sector, TORSO, false, true)).id).begins_with("run_"), "a runner keeps its momentum (sector %d)" % sector)
	# A runner hit on the legs or the head still dies by the zone (the more telling of the two).
	check(String(profile.choose(_facts(Sector.FRONT, LEGS, false, true)).id).begins_with("legs_"), "a runner hit on the legs falls on its knees")
	var none := DeathFacts.new() # kill(): no blow
	check_eq(profile.choose(none).id, &"collapse", "a death without a blow is a plain collapse")
	# Sides: the fall goes away from the blow.
	check_eq(profile.choose(_facts(Sector.LEFT, HEAD)).id, &"head_left", "head blow from the left")
	check_eq(profile.choose(_facts(Sector.RIGHT, HEAD)).id, &"head_right", "head blow from the right")
	check_eq(profile.choose(_facts(Sector.LEFT, LEGS)).id, &"legs_left", "legs blow from the left")
	check_eq(profile.choose(_facts(Sector.RIGHT, LEGS)).id, &"legs_right", "legs blow from the right")
	return true


func test_the_choice_is_deterministic_and_the_seed_varies_it() -> bool:
	var ids: Dictionary = {}
	for seed_value: int in 20:
		var a := profile.choose(_facts(Sector.FRONT, TORSO, false, true, seed_value))
		var b := profile.choose(_facts(Sector.FRONT, TORSO, false, true, seed_value))
		check_eq(a.id, b.id, "same facts, same variant (seed %d)" % seed_value)
		ids[a.id] = true
	check(ids.size() >= 2, "the seed picks among the equivalent variants (%s)" % [ids.keys()])
	var push := Vector3(0, 0, 1)
	check_eq(profile.varied_push(push, 7), profile.varied_push(push, 7), "the fine variation of a push is seeded")
	var lengths: Array[float] = []
	for seed_value: int in 30:
		var varied: Vector3 = profile.varied_push(push, seed_value)
		lengths.append(varied.length())
		check(varied.length() >= 1.0 - profile.push_scale_jitter - 0.001 and varied.length() <= 1.0 + profile.push_scale_jitter + 0.001, "the push stays within its scale jitter")
		check(rad_to_deg(varied.angle_to(push)) <= profile.push_yaw_jitter_degrees + 0.01, "...and its angle jitter")
	check(lengths.max() - lengths.min() > 0.05, "different seeds give different pushes")
	# The seed of a real blow is a function of the unit and of the tick, never of a random generator.
	check_eq(hash([5, 100]), hash([5, 100]), "hash of (unit, tick) is stable")
	return true


func test_sectors_are_read_from_the_facing_of_the_victim() -> bool:
	# The victim looks along -Z (yaw 0); a blow pushes the body away from the attacker.
	check_eq(profile.sector_of(Vector3(0, 0, 1), 0.0), Sector.FRONT, "attacker ahead (push towards +Z)")
	check_eq(profile.sector_of(Vector3(0, 0, -1), 0.0), Sector.BACK, "attacker behind")
	check_eq(profile.sector_of(Vector3(1, 0, 0), 0.0), Sector.LEFT, "attacker on the left (-X) pushes towards +X")
	check_eq(profile.sector_of(Vector3(-1, 0, 0), 0.0), Sector.RIGHT, "attacker on the right")
	# Turn the victim: the same world blow reads differently.
	check_eq(profile.sector_of(Vector3(0, 0, 1), PI), Sector.BACK, "victim turned around: the same blow now hits its back")
	var quarter: int = profile.sector_of(Vector3(0, 0, 1), PI * 0.5)
	check(quarter == Sector.LEFT or quarter == Sector.RIGHT, "a quarter turn gives a side")
	# A sweeping slash bends the push towards the side it sweeps to, a vertical chop does not.
	var swept: Vector3 = profile.push_direction(Vector3(1, 0, 0), Vector3(0, 0, 1))
	check(swept.x > 0.3 and swept.z > 0.3, "blade sweeping to +X from an attacker at -Z pushes diagonally")
	var chop: Vector3 = profile.push_direction(Vector3(0.0, -1.0, 0.05), Vector3(0, 0, 1))
	check(chop.distance_to(Vector3(0, 0, 1)) < 0.01, "a vertical chop pushes straight away from the attacker")
	check_eq(profile.push_direction(Vector3.ZERO, Vector3.ZERO), Vector3.ZERO, "no attacker, no sweep: no push")
	return true


# --- Real units ------------------------------------------------------------------------------------

## A victim facing -Z and an attacker `offset` away from it; the lethal blow lands at once.
func _die(offset: Vector3, zone: int, kind: int, point_height: float = 1.2) -> Array:
	var origin := _origin()
	var victim := fx.spawn(origin, 0.0, 400 + _spot, null, 0, _stats(10.0), false)
	var attacker := fx.spawn(origin + offset, DemoStage.yaw_towards(origin + offset, origin), 600 + _spot, null, 1, _stats(1000.0), false)
	await fx.run_ticks(3)
	victim.combat.receive_hit(attacker, zone, origin + Vector3.UP * point_height, (origin - attacker.global_position).normalized(), kind, 0, attacker.equipment.weapon)
	await fx.run_ticks(2)
	return [victim, attacker]


func test_real_blows_pick_the_variant_of_their_direction() -> bool:
	var cases: Array = [
		[Vector3(0, 0, -1.2), TORSO, Unit.AttackKind.LIGHT, &"from_front"],
		[Vector3(0, 0, 1.2), TORSO, Unit.AttackKind.LIGHT, &"from_back"],
		[Vector3(-1.2, 0, 0), TORSO, Unit.AttackKind.LIGHT, &"from_left"],
		[Vector3(1.2, 0, 0), TORSO, Unit.AttackKind.LIGHT, &"from_right"],
		[Vector3(0, 0, -1.2), TORSO, Unit.AttackKind.HEAVY, &"heavy_front"],
		[Vector3(0, 0, 1.2), TORSO, Unit.AttackKind.HEAVY, &"heavy_back"],
		[Vector3(0, 0, -1.2), LEGS, Unit.AttackKind.LIGHT, &"legs_"],
		[Vector3(0, 0, -1.2), HEAD, Unit.AttackKind.LIGHT, &"head_"],
	]
	for row: Array in cases:
		var pair: Array = await _die(row[0], row[1], row[2], 0.4 if row[1] == LEGS else 1.2)
		var victim: Unit = pair[0]
		var visual := victim.visual as UnitVisual
		var id := String(visual.death_variant().id)
		check(id == String(row[3]) or (String(row[3]).ends_with("_") and id.begins_with(String(row[3]))), "blow from %s, zone %d, kind %d -> %s (wanted %s)" % [row[0], row[1], row[2], id, row[3]])
		check_eq(visual.current_state(), &"Death", "the death clip plays")
		check(visual.death_facts().has_blow, "the facts remember there was a blow")
		(pair[1] as Unit).free()
		victim.free()
		await fx.run_ticks(2)
	return true


func test_the_impact_bone_is_the_one_that_was_hit() -> bool:
	for row: Array in [[1.65, [&"Head"]], [1.2, [&"Chest", &"Spine"]], [0.35, [&"LeftLowerLeg", &"RightLowerLeg", &"LeftUpperLeg", &"RightUpperLeg", &"LeftFoot", &"RightFoot"]]]:
		var pair: Array = await _die(Vector3(0, 0, -1.2), TORSO, Unit.AttackKind.LIGHT, row[0])
		var visual := (pair[0] as Unit).visual as UnitVisual
		check(visual.impact_bone() in row[1], "a blow at %.2f m hits %s (wanted one of %s)" % [row[0], visual.impact_bone(), row[1]])
		(pair[1] as Unit).free()
		(pair[0] as Unit).free()
		await fx.run_ticks(2)
	return true


func test_a_death_without_a_blow_collapses() -> bool:
	var origin := _origin()
	var victim := fx.spawn(origin, 0.0, 700, null, 0, _stats(10.0), false)
	await fx.run_ticks(3)
	victim.combat.kill()
	await fx.run_ticks(2)
	var visual := victim.visual as UnitVisual
	check_eq(visual.death_variant().id, &"collapse", "kill() plays the plain collapse")
	await fx.run_ticks(180)
	check(visual.global_position.is_finite(), "it ends without NaN")
	victim.free()
	return true


# --- How the corpse lies ---------------------------------------------------------------------------

## Where the front of the body points in the world once the ragdoll rests: +1 = up (lying on the
## back), -1 = down (on the belly). Measured on the hips, against their rest orientation.
func _belly_y(visual: UnitVisual, bone_name: String = "Hips") -> float:
	var skeleton := visual.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var hips: int = skeleton.find_bone(bone_name)
	var turned: Basis = skeleton.get_bone_global_pose(hips).basis * skeleton.get_bone_global_rest(hips).basis.inverse()
	return (skeleton.global_basis * turned * Vector3(0, 0, 1)).y


## Kills `count` victims one after the other, from `offset` with `kind`, and returns what the ragdolls
## look like once they lie: [belly_y of each, any non-finite value, all frozen].
##
## The death of a unit is a function of its id and of the global tick of the blow (`hash([unit_id, tick])`
## picks the variant and the push), and a ragdoll is a chaotic system: how long a body takes to lie down
## goes from 100 to over 390 ticks depending on that seed (a body can balance on a knee or a foot for
## seconds and then topple). Two things followed from that when this batch ran the blow at whatever tick the
## earlier suites had reached and then looked at a fixed 420 ticks: a seed whose body took more than 360
## ticks (a rest of 60 ticks is needed after the last move) failed the suite, and which seed it was depended
## on how many ticks the earlier suites had used (so it came and went). Now every batch starts a new game
## at `start_tick` (the seed no longer depends on the other suites) and waits until every corpse lies,
## for at most what the game itself guarantees: `ragdoll_max_time`, after which the ragdoll is frozen.
func _batch(offset: Vector3, kind: int, count: int, zone: int = TORSO, start_tick: int = 0) -> Dictionary:
	CombatResolver.new_game()
	CombatResolver.tick = start_tick
	var victims: Array[Unit] = []
	var attackers: Array[Unit] = []
	for i: int in count:
		var origin := _origin()
		victims.append(fx.spawn(origin, 0.0, 800 + _spot, null, 0, _stats(10.0), false))
		var visual := victims[-1].visual as UnitVisual
		visual.tuning = visual.tuning.duplicate()
		visual.tuning.ragdoll_freeze_after = 1.0 # the default 6 s would need a very long test
		attackers.append(fx.spawn(origin + offset, 0.0, 900 + _spot, null, 1, _stats(1000.0), false))
	await fx.run_ticks(3)
	var starts: Array[Vector3] = []
	for victim: Unit in victims:
		starts.append(_hips_world(victim.visual as UnitVisual))
	for i: int in count:
		var victim := victims[i]
		var attacker := attackers[i]
		victim.combat.receive_hit(attacker, zone, victim.global_position + Vector3.UP * 1.2, (victim.global_position - attacker.global_position).normalized(), kind, 0, attacker.equipment.weapon)
	var max_ticks: int = int(ceil((victims[0].visual as UnitVisual).tuning.ragdoll_max_time * 60.0)) # the game freezes by force here
	var cap: int = max_ticks + 120 # the longest ragdoll, plus the fall that precedes it
	var waited: int = 0
	while waited < cap:
		await fx.run_ticks(6)
		waited += 6
		if victims.all(func(unit: Unit) -> bool: return (unit.visual as UnitVisual).is_corpse_settled()):
			break
	await fx.run_ticks(6)
	var result := {"belly": [], "away": [], "finite": true, "settled": true, "low": true, "lay_ticks": [], "why": ""}
	var away_direction := Vector3(-offset.x, 0.0, -offset.z).normalized()
	for i: int in count:
		var victim := victims[i]
		var visual := victim.visual as UnitVisual
		var moved: Vector3 = _hips_world(visual) - starts[i]
		result["away"].append(moved.dot(away_direction))
		result["belly"].append(_belly_y(visual))
		result["finite"] = result["finite"] and victim.global_position.is_finite() and is_finite(_belly_y(visual))
		# Frozen BY REST: the game also freezes any ragdoll by force at `ragdoll_max_time`, which would make a body that
		# never rests look settled (the mutation "never at rest" passed the first version of this test).
		var forced: bool = visual._ragdoll_ticks >= max_ticks
		var lies: bool = visual.is_corpse_settled() and not forced
		result["settled"] = result["settled"] and lies
		result["lay_ticks"].append(visual._ragdoll_ticks)
		_all_lay_ticks.append(visual._ragdoll_ticks)
		if not lies:
			result["why"] += " [corpse %d: ragdoll %d, %d ticks simulated (forced at %d), %d at rest, speed %.3f]" % [i, visual._ragdoll, visual._ragdoll_ticks, max_ticks, visual._rest_ticks, visual.ragdoll_max_speed()]
	for unit: Unit in victims + attackers:
		unit.free()
	await fx.run_ticks(2)
	return result


func _hips_world(visual: UnitVisual) -> Vector3:
	var skeleton := visual.find_child("GeneralSkeleton", true, false) as Skeleton3D
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Hips")).origin


func _share(values: Array, predicate: Callable) -> float:
	var count: int = 0
	for value: float in values:
		if predicate.call(value):
			count += 1
	return float(count) / maxf(1.0, float(values.size()))


func test_a_blow_from_the_front_lays_the_body_on_its_back() -> bool:
	for kind: int in [Unit.AttackKind.LIGHT, Unit.AttackKind.HEAVY]:
		var result: Dictionary = await _batch(Vector3(0, 0, -1.2), kind, 10)
		var share: float = _share(result["belly"], func(y: float) -> bool: return y > 0.25)
		check(share >= 0.7, "blow from the front (kind %d): %.0f%% of the corpses lie on their back (belly.y %s)" % [kind, share * 100.0, _fmt(result["belly"])])
		check(result["finite"], "no NaN (front, kind %d)" % kind)
		check(result["settled"], "every corpse ends frozen (front, kind %d)%s" % [kind, result["why"]])
	return true


func test_a_blow_from_the_back_lays_the_body_on_its_belly() -> bool:
	for kind: int in [Unit.AttackKind.LIGHT, Unit.AttackKind.HEAVY]:
		var result: Dictionary = await _batch(Vector3(0, 0, 1.2), kind, 10)
		var share: float = _share(result["belly"], func(y: float) -> bool: return y < -0.25)
		check(share >= 0.7, "blow from the back (kind %d): %.0f%% of the corpses lie on their belly (belly.y %s)" % [kind, share * 100.0, _fmt(result["belly"])])
		check(result["finite"], "no NaN (back, kind %d)" % kind)
		check(result["settled"], "every corpse ends frozen (back, kind %d)%s" % [kind, result["why"]])
	return true


func test_the_body_falls_away_from_the_attacker() -> bool:
	# Whatever the variant (the head blow from the left plays the clip "falls left"): the corpse ends up
	# farther from the attacker than it started, along the line attacker -> victim.
	var cases: Array = [
		["front", Vector3(0, 0, -1.2), TORSO, Unit.AttackKind.LIGHT], ["back", Vector3(0, 0, 1.2), TORSO, Unit.AttackKind.LIGHT],
		["left", Vector3(-1.2, 0, 0), TORSO, Unit.AttackKind.LIGHT], ["right", Vector3(1.2, 0, 0), TORSO, Unit.AttackKind.LIGHT],
		["head from the left", Vector3(-1.2, 0, 0), HEAD, Unit.AttackKind.LIGHT], ["head from the right", Vector3(1.2, 0, 0), HEAD, Unit.AttackKind.LIGHT],
		["legs from the left", Vector3(-1.2, 0, 0), LEGS, Unit.AttackKind.LIGHT], ["legs from the right", Vector3(1.2, 0, 0), LEGS, Unit.AttackKind.LIGHT],
		["heavy left", Vector3(-1.2, 0, 0), TORSO, Unit.AttackKind.HEAVY], ["heavy right", Vector3(1.2, 0, 0), TORSO, Unit.AttackKind.HEAVY],
	]
	for row: Array in cases:
		var result: Dictionary = await _batch(row[1], row[3], 6, row[2])
		var share: float = _share(result["away"], func(d: float) -> bool: return d > 0.1)
		check(share >= 0.8, "%s: %.0f%% of the bodies end up farther from the attacker (%s)" % [row[0], share * 100.0, _fmt(result["away"])])
	return true


## The seed that failed the suite on 14/12/2026 (the blow at tick 14068, victims 119 to 124 of the suite, the
## attacker on the right): one of the six bodies took 396 ticks to lie down, the window of the old test was 420
## and a rest of 60 ticks is needed. Found by running the suite alone with the global tick moved by 7428
## (`CombatResolver.tick`), which reproduced it to the tick: no other suite, no leaked ragdoll and no real
## time was involved (`_active_ragdolls` held only that corpse).
const SLOW_SEED_SPOT: int = 118
const SLOW_SEED_TICK: int = 14065


func test_a_corpse_that_topples_late_still_ends_frozen() -> bool:
	_spot = SLOW_SEED_SPOT
	var first: Dictionary = await _batch(Vector3(1.2, 0, 0), Unit.AttackKind.LIGHT, 6, TORSO, SLOW_SEED_TICK)
	var lay_ticks: Array = first["lay_ticks"]
	lay_ticks.sort()
	print("  slow seed: bodies lay down after %s ticks" % [lay_ticks])
	check(first["settled"], "every corpse of the slow seed ends frozen%s" % first["why"])
	check(first["finite"], "no NaN with the slow seed")
	# The same seed twice gives the same bodies to the tick: nothing in the death depends on the real time or
	# on what ran before.
	_spot = SLOW_SEED_SPOT
	var second: Dictionary = await _batch(Vector3(1.2, 0, 0), Unit.AttackKind.LIGHT, 6, TORSO, SLOW_SEED_TICK)
	var again: Array = second["lay_ticks"]
	again.sort()
	check_eq(again, lay_ticks, "the same seed lays the bodies down after the same number of ticks")
	var ragdoll_cap: float = profile_tuning_max_time()
	check(lay_ticks.back() < int(ceil(ragdoll_cap * 60.0)), "and none is frozen by force at ragdoll_max_time (%.0f s): each came to rest" % ragdoll_cap)
	return true


func profile_tuning_max_time() -> float:
	return (load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning).ragdoll_max_time


func test_blows_from_the_sides_finish_without_nan() -> bool:
	for offset: Vector3 in [Vector3(-1.2, 0, 0), Vector3(1.2, 0, 0)]:
		var result: Dictionary = await _batch(offset, Unit.AttackKind.LIGHT, 6)
		check(result["finite"], "no NaN (side %s)" % offset)
		check(result["settled"], "every corpse ends frozen (side %s)%s" % [offset, result["why"]])
	for zone: int in [HEAD, LEGS]:
		var result: Dictionary = await _batch(Vector3(0, 0, -1.2), Unit.AttackKind.LIGHT, 6, zone)
		check(result["finite"], "no NaN (zone %d)" % zone)
		check(result["settled"], "every corpse ends frozen (zone %d)%s" % [zone, result["why"]])
	return true


func _fmt(values: Array) -> String:
	var parts: PackedStringArray = []
	for value: float in values:
		parts.append("%.1f" % value)
	return ",".join(parts)


# --- Robustness: badly filled profile, second blow, capped push, what counts as running -----------------

func test_a_profile_without_its_fallback_still_gives_a_death() -> bool:
	var broken := DeathProfile.new()
	broken.fallback = &"nothing_of_that_name"
	check(not broken.is_complete(), "an empty profile is reported as incomplete")
	var variant := broken.choose(_facts(Sector.FRONT))
	check(variant != null, "the choice never returns null")
	check_eq(variant.clip, &"death_collapse", "...it is a plain collapse")
	check(broken.clips().has("death_collapse"), "...whose clip is in the list the animation tree is built from")
	var half := load("res://game/data/visual/death_profile.tres").duplicate() as DeathProfile
	half.fallback = &"nothing_of_that_name"
	check(half.choose(DeathFacts.new()) != null, "a profile with a wrong fallback name does not crash a death without a blow")
	check(profile.is_complete(), "the profile of the game is complete")
	return true


func test_a_second_blow_after_died_does_not_change_the_push() -> bool:
	var pair: Array = await _die(Vector3(0, 0, -1.2), TORSO, Unit.AttackKind.LIGHT)
	var victim: Unit = pair[0]
	var visual := victim.visual as UnitVisual
	var chosen: Vector3 = visual.death_impulse()
	check(chosen.length() > 0.0, "the fatal blow chose a push")
	var again := HitInfo.new()
	again.attacker = pair[1]
	again.target = victim
	again.direction = Vector3(1, 0, 0)
	victim.hit_received.emit(again) # a corpse struck again, from another side
	check_eq(visual.death_impulse(), chosen, "a blow after `died` leaves the push alone")
	(pair[1] as Unit).free()
	victim.free()
	return true


## Kills one victim per ragdoll bone with a heavy blow from the side landing on that bone, and returns what
## the bodies were doing right when the ragdoll started: {bone: [impact speed, fastest body]}.
func _heavy_blow_on_each_bone(cap: float) -> Dictionary:
	var victims: Dictionary = {}
	var record: Dictionary = {}
	var bones: Array[StringName] = []
	for body: RagdollBodyData in (load("res://game/data/visual/ragdoll_humanoid.tres") as RagdollProfile).bodies:
		bones.append(body.bone)
	var attackers: Array[Unit] = []
	for bone: StringName in bones:
		var origin := _origin()
		var victim := fx.spawn(origin, 0.0, 1000 + _spot, null, 0, _stats(10.0), false)
		var attacker := fx.spawn(origin + Vector3(1.2, 0, 0), DemoStage.yaw_towards(origin + Vector3(1.2, 0, 0), origin), 1100 + _spot, null, 1, _stats(1000.0), false)
		var visual := victim.visual as UnitVisual
		visual.tuning = visual.tuning.duplicate()
		visual.tuning.death_impact_max_speed = cap
		victims[bone] = victim
		attackers.append(attacker)
		record[bone] = [0.0, 0.0]
		visual.ragdoll_started.connect(func() -> void:
			var fastest: float = 0.0
			for body: PhysicalBone3D in visual.ragdoll_bodies():
				fastest = maxf(fastest, PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY).length())
			record[bone] = [visual.impact_speed(), fastest])
	await fx.run_ticks(3)
	for i: int in bones.size():
		var victim: Unit = victims[bones[i]]
		var visual := victim.visual as UnitVisual
		var skeleton := visual.find_child("GeneralSkeleton", true, false) as Skeleton3D
		var at: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(String(bones[i]))).origin
		victim.combat.receive_hit(attackers[i], TORSO, at, Vector3(-1, 0, 0), Unit.AttackKind.HEAVY, 0, attackers[i].equipment.weapon)
	await fx.run_ticks(70)
	for unit: Unit in attackers:
		unit.free()
	for bone: StringName in victims:
		(victims[bone] as Unit).free()
	await fx.run_ticks(2)
	return record


func test_the_push_on_the_bone_that_was_hit_is_capped() -> bool:
	var tuning := load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning
	var cap: float = tuning.death_impact_max_speed
	var loose: Dictionary = await _heavy_blow_on_each_bone(1000.0)
	var capped: Dictionary = await _heavy_blow_on_each_bone(cap)
	var loosest: float = 0.0
	var fastest_capped: float = 0.0
	for bone: StringName in capped:
		check((capped[bone][0] as float) <= cap + 0.001, "%s: the push changes its speed by at most %.1f m/s (%.2f)" % [bone, cap, capped[bone][0]])
		loosest = maxf(loosest, loose[bone][0])
		fastest_capped = maxf(fastest_capped, capped[bone][1])
		check((capped[bone][1] as float) < tuning.death_inherit_max_speed + cap + 2.0, "%s: no body is flung (%.1f m/s)" % [bone, capped[bone][1]])
	check(loosest > cap * 1.5, "without the cap a light bone is flung (%.1f m/s): the test does exercise the cap" % loosest)
	check(fastest_capped < 14.0, "with the cap no body goes over 14 m/s right after the push (%.1f)" % fastest_capped)
	return true


func test_only_the_speed_on_the_ground_makes_a_victim_run() -> bool:
	# Standing still in the middle of its own swing: the blow decides, not the swing.
	var origin := _origin()
	var swinging := fx.spawn(origin, 0.0, 1300, ScriptedController.new().attack(5), 0, _stats(10.0), false)
	var attacker := fx.spawn(origin + Vector3(0, 0, -1.2), 0.0, 1301, null, 1, _stats(1000.0), false)
	await fx.run_ticks(14)
	check(swinging.combat_state == Unit.CombatState.WINDUP or swinging.combat_state == Unit.CombatState.ACTIVE, "the victim is in the middle of its swing")
	swinging.combat.receive_hit(attacker, TORSO, origin + Vector3.UP * 1.2, Vector3(0, 0, 1), Unit.AttackKind.LIGHT, 0, attacker.equipment.weapon)
	await fx.run_ticks(2)
	var visual := swinging.visual as UnitVisual
	check(not visual.death_facts().moving, "a fighter at a standstill is not running")
	check(not String(visual.death_variant().id).begins_with("run_"), "...it does not tumble like a runner (%s)" % visual.death_variant().id)
	attacker.free()
	swinging.free()
	# A runner is.
	origin = _origin()
	var runner := fx.spawn(origin, 0.0, 1302, ScriptedController.new().move(0, Vector2(0.0, 1.0)).run(0, true), 0, _stats(10.0), false)
	var slayer := fx.spawn(origin + Vector3(0, 0, -30), 0.0, 1303, null, 1, _stats(1000.0), false)
	await fx.run_ticks(50)
	runner.combat.receive_hit(slayer, TORSO, runner.global_position + Vector3.UP * 1.2, Vector3(0, 0, 1), Unit.AttackKind.LIGHT, 0, slayer.equipment.weapon)
	await fx.run_ticks(2)
	var runner_visual := runner.visual as UnitVisual
	check(runner_visual.death_facts().moving, "a runner is running")
	check(String(runner_visual.death_variant().id).begins_with("run_"), "...and keeps its momentum (%s)" % runner_visual.death_variant().id)
	slayer.free()
	runner.free()
	return true


## Last test of the suite (the methods run in the order they are written). A body that never rests is frozen by
## force at `ragdoll_max_time` (840 ticks), so "every corpse is frozen" alone cannot see a ragdoll that stopped
## coming to rest. The distribution measured on 1 600 corpses of the same blows (14/12/2026: median 150 ticks,
## p90 192, p99 264, max 318): 90 % must lie in under 300 ticks, with room for the slow seed of this suite
## (396-402 ticks) and the balancing bodies of other seeds, and none may be forced.
func test_the_bodies_lie_down_in_a_realistic_time() -> bool:
	var lying: Array[int] = _all_lay_ticks.filter(func(ticks: int) -> bool: return ticks > 0)
	check(lying.size() >= 100, "enough ragdolls were measured (%d)" % lying.size())
	var quick: int = lying.filter(func(ticks: int) -> bool: return ticks < 300).size()
	var share: float = float(quick) / maxf(1.0, float(lying.size()))
	var forced: int = lying.filter(func(ticks: int) -> bool: return ticks >= int(ceil(profile_tuning_max_time() * 60.0))).size()
	lying.sort()
	print("  lay-down times of %d ragdolls: median %d, p90 %d, max %d ticks; %.0f%% under 300" % [lying.size(), lying[lying.size() / 2], lying[lying.size() * 9 / 10], lying[-1], share * 100.0])
	check(share >= 0.9, "90 %% of the bodies lie down in under 300 ticks (%.0f%%)" % (share * 100.0))
	check_eq(forced, 0, "no body is frozen by force")
	return true
