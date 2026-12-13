extends TestSuite
## Phase 2b: arrows against the real mannequin (hit zones that sleep until a threat is near), at every animation level
## of detail, and what an arrow does to it: a reaction, or a death by the death profile.

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = false
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()
	ProjectileSystem.reset()


func _stats(health: float) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


## One archer and one mannequin 28 m away, at the given animation level for the target. `aim_pitch` picks the zone.
func _shoot(lod: int, health: float, aim_pitch: float) -> Dictionary:
	_lane += 1
	ProjectileSystem.reset()
	var origin := Vector3(1800.0, 0.0, 1500.0) # one fixed place: positions this far from 0 round differently from one lane to another
	var script := ScriptedController.new().look(0, 0.0, aim_pitch).attack(2, 110)
	var archer := fx.spawn(origin, 0.0, 10, script, 0, _stats(1.0e9))
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	archer.ranged.set_nocked(true)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -28.0), PI, 900, DummyController.new(), 1, _stats(health))
	var visual := target.visual as UnitVisual
	visual.set_animation_lod(lod)
	var units: Array[Unit] = [archer, target]
	var log: Array = []
	var started := CombatResolver.tick
	target.hit_received.connect(func(info: HitInfo) -> void: log.append(["hit", info.tick - started, snappedf(info.damage, 0.0001), info.zone, snappedf(info.impact_speed, 0.001)]))
	target.died.connect(func(info: HitInfo) -> void: log.append(["died", info.tick - started]))
	var flinches: Array[int] = [0]
	visual.flinched.connect(func(_reaction: HitReaction, _push: Vector3, _scale: float) -> void: flinches[0] += 1)
	fx.step(units, 200)
	var result := {"log": log, "flinches": flinches[0], "dead": visual.is_dead(), "stuck": ProjectileSystem.stuck.size(),
			"health": target.health_value, "ragdoll": false}
	# A corpse falls over a while after its death.
	for i: int in 160:
		await tree.physics_frame
		fx.step(units, 1)
	result["ragdoll"] = visual.is_ragdoll_active() or visual.is_dead()
	for unit: Unit in units:
		unit.free()
	return result


## The hit zones ride on the skeleton, whose pose is evaluated less often at the higher levels: the arrow meets them at
## the same tick, in the same zone, at the same speed to the millimetre per second; the damage (which follows the square of
## the speed) may differ in the fifth digit.
func _same_log(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i: int in a.size():
		var x: Array = a[i]
		var y: Array = b[i]
		if x.size() != y.size() or x[0] != y[0] or x[1] != y[1]:
			return false
		if x[0] == "hit" and (x[3] != y[3] or absf(x[4] - y[4]) > 0.002 or absf(x[2] - y[2]) > 0.001 * absf(x[2])):
			return false
	return true


func test_arrows_wake_the_hit_zones_at_every_animation_level() -> bool:
	var reference := {}
	for lod: int in [0, 1, 2]:
		var result := await _shoot(lod, 1.0e9, -0.0136)
		var log: Array = result["log"]
		var hits := log.filter(func(entry: Array) -> bool: return entry[0] == "hit")
		check_eq(hits.size(), 1, "animation level %d: the arrow hits the mannequin" % lod)
		check_eq(result["stuck"], 1, "animation level %d: and sticks in it" % lod)
		if lod == 0:
			reference = result
			check(not hits.is_empty() and hits[0][2] > 0.0, "it hurts (%s)" % [hits])
		else:
			check(_same_log(result["log"], reference["log"]), "animation level %d: the same wound at the same tick, zone and speed as at level 0 (%s against %s)" % [lod, result["log"], reference["log"]])
	return true


func test_the_zone_hit_follows_the_aim_on_the_mannequin() -> bool:
	var zones: Dictionary = {}
	for pitch: float in [0.0, -0.0136, -0.031]:
		var result := await _shoot(0, 1.0e9, pitch)
		var hits: Array = (result["log"] as Array).filter(func(entry: Array) -> bool: return entry[0] == "hit")
		if hits.is_empty():
			check(false, "an arrow aimed at pitch %.3f hits" % pitch)
		else:
			zones[pitch] = hits[0][3]
	check_eq(zones.get(0.0, -1), Unit.Zone.HEAD, "aimed at the head: the head")
	check_eq(zones.get(-0.0136, -1), Unit.Zone.TORSO, "aimed at the chest: the torso")
	check_eq(zones.get(-0.031, -1), Unit.Zone.LEGS, "aimed at the knees: the legs")
	return true


func test_a_wound_reacts_and_a_lethal_arrow_kills_by_the_death_profile() -> bool:
	var wounded := await _shoot(0, 1.0e9, -0.0136)
	check(wounded["flinches"] >= 1, "a wounded mannequin reacts to the arrow (%d reactions)" % wounded["flinches"])
	check(not wounded["dead"], "and lives")
	var lethal := await _shoot(0, 5.0, -0.0136)
	var log: Array = lethal["log"]
	check(log.any(func(entry: Array) -> bool: return entry[0] == "died"), "a lethal arrow kills (%s)" % [log])
	check(lethal["dead"], "the mannequin is dead and plays its death")
	check(lethal["ragdoll"], "and falls")
	for lod: int in [1, 2]:
		var other := await _shoot(lod, 5.0, -0.0136)
		check(_same_log(other["log"], log), "animation level %d: dies at the same tick" % lod)
		check(other["dead"], "animation level %d: and plays its death" % lod)
	return true
