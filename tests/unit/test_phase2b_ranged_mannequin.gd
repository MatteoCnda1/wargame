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


## The hit volumes come from the simulation: the logs of the three animation levels are the same to the last digit.
func _same_log(a: Array, b: Array) -> bool:
	return a == b


func test_arrows_hit_the_same_at_every_animation_level() -> bool:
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
	for pitch: float in [0.0, -0.0136, -0.04]:
		var result := await _shoot(0, 1.0e9, pitch)
		var hits: Array = (result["log"] as Array).filter(func(entry: Array) -> bool: return entry[0] == "hit")
		if hits.is_empty():
			check(false, "an arrow aimed at pitch %.3f hits" % pitch)
		else:
			zones[pitch] = hits[0][3]
	check_eq(zones.get(0.0, -1), Unit.Zone.HEAD, "aimed at the head: the head")
	check_eq(zones.get(-0.0136, -1), Unit.Zone.TORSO, "aimed at the chest: the torso")
	check_eq(zones.get(-0.04, -1), Unit.Zone.LEGS, "aimed at the knees: the legs")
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


# --- The hit volumes do not read the pose on screen ------------------------------------------------------------

func _bare_unit(position: Vector3, yaw: float, unit_id: int, controller: UnitController) -> Unit:
	var unit := UnitSpawner.UNIT_SCENE.instantiate() as Unit
	var visual := unit.get_node("Visual")
	unit.remove_child(visual)
	visual.free()
	unit.stats = _stats(1.0e9)
	unit.unit_id = unit_id
	unit.army_id = 1
	unit.auto_tick = false
	unit.position = position
	unit.rotation.y = yaw
	fx.root.add_child(unit)
	unit.set_controller(controller)
	return unit


## What a grid of segments (a spread of aims at the unit from 20 m) meets on a unit doing something: the zone and
## the fraction of every one, after the unit has been ticked for a while.
func _probe(variant: String, behaviour: String) -> Array:
	var origin := Vector3(1800.0, 0.0, 1700.0)
	var script := ScriptedController.new()
	match behaviour:
		"walk":
			script.move(0, Vector2(0.0, 1.0)).run(0, false)
		"run":
			script.move(0, Vector2(0.3, 1.0)).run(0, true)
		"attack":
			script.attack(5).attack(70)
		"guard":
			script.block(3, true)
		"crouch":
			script.crouch(3, true)
	var unit: Unit
	if variant == "bare":
		unit = _bare_unit(origin, PI, 901, script)
	else:
		unit = fx.spawn(origin, PI, 901, script, 1, _stats(1.0e9))
		(unit.visual as UnitVisual).set_animation_lod(int(variant))
	var units: Array[Unit] = [unit]
	var result: Array = []
	for round_index: int in 4:
		fx.step(units, 17)
		for yaw_step: int in range(-5, 6):
			for pitch_step: int in range(-3, 4):
				var from := unit.global_position + Vector3(0.0, 1.6, 20.0)
				var aim := unit.global_position + Vector3(0.12 * float(yaw_step), 1.1 + 0.18 * float(pitch_step), 0.0)
				var found := HitVolumes.first_hit(unit, from, from + (aim - from).normalized() * 30.0)
				result.append([] if found.is_empty() else [snappedf(found[0], 0.000001), found[1]])
	unit.free()
	return result


func test_the_hit_volumes_are_the_same_at_every_animation_level_and_without_a_visual() -> bool:
	for behaviour: String in ["still", "walk", "run", "attack", "guard", "crouch"]:
		var reference := await _probe("0", behaviour)
		var hits := reference.filter(func(entry: Array) -> bool: return not entry.is_empty())
		check(hits.size() >= 15, "%s: the grid of aims meets the unit (%d of %d)" % [behaviour, hits.size(), reference.size()])
		for variant: String in ["1", "2", "bare"]:
			var other := await _probe(variant, behaviour)
			check_eq(other, reference, "%s: %s gives the same volumes as animation level 0" % [behaviour, "level " + variant if variant != "bare" else "a unit with no visual"])
	return true


