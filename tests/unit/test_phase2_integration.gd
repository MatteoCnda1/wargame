extends TestSuite
## Phase 2 integration: the mannequin (UnitVisual) on real `Unit`s, in the real simulation. What the
## fake-unit tests of test_phase2_visual cannot show: blows crossing zones of a real target, the
## zone gating against attackers with another visual, 25 deaths at once, the gear that falls.

var fx: Phase2Fixture
var _lane: int = 0
var _spot: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.grey_shield = true # these tests look at the materials of the grey shield; the modelled ones are in test_phase2b_weapons_in_hand.gd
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
		var earlier: Array[DroppedGear] = DroppedGear.pieces().duplicate()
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
			if earlier.has(piece): # left by a previous test
				continue
			check(piece.global_position.is_finite(), "%s: no NaN in %s" % [label, piece.name])
			highest = maxf(highest, piece.global_position.y)
			farthest = maxf(farthest, Vector2(piece.global_position.x - victim.global_position.x, piece.global_position.z - victim.global_position.z).length())
		check(highest < 0.3, "%s: no dropped piece floats above the ground (%.2f m)" % [label, highest])
		check(farthest < 2.5, "%s: the sword lies close to the body (%.2f m)" % [label, farthest])
		for piece: DroppedGear in DroppedGear.pieces():
			if not earlier.has(piece):
				check(piece.is_settled(), "%s: %s is frozen where it lies" % [label, piece.name])
		if not greybox:
			var visual := victim.visual as UnitVisual
			# The shield is a 0.7 m disk on the forearm: on a body lying on its belly it may lean on the arm.
			check(visual.get_socket(&"shield_l").global_position.y < 0.65, "mannequin: the shield stays on the forearm and lies with the body")
			check(visual.get_socket(&"weapon_r").global_position.y < 0.5 or not (visual.get_socket(&"weapon_r").get_child(0) as Node3D).visible, "mannequin: the hand holds no sword in the air")
		attacker.free()
		victim.free()
		await fx.run_ticks(2)
	return true


# --- Pose at the first frame, closed hands -----------------------------------------------------------

## Angle (degrees) between the pose of a bone and its rest pose.
func _bone_angle(skeleton: Skeleton3D, bone_name: String) -> float:
	var bone := skeleton.find_bone(bone_name)
	var rest: Quaternion = skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
	return rad_to_deg((rest.inverse() * skeleton.get_bone_pose_rotation(bone)).get_angle())


func test_no_binding_pose_is_ever_drawn_and_the_hands_are_closed() -> bool:
	var unit := UnitSpawner.spawn(fx.root, _origin(), 0.0, 810 + _lane, 0, null, 0, true, _stats(100.0), UnitSpawner.UNIT_SCENE)
	_lane += 1
	var visual := unit.visual as UnitVisual
	var skeleton := visual.get_skeleton()
	# Before the first tick: not the T of the rig (arms straight out), but the idle pose.
	check(_bone_angle(skeleton, "LeftUpperArm") > 15.0, "the arm is lowered at the first frame, not held out in a T (%.0f deg)" % _bone_angle(skeleton, "LeftUpperArm"))
	check(_bone_angle(skeleton, "RightUpperArm") > 15.0, "the other arm too")
	for hand: String in ["Right", "Left"]:
		for finger: String in ["Index", "Middle", "Ring", "Little"]:
			check(_bone_angle(skeleton, "%s%sProximal" % [hand, finger]) > 60.0, "%s %s is curled into the fist at the first frame" % [hand, finger])
	await fx.run_ticks(5)
	check(_bone_angle(skeleton, "RightIndexProximal") > 60.0, "the right hand still grips the sword after some ticks")
	check(_bone_angle(skeleton, "LeftMiddleIntermediate") > 60.0, "the left hand still grips the shield after some ticks")
	await fx.run_ticks(1)
	# A walk and a blow do not open the hands either.
	unit.look_yaw = 0.0
	unit.combat.kill()
	await fx.run_ticks(2)
	unit.respawn(unit.global_transform)
	check(_bone_angle(skeleton, "LeftUpperArm") > 15.0, "after the respawn: not the T either")
	check(_bone_angle(skeleton, "RightMiddleProximal") > 60.0, "after the respawn: the fist is closed")
	unit.free()
	await fx.run_ticks(2)
	return true


