extends TestSuite
## Phase 2 integration: the mannequin (UnitVisual) on real `Unit`s, in the real simulation. What the
## fake-unit tests of test_phase2_visual cannot show: blows crossing zones of a real target, the
## zone gating against attackers with another visual, 25 deaths at once, the gear that falls.

var fx: Phase2Fixture
var _lane: int = 0
var _spot: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()


func _origin() -> Vector3:
	_spot += 1
	return Vector3(-1500.0 + float(_spot) * 30.0, 0.0, 0.0)


func _stats(health: float) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


## A lethal blow from `attacker` on `target`, along `direction`.
func _kill(target: Unit, attacker: Unit, direction: Vector3 = Vector3.FORWARD) -> void:
	target.combat.receive_hit(attacker, Unit.Zone.TORSO, target.global_position + Vector3.UP, direction, Unit.AttackKind.HEAVY, 0, attacker.equipment.weapon)


# --- Hit zones of the mannequin on real units -----------------------------------------------------

func test_hit_zones_know_their_real_unit() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 700, null, 0, _stats(100.0), false)
	await fx.run_ticks(2)
	var zones: Array[Hitbox] = unit.hitboxes.hitboxes
	check(zones.size() >= 6, "the mannequin gives its zones to the unit (%d)" % zones.size())
	for zone: Hitbox in zones:
		check(zone.unit == unit, "zone %s points at its unit" % zone.name)
		check_eq(zone.collision_mask, 0, "zone %s detects nothing" % zone.name)
	unit.free()
	return true


## Plays `kind` ("light" = the 3-blow chain, "heavy") against a mannequin `distance` away and
## returns the zone of each blow as {combo_index: zone}.
func _zones(kind: String, distance: float) -> Dictionary:
	var origin := _origin()
	var script := ScriptedController.new()
	if kind == "light":
		script.attack(2).attack(28).attack(54)
	else:
		script.attack(2, 40)
	var attacker := fx.spawn(origin, 0.0, 10 + _lane, script, 0, _stats(1.0e9))
	_lane += 1
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 900 + _lane, DummyController.new(), 1, _stats(1.0e9))
	var zones: Dictionary = {}
	attacker.hit_landed.connect(func(info: HitInfo) -> void: zones[info.combo_index] = info.zone)
	var units: Array[Unit] = [attacker, target]
	fx.step(units, 130)
	attacker.free()
	target.free()
	return zones


func test_every_blow_of_the_mannequin_lands_where_a_sword_would() -> bool:
	# Light blows 1 and 2 cross the torso or the arms, blow 3 and the heavy one come from above and
	# may also reach the head; no blow goes to the legs; all of them land from 1.0 to 1.4 m.
	var allowed_low: Array = [Unit.Zone.TORSO, Unit.Zone.ARMS]
	var allowed_high: Array = [Unit.Zone.HEAD, Unit.Zone.TORSO, Unit.Zone.ARMS]
	for distance: float in [1.0, 1.2, 1.4]:
		var light := _zones("light", distance)
		check_eq(light.keys().size(), 3, "%.1f m: three light blows land" % distance)
		for combo: int in light:
			check(light[combo] in (allowed_low if combo < 2 else allowed_high), "%.1f m: light blow %d lands on zone %d (never the legs)" % [distance, combo, light[combo]])
		var heavy := _zones("heavy", distance)
		check_eq(heavy.keys().size(), 1, "%.1f m: the heavy blow lands" % distance)
		for combo: int in heavy:
			check(heavy[combo] in allowed_high, "%.1f m: the heavy blow lands on zone %d" % [distance, heavy[combo]])
	# The overhead blows do reach the head of a mannequin standing in front of them.
	check_eq(_zones("light", 1.2).get(2), Unit.Zone.HEAD, "light blow 3 at 1.2 m: the head")
	check_eq(_zones("heavy", 1.2).get(0), Unit.Zone.HEAD, "heavy blow at 1.2 m: the head")
	return true


func test_zones_wake_for_an_attacker_with_another_visual_and_at_lod_2() -> bool:
	# The attacker is a greybox unit (no UnitVisual, no threat registered by a mannequin): its blow
	# still wakes the zones of the mannequin target, even when that target is at animation LOD 2.
	var origin := _origin()
	var attacker := UnitSpawner.spawn(fx.root, origin, 0.0, 710, 0, ScriptedController.new().attack(2).attack(28), 0, false, _stats(1.0e9), UnitSpawner.GREYBOX_SCENE)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.2), PI, 711, DummyController.new(), 1, _stats(1.0e9))
	var visual := target.visual as UnitVisual
	var landed: Array[HitInfo] = []
	attacker.hit_landed.connect(func(info: HitInfo) -> void: landed.append(info))
	var units: Array[Unit] = [attacker, target]
	fx.step(units, 1)
	check(target.hitboxes.hitboxes.all(func(z: Hitbox) -> bool: return z.collision_layer == 0), "nobody swings: the zones sleep")
	visual.set_animation_lod(2)
	for i: int in 70:
		fx.step(units)
	check(landed.size() >= 1, "a greybox attacker hits a LOD 2 mannequin (%d blows)" % landed.size())
	attacker.free()
	target.free()
	return true