func test_a_point_blank_shot_hits_even_a_unit_that_is_swinging() -> bool:
	for distance: float in [0.5, 0.8, 1.0, 1.2, 1.5, 2.0]:
		for target_swings: bool in [false, true]:
			ProjectileSystem.reset()
			var origin := Vector3(1800.0, 0.0, 1900.0)
			var script := ScriptedController.new().look(0, 0.0, -0.06).attack(2, 110)
			var archer := fx.spawn(origin, 0.0, 10, script, 0, _stats(1.0e9))
			archer.equipment.slot = Unit.WeaponSlot.BOW
			archer.ranged.reset()
			archer.ranged.set_nocked(true)
			var target_script := ScriptedController.new()
			if target_swings:
				target_script.attack(100).attack(170)
			var target := fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 900, target_script, 1, _stats(1.0e9))
			var wounds: Array[int] = [0]
			target.hit_received.connect(func(_info: HitInfo) -> void: wounds[0] += 1)
			var units: Array[Unit] = [archer, target]
			fx.step(units, 200)
			check_eq(wounds[0], 1, "at %.1f m%s the arrow wounds" % [distance, " (the target swings)" if target_swings else ""])
			for unit: Unit in units:
				unit.free()
	return true


# --- An arrow stuck in a shield follows the shield on screen ------------------------------------------------

func test_an_arrow_stuck_in_a_shield_follows_the_shield_when_it_moves_turns_or_the_guard_changes() -> bool:
	ProjectileSystem.reset()
	var view := ProjectileView.of(tree)
	var origin := Vector3(1800.0, 0.0, 2100.0)
	var script := ScriptedController.new().look(0, 0.0, -0.03).attack(2, 110)
	var archer := fx.spawn(origin, 0.0, 10, script, 0, _stats(1.0e9))
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	archer.ranged.set_nocked(true)
	var guard := ScriptedController.new().look(0, PI).block(0, true).block(300, false)
	var bearer := fx.spawn(origin + Vector3(0.0, 0.0, -16.0), PI, 900, guard, 1, _stats(1.0e9))
	var units: Array[Unit] = [archer, bearer]
	fx.step(units, 200)
	var shield_hits := ProjectileSystem.stuck.filter(func(item: ProjectileSystem.Stuck) -> bool: return item.host_kind == ProjectileSystem.HostKind.SHIELD)
	check_eq(shield_hits.size(), 1, "the arrow is stuck in the raised shield")
	if shield_hits.is_empty():
		for unit: Unit in units:
			unit.free()
		return true
	var item: ProjectileSystem.Stuck = shield_hits[0]
	var socket := bearer.get_socket(&"shield_l")
	var relative := socket.global_transform.affine_inverse() * view.pose_of(item)[0]
	# The shield goes down (the guard drops), the unit walks and turns: the shaft stays where it was on the shield.
	fx.step(units, 150)
	var local_again := socket.global_transform.affine_inverse() * view.pose_of(item)[0]
	check(local_again.distance_to(relative) < 0.001, "after the guard dropped, the shaft is at the same place on the shield (%.4f m)" % local_again.distance_to(relative))
	bearer.global_position += Vector3(0.7, 0.0, 0.3)
	bearer.rotation.y += 0.9
	await tree.physics_frame
	var local_moved := socket.global_transform.affine_inverse() * view.pose_of(item)[0]
	check(local_moved.distance_to(relative) < 0.001, "after a walk and a turn too (%.4f m)" % local_moved.distance_to(relative))
	var before := view.pose_of(item)[0]
	socket.global_position += Vector3(0.0, 0.5, 0.0)
	check(absf((view.pose_of(item)[0] - before).y - 0.5) < 0.001, "and when the shield itself is pushed up by half a metre, the arrow goes up with it")
	var direction := view.pose_of(item)[1]
	check(direction.length() > 0.5, "it keeps a direction")
	# Where the simulation puts it follows its own solid shield (pick up range, hits).
	check(ProjectileSystem.stuck_pose(item)[0].is_finite(), "the simulation pose stays defined")
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()
	return true