func test_first_person_hands_are_fists_and_the_shield_hand_is_hidden_behind_the_shield() -> bool:
	var unit := UnitSpawner.spawn(fx.root, _origin(), 0.0, 830 + _lane, 0, null, 0, true, _stats(100.0), UnitSpawner.UNIT_SCENE)
	_lane += 1
	var visual := unit.visual as UnitVisual
	visual.set_first_person(true)
	await fx.run_ticks(30)
	var skeleton := visual.get_skeleton()
	check(_bone_angle(skeleton, "RightIndexProximal") > 60.0, "first person: the sword hand is a fist")
	check(_bone_angle(skeleton, "LeftIndexProximal") > 60.0, "first person: the shield hand is a fist")
	var view: FirstPersonView = visual.first_person_view
	check(view.shield_hand_offset.z < 0.0, "the shield hand sits behind the face of the shield, away from the player (%.2f)" % view.shield_hand_offset.z)
	unit.free()
	await fx.run_ticks(2)
	return true


var _gear_plays: Array[Dictionary] = []


func _on_gear_played(role: SoundRole, _position: Vector3, volume_db: float, _pitch: float, _local: bool) -> void:
	_gear_plays.append({"role": role, "db": volume_db})


func test_a_sword_hitting_the_ground_rings_quietly_with_an_existing_sound() -> bool:
	var hub := CombatAudio.of(tree)
	await tree.process_frame
	hub.played.connect(_on_gear_played)
	var profile := load("res://game/data/visual/dropped_gear.tres") as DroppedGearProfile
	check(profile.sounds != null, "the gear profile points at the sound set of the fighters")
	for greybox: bool in [false, true]:
		var label := "greybox" if greybox else "mannequin"
		_gear_plays.clear()
		var victim := _gear_of(greybox)
		_lane += 1
		var attacker := fx.spawn(victim.global_position + Vector3(0.0, 0.0, 1.0), 0.0, 800 + _lane, null, 1, null, false)
		hub.listener_override = victim.global_position
		await fx.run_ticks(3)
		_gear_plays.clear()
		_kill(victim, attacker, Vector3.FORWARD)
		await fx.run_ticks(240)
		var rings := 0
		for entry: Dictionary in _gear_plays:
			if entry["role"] == profile.sounds.block_metal and (entry["db"] as float) <= profile.sword_sound_db + profile.sounds.block_metal.volume_db + 0.01:
				rings += 1
		check(rings >= 1, "%s: the sword clinks when it lands (%d plays)" % [label, rings])
		check(rings <= profile.sound_max_per_piece, "%s: it rings at most %d times (%d)" % [label, profile.sound_max_per_piece, rings])
		attacker.free()
		victim.free()
		await fx.run_ticks(2)
	hub.played.disconnect(_on_gear_played)
	hub.listener_override = null
	hub.stop_all()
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


# --- First person: the shield and the sword in front of the camera -------------------------------

## A mannequin Unit carrying `shield` under a first person rig, ticking by itself.
func _first_person(shield: ShieldData, script: ScriptedController) -> Array:
	var unit: Unit = UnitSpawner.UNIT_SCENE.instantiate()
	unit.unit_id = 820 + _lane
	_lane += 1
	unit.position = _origin()
	if shield != null:
		(unit.get_node("Equipment") as UnitEquipment).shield = shield
	fx.root.add_child(unit)
	unit.set_controller(script)
	var rig := UnitCameraRig.new()
	rig.target = unit
	rig.mode = UnitCameraRig.Mode.FIRST_PERSON
	fx.root.add_child(rig)
	return [unit, rig]