func test_zone_radius_follows_the_reach_of_the_attacker() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 720, ScriptedController.new().attack(2, 30), 0, _stats(1.0e9))
	var near := fx.spawn(origin + Vector3(0.0, 0.0, -1.5), PI, 721, DummyController.new(), 1, _stats(1.0e9))
	var far := fx.spawn(origin + Vector3(30.0, 0.0, -3.0), PI, 722, DummyController.new(), 1, _stats(1.0e9))
	var units: Array[Unit] = [attacker, near, far]
	var near_awake := false
	var far_awake := false
	for i: int in 40:
		fx.step(units)
		near_awake = near_awake or near.hitboxes.hitboxes.any(func(z: Hitbox) -> bool: return z.collision_layer == 8)
		far_awake = far_awake or far.hitboxes.hitboxes.any(func(z: Hitbox) -> bool: return z.collision_layer == 8)
	check(near_awake, "a target within reach of the swing has its zones awake")
	check(not far_awake, "a target 30 m away keeps its zones asleep")
	for unit: Unit in units:
		unit.free()
	return true


# --- Death on real units --------------------------------------------------------------------------

func test_a_lethal_blow_pushes_the_pelvis_along_the_blow() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin + Vector3(0.0, 0.0, 1.0), 0.0, 730, null, 1, null, false)
	var victim := fx.spawn(origin, 0.0, 731, null, 0, _stats(10.0), false)
	await fx.run_ticks(3)
	var visual := victim.visual as UnitVisual
	_kill(victim, attacker, Vector3.FORWARD)
	check(victim.is_dead, "the blow kills")
	var peak := 0.0
	var frames := 0
	while not visual.is_ragdoll_active() and frames < 200:
		await fx.run_ticks(1)
		frames += 1
	check(visual.is_ragdoll_active(), "the ragdoll starts (after %d frames)" % frames)
	for i: int in 12:
		await fx.run_ticks(1)
		var pelvis: PhysicalBone3D = visual.ragdoll_bodies()[0]
		peak = maxf(peak, -pelvis.linear_velocity.z) # the blow goes towards -Z
	check(peak > 0.5, "the pelvis flies along the blow right after the ragdoll starts (%.2f m/s)" % peak)
	attacker.free()
	victim.free()
	return true


func test_twenty_five_deaths_keep_the_ragdoll_cap_and_every_corpse_ends_still() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin + Vector3(0.0, 0.0, 6.0), 0.0, 740, null, 1, null, false)
	var victims: Array[Unit] = []
	for i: int in 25:
		victims.append(fx.spawn(origin + Vector3(float(i % 5) * 1.6, 0.0, float(i / 5) * -1.6), 0.0, 741 + i, null, 0, _stats(10.0), false))
	await fx.run_ticks(3)
	for victim: Unit in victims:
		_kill(victim, attacker, Vector3.FORWARD)
	var cap: int = (victims[0].visual as UnitVisual).tuning.max_active_ragdolls
	var over_cap := 0
	var clips := 0
	var settled_at := -1
	for frame: int in 900:
		await fx.run_ticks(1)
		over_cap = maxi(over_cap, UnitVisual._active_ragdolls.size() - cap)
		if frame == 80:
			for victim: Unit in victims:
				if (victim.visual as UnitVisual).current_state() == &"Death" and not (victim.visual as UnitVisual).is_ragdoll_active():
					clips += 1
		if victims.all(func(v: Unit) -> bool: return (v.visual as UnitVisual).is_corpse_settled()):
			settled_at = frame
			break
	check_eq(over_cap, 0, "never more than %d active ragdolls" % cap)
	check(clips >= 25 - cap, "the corpses over the cap play the death clip instead (%d)" % clips)
	check(settled_at >= 0, "every corpse ends still (frame %d)" % settled_at)
	for victim: Unit in victims:
		var hips := (victim.visual as UnitVisual).get_skeleton().global_transform * (victim.visual as UnitVisual).get_skeleton().get_bone_global_pose((victim.visual as UnitVisual).get_skeleton().find_bone("Hips")).origin
		check(hips.y < 0.6 and hips.is_finite(), "the corpse of unit %d lies down (hips %.2f m)" % [victim.unit_id, hips.y])
	check_eq(UnitVisual._active_ragdolls.size(), 0, "no active ragdoll is left")
	attacker.free()
	for victim: Unit in victims:
		victim.free()
	return true


# --- The gear that falls --------------------------------------------------------------------------

func _gear_of(greybox: bool) -> Unit:
	var scene: PackedScene = UnitSpawner.GREYBOX_SCENE if greybox else UnitSpawner.UNIT_SCENE
	return UnitSpawner.spawn(fx.root, _origin(), 0.0, 760 + _lane, 0, null, 0, true, _stats(10.0), scene)