func _shield_polygon(unit: Unit) -> Array[Vector3]:
	var face: Transform3D = (unit.get_socket(&"shield_l").get_child(0) as Node3D).global_transform
	var visual := unit.visual as UnitVisual
	var polygon: Array[Vector3] = []
	if visual._shield_model != null:
		# The modelled shield: its face is the outline of its data (an ellipse of width x height for the round one), the node is not scaled.
		var shield := unit.equipment.shield
		if not shield.outline.is_empty():
			for point: Vector2 in shield.outline:
				polygon.append(face * Vector3(point.x, point.y, 0.0))
			return polygon
		for i: int in 64:
			var angle := TAU * float(i) / 64.0
			polygon.append(face * Vector3(cos(angle) * shield.width * 0.5, sin(angle) * shield.height * 0.5, 0.0))
		return polygon
	for i: int in 64:
		var angle := TAU * float(i) / 64.0
		polygon.append(face * Vector3(cos(angle) * 0.5, sin(angle) * 0.5, 0.0))
	return polygon


## Rest and parry of the first person shield under `view` (null: the unit's default guard).
func _measure_guard(view: FirstPersonView) -> Dictionary:
	var cover := ScreenCover.new(16.0 / 9.0)
	var shield := load("res://game/data/combat/round_shield.tres") as ShieldData
	var pair := _first_person(shield, ScriptedController.new().look(0, 0.0).block(80, true).block(200, false))
	var unit: Unit = pair[0]
	var rig: UnitCameraRig = pair[1]
	if view != null:
		(unit.visual as UnitVisual).first_person_view = view
	await fx.run_ticks(60)
	rig._process(0.0)
	var face := func() -> Node3D: return unit.get_socket(&"shield_l").get_child(0) as Node3D
	var result := {}
	result["rest"] = cover.fraction(_shield_polygon(unit), rig.camera)
	result["rest_centre"] = cover.project([(face.call() as Node3D).global_position], rig.camera)[0]
	result["hand"] = cover.project([unit.visual.get_skeleton().global_transform * unit.visual.get_skeleton().get_bone_global_pose(unit.visual.get_skeleton().find_bone("RightHand")).origin], rig.camera)[0]
	result["tip"] = cover.project([unit.weapon_trace_points()[1].global_position], rig.camera)
	await fx.run_ticks(80)
	rig._process(0.0)
	result["parry"] = cover.fraction(_shield_polygon(unit), rig.camera)
	result["parry_centre"] = cover.project([(face.call() as Node3D).global_position], rig.camera)[0]
	var top := -INF
	for point: Vector2 in cover.project(_shield_polygon(unit), rig.camera):
		top = maxf(top, point.y)
	result["parry_top"] = top
	rig.free()
	unit.free()
	return result


func test_first_person_shield_sits_low_left_at_rest_and_parries_under_the_eyes() -> bool:
	# The default guard (chosen on 13/12/2026): raised, the rim of the shield stays under the eye line,
	# so the head and the weapon of the opponent remain visible over it.
	var m: Dictionary = await _measure_guard(null)
	var rest: float = m["rest"]
	var parry: float = m["parry"]
	var rest_centre: Vector2 = m["rest_centre"]
	var parry_centre: Vector2 = m["parry_centre"]
	var hand: Vector2 = m["hand"]
	var tip: Array = m["tip"]
	check(rest > 0.08 and rest < 0.25, "at rest the shield covers %.1f %% of the screen (8 to 25 %%)" % (rest * 100.0))
	check(rest_centre.x < -0.2 and rest_centre.y < -0.2, "at rest it sits low on the left (%s)" % rest_centre)
	check(parry > 0.10 and parry < 0.30, "in parry it covers %.1f %% (10 to 30 %%)" % (parry * 100.0))
	check(float(m["parry_top"]) < 0.0, "in parry its rim stays under the eye line (top at %.2f)" % float(m["parry_top"]))
	check(absf(parry_centre.x) < absf(rest_centre.x), "raised, it moves in front of the body, towards the middle (%s, at rest %s)" % [parry_centre, rest_centre])
	check(absf(hand.x) <= 1.0 and absf(hand.y) <= 1.0 and hand.x > 0.2, "the sword hand is on screen, on the right (%s)" % hand)
	check(not tip.is_empty() and (tip[0] as Vector2).x > 0.0 and absf((tip[0] as Vector2).y) < 1.0, "and the sword reaches into the view, on the right (%s)" % [tip])
	return true


func test_the_high_first_person_guard_covers_the_view_in_parry() -> bool:
	# The alternative guard (F10 in duel_greybox): the shield raised in front of the face.
	var m: Dictionary = await _measure_guard(load("res://game/data/visual/first_person_view_high.tres") as FirstPersonView)
	var rest: float = m["rest"]
	var parry: float = m["parry"]
	check(parry > 0.30 and parry < 0.65, "in parry it covers %.1f %% (30 to 65 %%)" % (parry * 100.0))
	check(parry > rest * 1.8, "raised, it hides much more than at rest")
	check(float(m["parry_top"]) > 0.3, "and its rim rises above the eye line (top at %.2f)" % float(m["parry_top"]))
	return true


func test_a_bigger_shield_covers_more_of_the_first_person_view() -> bool:
	var cover := ScreenCover.new(16.0 / 9.0)
	var fractions: Array[float] = []
	for size: float in [0.45, 0.66, 0.9]:
		var shield := Phase2Fixture.grey_shield_data() # the grey disc takes its size from its data (a model has the size of the shield it is)
		shield.width = size
		shield.height = size
		var pair := _first_person(shield, ScriptedController.new().look(0, 0.0).block(40, true))
		var unit: Unit = pair[0]
		var rig: UnitCameraRig = pair[1]
		await fx.run_ticks(100)
		rig._process(0.0)
		fractions.append(cover.fraction(_shield_polygon(unit), rig.camera))
		rig.free()
		unit.free()
	check(fractions[0] < fractions[1] and fractions[1] < fractions[2], "the shield hides more as it grows (%s)" % [fractions])
	return true


func test_first_person_arms_hand_back_to_the_animation_outside_it() -> bool:
	var shield := load("res://game/data/combat/round_shield.tres") as ShieldData
	var pair := _first_person(shield, ScriptedController.new().look(0, 0.0))
	var unit: Unit = pair[0]
	var rig: UnitCameraRig = pair[1]
	await fx.run_ticks(40)
	var skeleton := (unit.visual as UnitVisual).get_skeleton()
	var forearm: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("LeftLowerArm")).origin
	var in_view := unit.get_socket(&"shield_l").global_position
	rig.set_mode(UnitCameraRig.Mode.THIRD_PERSON)
	await fx.run_ticks(40)
	var third := unit.get_socket(&"shield_l").global_position
	var forearm_third: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("LeftLowerArm")).origin
	check(third.distance_to(forearm_third) < 0.5, "third person (the forearm is solved to the handle, up to 22 cm from where the clip has the shield): the shield is on the forearm again (%.2f m)" % third.distance_to(forearm_third))
	check(in_view.distance_to(forearm) > 0.0, "first person: the shield is in the view's place")
	rig.free()
	unit.free()
	return true


func test_a_first_person_attacker_still_hits_at_sword_distance() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 830, ScriptedController.new().attack(30).attack(62).attack(94), 0, _stats(1.0e9), false)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.2), PI, 831, DummyController.new(), 1, _stats(1.0e9), false)
	var rig := UnitCameraRig.new()
	rig.target = attacker
	rig.mode = UnitCameraRig.Mode.FIRST_PERSON
	fx.root.add_child(rig)
	var zones: Array[int] = []
	attacker.hit_landed.connect(func(info: HitInfo) -> void: zones.append(info.zone))
	await fx.run_ticks(200)
	check(zones.size() >= 3, "the three blows of a first person fighter land (%d)" % zones.size())
	rig.free()
	attacker.free()
	target.free()
	return true


# --- Review fixes: closed fists, same zones in both camera modes --------------------------------