func test_the_sword_falls_to_the_ground_and_nothing_floats() -> bool:
	for greybox: bool in [false, true]:
		var label := "greybox" if greybox else "mannequin"
		var before := DroppedGear.pieces().size()
		var victim := _gear_of(greybox)
		_lane += 1
		var attacker := fx.spawn(victim.global_position + Vector3(0.0, 0.0, 1.0), 0.0, 780 + _lane, null, 1, null, false)
		await fx.run_ticks(3)
		var sword_start := victim.get_socket(&"weapon_r").global_position
		check(sword_start.y > 0.5 or greybox, "%s: the sword is in the hand before the blow" % label)
		_kill(victim, attacker, Vector3.FORWARD)
		await fx.run_ticks(1)
		var added := DroppedGear.pieces().size() - before
		check(added >= 1, "%s: a sword (and maybe a shield) leaves the unit (%d pieces)" % [label, added])
		await fx.run_ticks(240) # four seconds
		var highest := 0.0
		var farthest := 0.0
		for piece: DroppedGear in DroppedGear.pieces():
			if piece.global_position.distance_to(victim.global_position) > 20.0:
				continue
			check(piece.global_position.is_finite(), "%s: no NaN in %s" % [label, piece.name])
			highest = maxf(highest, piece.global_position.y)
			farthest = maxf(farthest, Vector2(piece.global_position.x - victim.global_position.x, piece.global_position.z - victim.global_position.z).length())
		check(highest < 0.3, "%s: no dropped piece floats above the ground (%.2f m)" % [label, highest])
		check(farthest < 2.5, "%s: the sword lies close to the body (%.2f m)" % [label, farthest])
		for piece: DroppedGear in DroppedGear.pieces():
			if piece.global_position.distance_to(victim.global_position) < 20.0:
				check(piece.is_settled(), "%s: %s is frozen where it lies" % [label, piece.name])
		if not greybox:
			var visual := victim.visual as UnitVisual
			check(visual.get_socket(&"shield_l").global_position.y < 0.5, "mannequin: the shield stays on the forearm and lies with the body")
			check(visual.get_socket(&"weapon_r").global_position.y < 0.5 or not (visual.get_socket(&"weapon_r").get_child(0) as Node3D).visible, "mannequin: the hand holds no sword in the air")
		attacker.free()
		victim.free()
		await fx.run_ticks(2)
	return true


func test_respawn_puts_the_gear_back_and_frees_the_fallen_pieces() -> bool:
	for greybox: bool in [false, true]:
		var label := "greybox" if greybox else "mannequin"
		var before := DroppedGear.pieces().size()
		var victim := _gear_of(greybox)
		_lane += 1
		var attacker := fx.spawn(victim.global_position + Vector3(0.0, 0.0, 1.0), 0.0, 790 + _lane, null, 1, null, false)
		await fx.run_ticks(3)
		_kill(victim, attacker)
		await fx.run_ticks(30)
		check(DroppedGear.pieces().size() > before, "%s: something fell" % label)
		var home := victim.global_transform
		victim.respawn(home)
		await fx.run_ticks(2)
		check_eq(DroppedGear.pieces().size(), before, "%s: respawn frees the fallen pieces" % label)
		check(victim.weapon_trace_points().size() == 2, "%s: the blade trace is back" % label)
		var grip := victim.get_socket(&"weapon_r")
		var holds := false
		for node: Node in grip.get_children():
			if node is Node3D and (node as Node3D).visible:
				holds = true
		check(holds or greybox, "%s: the sword is in the hand again" % label)
		# It can die and drop again.
		_kill(victim, attacker)
		await fx.run_ticks(5)
		check(DroppedGear.pieces().size() > before, "%s: a second death drops the gear again" % label)
		attacker.free()
		victim.free()
		await fx.run_ticks(2)
	return true


func test_the_pool_of_fallen_gear_is_capped() -> bool:
	var attacker := fx.spawn(_origin(), 0.0, 800, null, 1, null, false)
	var profile := (load("res://game/data/visual/dropped_gear.tres") as DroppedGearProfile).duplicate() as DroppedGearProfile
	profile.max_pieces = 4
	var victims: Array[Unit] = []
	for i: int in 8:
		var victim := UnitSpawner.spawn(fx.root, attacker.global_position + Vector3(float(i) * 1.5 + 2.0, 0.0, 0.0), 0.0, 801 + i, 0, null, 0, true, _stats(10.0), UnitSpawner.GREYBOX_SCENE)
		(victim.visual as GreyboxVisual).gear_profile = profile
		victims.append(victim)
	await fx.run_ticks(3)
	for victim: Unit in victims:
		_kill(victim, attacker)
		await fx.run_ticks(2)
	check(DroppedGear.pieces().size() <= 4, "at most max_pieces objects lie on the ground (%d)" % DroppedGear.pieces().size())
	attacker.free()
	for victim: Unit in victims:
		victim.free()
	await fx.run_ticks(2)
	return true