## Plays a blow-chain on a real unit and returns, over the ACTIVE ticks of every blow: the largest
## angle (degrees) between a finger and the grip pose, and the largest gap between the left forearm and
## its pose of the tick before the blow (the first person view holds that arm).
func _fist_and_forearm(first_person: bool) -> Dictionary:
	var origin := _origin()
	_lane += 1
	fx.grey_shield = false # the soldier the game fields: the modelled sword and shield (the grey shield hid the arm of the handle)
	var attacker := fx.spawn(origin, 0.0, 850 + _lane, ScriptedController.new().look(0, 0.0).attack(40).attack(70, 30), 0, _stats(1.0e9))
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.2), PI, 870 + _lane, DummyController.new(), 1, _stats(1.0e9))
	var visual := attacker.visual as UnitVisual
	visual.set_first_person(first_person)
	var skeleton := visual.get_skeleton()
	var grip := (load("res://assets/animations/humanoid_v1.res") as AnimationLibrary).get_animation(&"hands_grip")
	var forearm := skeleton.find_bone("LeftLowerArm")
	var units: Array[Unit] = [attacker, target]
	var worst_finger := 0.0
	var worst_jump := 0.0
	var active_ticks := 0
	var held := Quaternion.IDENTITY
	var worst_step := 0.0
	var previous := Quaternion.IDENTITY
	for tick: int in 200:
		fx.step(units)
		var active: bool = attacker.combat_state == Unit.CombatState.ACTIVE
		if not active:
			held = skeleton.get_bone_pose_rotation(forearm) # the pose just before the blow
		if active:
			active_ticks += 1
			for i: int in grip.get_track_count():
				var bone := skeleton.find_bone(str(grip.track_get_path(i)).get_slice(":", 1))
				var wanted: Quaternion = grip.rotation_track_interpolate(i, 0.0)
				# A soldier with the modelled sword and shield has the fists of the profile (closed on the handles), not the clip's.
				var bone_name := str(grip.track_get_path(i)).get_slice(":", 1)
				var side := "Left" if bone_name.begins_with("Left") else "Right"
				var curl_index: int = HandPose.BONES.find(bone_name.trim_prefix(side))
				var curls: PackedVector3Array = visual._grip_profile.shield_grip if side == "Left" else visual._grip_profile.sword_grip
				var modelled: bool = visual._shield_model != null if side == "Left" else visual._sword_id != &""
				if curl_index >= 0 and visual._lod == 0 and modelled and not curls.is_empty():
					wanted = skeleton.get_bone_rest(bone).basis.get_rotation_quaternion() * Quaternion.from_euler(curls[curl_index] * (PI / 180.0))
				worst_finger = maxf(worst_finger, rad_to_deg(skeleton.get_bone_pose_rotation(bone).angle_to(wanted)))
			worst_jump = maxf(worst_jump, rad_to_deg(skeleton.get_bone_pose_rotation(forearm).angle_to(held)))
			if active_ticks > 1:
				worst_step = maxf(worst_step, rad_to_deg(skeleton.get_bone_pose_rotation(forearm).angle_to(previous)))
			previous = skeleton.get_bone_pose_rotation(forearm)
	attacker.free()
	target.free()
	fx.grey_shield = true
	return {"finger": worst_finger, "jump": worst_jump, "active": active_ticks, "step": worst_step}


func test_the_fists_stay_closed_and_the_forearm_steady_during_every_blow() -> bool:
	for first_person: bool in [false, true]:
		var mode := "first person" if first_person else "third person"
		var probe := _fist_and_forearm(first_person)
		check(probe["active"] >= 12, "%s: the blows are active for a while (%d ticks)" % [mode, probe["active"]])
		check(probe["finger"] < 2.0, "%s: the fingers keep the grip during ACTIVE (worst %.1f degrees off)" % [mode, probe["finger"]])
		# The grey shield was held by a hand the arm reached stretched, whatever the lunge of the body: 8 degrees. The modelled shield is held by its handle, nearer
		# the shoulder: the arm is bent before the blow and stretches to the handle (in the view, 0.49 to 0.545 m of the 0.545 m of the arm) as the body lunges, the elbow
		# straightens (62 degrees at most in the first person view, 17 in the third person where the arm follows the clip). In the third person the forearm
		# moves 13 degrees a tick at most; in the first person it still snaps by 52 degrees in one tick when the handle goes out of the reach of the arm (known limit, to
		# be solved with the view of the arm: the shield is drawn over everything in first person, `own_shield_overdraw`, and covers the forearm there, which was not checked
		# on a render). The limits are the measured ones (62.7 and 52.4 degrees; 16.6 and 13.2 in the third person) with 5 % to spare: the 70 and 56 of the first
		# version let a 12 % worse snap through (review of 16/12 and 17/12).
		check(probe["jump"] < (66.0 if first_person else 17.5), "%s: the left forearm goes with the handle during ACTIVE (worst %.1f degrees off)" % [mode, probe["jump"]])
		check(probe["step"] < (55.0 if first_person else 14.0), "%s: the left forearm does not jump more than it did during ACTIVE (%.1f degrees in a tick at most)" % [mode, probe["step"]])
	return true


func test_the_hit_zones_are_the_same_in_first_and_third_person() -> bool:
	# Two identical duels far apart; the fighter of the second one has its first person arms on.
	var duels: Array = []
	for first_person: bool in [false, true]:
		var origin := _origin()
		_lane += 1
		var fighter_script := ScriptedController.new().look(0, 0.0).attack(24).attack(52).block(90, true).block(120, false).attack(140, 24)
		var fighter := fx.spawn(origin, 0.0, 890 + _lane, fighter_script, 0, _stats(1.0e9))
		var rival_script := ScriptedController.new().look(0, PI).attack(10).attack(38).attack(70, 30)
		var rival := fx.spawn(origin + Vector3(0.0, 0.0, -1.3), PI, 910 + _lane, rival_script, 1, _stats(1.0e9))
		(fighter.visual as UnitVisual).set_first_person(first_person)
		duels.append([fighter, rival])
	var units: Array[Unit] = []
	for duel: Array in duels:
		units.append_array(duel)
	var worst := 0.0
	var awake_ticks := 0
	var layers_differ := 0
	for tick: int in 220:
		fx.step(units)
		var third: Unit = duels[0][0]
		var first: Unit = duels[1][0]
		var zones_third := third.hitboxes.hitboxes
		var zones_first := first.hitboxes.hitboxes
		for i: int in zones_third.size():
			if zones_third[i].collision_layer != zones_first[i].collision_layer:
				layers_differ += 1
			if zones_third[i].collision_layer == 0:
				continue
			awake_ticks += 1
			var a: Transform3D = third.global_transform.affine_inverse() * zones_third[i].global_transform
			var b: Transform3D = first.global_transform.affine_inverse() * zones_first[i].global_transform
			var axes := maxf(a.basis.x.distance_to(b.basis.x), maxf(a.basis.y.distance_to(b.basis.y), a.basis.z.distance_to(b.basis.z)))
			worst = maxf(worst, a.origin.distance_to(b.origin) + axes)
	check(awake_ticks > 200, "the zones were awake for a good part of the fight (%d zone-ticks)" % awake_ticks)
	check_eq(layers_differ, 0, "the same zones sleep and wake in both camera modes")
	# Position gap plus the largest gap between the axes of the two bases. (Quaternion.angle_to was used
	# before: its acos near 1 in single precision reads ~0.001 rad even for a quaternion and itself.)
	check(worst < 0.001, "every awake zone is in the same place in first and third person (worst %.5f)" % worst)
	for unit: Unit in units:
		unit.free()
	return true


func test_a_first_person_corpse_keeps_its_head_hidden_and_its_eyes_follow_the_body() -> bool:
	var origin := _origin()
	var attacker := fx.spawn(origin + Vector3(0.0, 0.0, 1.0), 0.0, 935, null, 1, null, false)
	var victim := fx.spawn(origin, 0.0, 936, null, 0, _stats(10.0), false)
	await fx.run_ticks(3)
	var visual := victim.visual as UnitVisual
	visual.set_first_person(true)
	_kill(victim, attacker, Vector3.FORWARD)
	var farthest := 0.0
	var frames := 0
	while not visual.is_corpse_settled() and frames < 1200:
		await fx.run_ticks(1)
		frames += 1
		var eyes := victim.get_socket(&"head").global_position - victim.global_position
		farthest = maxf(farthest, Vector2(eyes.x, eyes.z).length())
	check(visual.is_corpse_settled(), "the corpse settles (%d frames)" % frames)
	var skeleton := visual.get_skeleton()
	check(skeleton.get_bone_pose_scale(skeleton.find_bone("Head")).x < 0.01, "the head the player cannot see stays hidden on the frozen corpse")
	check(farthest > visual.tuning.eye_max_offset + 0.1, "the eyes of a dying player leave the axis of the capsule with the body (%.2f m)" % farthest)
	attacker.free()
	victim.free()
	return true
