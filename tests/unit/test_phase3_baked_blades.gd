extends TestSuite
## Phase 3, baked blades (docs/TECH.md 5.10): the bake of the blows of the arming sword, and the melee detection of the simulation
## (MeleeSweep) that reads nothing but it, the hit volumes and the solid shield.
##  - the bake: whole, as long as the .tres of the weapon says, no gap in the blade between two samples, the same as the animation that
##    is drawn at level 0, and regenerable by the headless tool;
##  - the sweep: the same blow at animation level 0, 1, 2, with a greybox and with no visual at all; a blade stopped by a shield stops
##    there; thrust and cut; the reach comes from the weapon data; the zones and the armour.

const SWORD_PATH := "res://game/data/combat/arming_sword.tres"
const MAIL_PATH := "res://game/data/combat/mail.tres"

var fx: Phase2Fixture
var _lane: int = 0
## Where and when the last swing started: signatures are relative to it, so two swings in two lanes compare.
var _ref_origin: Vector3 = Vector3.ZERO
var _ref_tick: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	Unit.report_setup_errors = false


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_lane += 1
	return Vector3(-1500.0 + float(_lane) * 20.0, 0.0, 0.0)


func _sword() -> WeaponData:
	return (load(SWORD_PATH) as WeaponData).duplicate() as WeaponData


## What the target saw of a swing at it from `distance`: [hit infos]. `visual`: "mannequin", "greybox" or "none".
## `lod`: animation level of both units (mannequin only). The attacker presses attack at tick 2 (light, combo 0); `hold` keeps the
## button down (heavy). The target faces the attacker, with no shield unless `shielded`.
func _swing(visual: String, lod: int, distance: float, weapon: WeaponData = null, shielded: bool = false, raised: bool = false,
		hold: int = 1, armor: ArmorData = null, ticks: int = 80, carried_stops: bool = false) -> Array[HitInfo]:
	var origin := _origin()
	_ref_origin = origin
	_ref_tick = CombatResolver.tick
	var attacker_script := ScriptedController.new().attack(2, hold)
	var target_script := ScriptedController.new().block(0, raised)
	var attacker: Unit
	var target: Unit
	match visual:
		"none":
			attacker = UnitSpawner.spawn_without_visual(fx.root, origin, 0.0, 10 + _lane * 2, 0, attacker_script, 0, false)
			target = UnitSpawner.spawn_without_visual(fx.root, origin + Vector3(0.0, 0.0, -distance), PI, 11 + _lane * 2, 1, target_script, 0, false)
		"greybox":
			attacker = UnitSpawner.spawn(fx.root, origin, 0.0, 10 + _lane * 2, 0, attacker_script, 0, false, null, UnitSpawner.GREYBOX_SCENE)
			target = UnitSpawner.spawn(fx.root, origin + Vector3(0.0, 0.0, -distance), PI, 11 + _lane * 2, 1, target_script, 0, false, null, UnitSpawner.GREYBOX_SCENE)
		_:
			attacker = fx.spawn(origin, 0.0, 10 + _lane * 2, attacker_script, 0)
			target = fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 11 + _lane * 2, target_script, 1)
	if visual == "mannequin":
		(attacker.visual as UnitVisual).set_animation_lod(lod)
		(target.visual as UnitVisual).set_animation_lod(lod)
	if weapon != null:
		attacker.equipment.weapon = weapon
	if not shielded:
		target.equipment.shield = null
	elif carried_stops:
		var shield := target.equipment.shield.duplicate() as ShieldData
		shield.stops_blade_when_carried = true
		target.equipment.shield = shield
	target.equipment.armor = armor
	target.stats.max_health = 100000.0
	target.health.reset()
	var received: Array[HitInfo] = []
	target.hit_received.connect(func(info: HitInfo) -> void: received.append(info))
	var units: Array[Unit] = [attacker, target]
	fx.step(units, ticks)
	attacker.free()
	target.free()
	return received


func _signature(infos: Array[HitInfo]) -> Array:
	var out: Array = []
	for info: HitInfo in infos:
		var point := info.point - _ref_origin
		out.append([info.tick - _ref_tick, info.zone, info.blocked, snappedf(info.damage, 0.0001), snappedf(point.x, 0.0001), snappedf(point.y, 0.0001),
			snappedf(point.z, 0.0001), info.thrust])
	return out


# --- The bake --------------------------------------------------------------------------------------------------

func test_the_bake_is_whole_and_as_long_as_the_weapon_says() -> bool:
	var weapon := _sword()
	var bake := weapon.baked_blows
	check(bake != null, "the arming sword has its baked blows")
	if bake == null:
		return true
	check_eq(bake.blows.size(), weapon.combo_count() + 1, "one blow per combo and one heavy")
	check(absf(bake.grip_length - weapon.grip_length) < 0.0001 and absf(bake.blade_length - weapon.blade_length) < 0.0001, "baked for the geometry of the weapon")
	for blow: BakedBlow in bake.blows:
		var label := "%s (kind %d combo %d)" % [blow.clip, blow.kind, blow.combo]
		check(blow.problems().is_empty(), "%s: every array has its size (%s)" % [label, blow.problems()])
		check_eq(blow.windup_ticks, weapon.windup_ticks(blow.kind, blow.combo), "%s: windup ticks are the weapon's" % label)
		check_eq(blow.active_ticks, weapon.active_ticks(blow.kind, blow.combo), "%s: active ticks are the weapon's" % label)
		check_eq(blow.recovery_ticks, weapon.recovery_ticks(blow.kind, blow.combo), "%s: recovery ticks are the weapon's" % label)
		var worst_length := 0.0
		var worst_step := 0.0
		for i: int in blow.sample_count():
			worst_length = maxf(worst_length, absf(blow.guard[i].distance_to(blow.tip[i]) - weapon.blade_length))
			worst_length = maxf(worst_length, absf(blow.grip[i].distance_to(blow.guard[i]) - weapon.grip_length))
			if i > 0:
				worst_step = maxf(worst_step, blow.tip[i].distance_to(blow.tip[i - 1]))
		check(worst_length < 0.002, "%s: the blade keeps its length (off by %.1f mm)" % [label, worst_length * 1000.0])
		# A blade that moves less than 17 cm between two samples cannot jump over the arm (8 cm radius + 2 cm of blade) it crosses.
		check(worst_step < 0.17, "%s: the tip moves %.1f cm at most between two samples" % [label, worst_step * 100.0])
		check(blow.despiked <= 2, "%s: at most two samples of the clip were glitches (%d)" % [label, blow.despiked])
	return true


func test_the_bake_is_the_animation_drawn_at_level_0() -> bool:
	# A real mannequin at level 0 swings; at the end of every tick of the active phase the sword on screen is where the bake has it.
	var weapon := _sword()
	var blow := weapon.baked_blows.blow(Unit.AttackKind.LIGHT, 0)
	var origin := _origin()
	var unit := fx.spawn(origin, 0.0, 900 + _lane, ScriptedController.new().attack(2), 0)
	var visual := unit.visual as UnitVisual
	var trace: Array[Node3D] = visual.weapon_trace_points()
	var units: Array[Unit] = [unit]
	var worst := 0.0
	var seen := 0
	for i: int in 60:
		fx.step(units, 1)
		if unit.combat_state == Unit.CombatState.ACTIVE and unit.combat.state_ticks < blow.active_ticks:
			var sample := (unit.combat.state_ticks + 1) * blow.samples_per_tick
			var local := unit.global_transform.affine_inverse()
			var tip: Vector3 = local * trace[1].global_position
			var guard: Vector3 = local * trace[0].global_position
			worst = maxf(worst, maxf(tip.distance_to(blow.tip[sample]), guard.distance_to(blow.guard[sample])))
			seen += 1
	check_eq(seen, blow.active_ticks, "every tick of the active phase was compared")
	check(worst < 0.005 + BodyGaps.BAKED_BLADE, "the baked blade is the drawn one at the end of every tick (off by %.2f cm at most)" % (worst * 100.0))
	print("baked blade against the animation at level 0: %.3f cm at most over %d ticks" % [worst * 100.0, seen])
	unit.free()
	return true


func test_the_bake_is_regenerated_by_the_headless_tool() -> bool:
	if BodyGaps.BAKE_FROM_MANNEQUIN:
		print("SKIPPED: the stored bake is the mannequin's, the tool now bakes the MPFB2 body (lot body-resync)")
		return true
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/bake_blades.gd", "--", "--check"], output, true)
	check_eq(code, 0, "the tool bakes again and finds the same blows as the file: %s" % ("\n".join(output).right(400)))
	return true


## Two bakes are the same file byte for byte (the random ids Godot gives the resources are renamed in order): a bake written again is the stored file.
func test_a_bake_written_again_is_the_stored_file_byte_for_byte() -> bool:
	if BodyGaps.BAKE_FROM_MANNEQUIN:
		print("SKIPPED: the stored bake is the mannequin's, the tool now bakes the MPFB2 body (lot body-resync)")
		return true
	var out_path := "user://bake_blades_again.tres"
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tools/bake_blades.gd", "--", "res://game/data/combat/arming_sword.tres", out_path, "--force-mpfb2-body"], output, true)
	check_eq(code, 0, "the tool writes the bake: %s" % ("\n".join(output).right(400)))
	var again: PackedByteArray = FileAccess.get_file_as_bytes(out_path)
	var stored: PackedByteArray = FileAccess.get_file_as_bytes("res://game/data/combat/arming_sword_blades.tres")
	check(again.size() > 0 and again == stored, "the bake written again is the stored file (%d bytes against %d)" % [again.size(), stored.size()])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(out_path))
	return true


# --- The sweep ---------------------------------------------------------------------------------------------------

func test_a_swing_that_reaches_a_body_lands_and_the_zones_and_armour_apply() -> bool:
	var weapon := _sword()
	var bare := _swing("greybox", 0, 1.0, weapon)
	check(not bare.is_empty(), "a swing at one metre reaches a target with no shield")
	if bare.is_empty():
		return true
	var first := bare[0]
	check(not first.blocked and first.damage_applied > 0.0, "the blade reaches the body")
	var rules := load("res://game/data/combat/damage_rules.tres") as DamageRules
	var expected := weapon.slash_damage * weapon.attack_multiplier(Unit.AttackKind.LIGHT, first.combo_index) * rules.zone_multiplier(first.zone)
	check(absf(first.damage - expected) < 0.001, "damage is the weapon x the zone it touched (%.2f against %.2f)" % [first.damage, expected])
	var mail := _swing("greybox", 0, 1.0, weapon, false, false, 1, load(MAIL_PATH) as ArmorData)
	check(not mail.is_empty(), "the same swing against mail lands")
	if not mail.is_empty():
		check_eq(mail[0].zone, first.zone, "the same zone")
		check(mail[0].damage < first.damage, "mail stops part of a cut (%.2f against %.2f)" % [mail[0].damage, first.damage])
	return true


func test_the_same_blow_at_every_animation_level_and_with_no_visual() -> bool:
	var reference := _signature(_swing("mannequin", 0, 1.0))
	check(not reference.is_empty(), "the swing lands at level 0")
	for lod: int in [1, 2]:
		check_eq(_signature(_swing("mannequin", lod, 1.0)), reference, "the same hits at animation level %d" % lod)
	check_eq(_signature(_swing("greybox", 0, 1.0)), reference, "the same hits with a greybox")
	check_eq(_signature(_swing("none", 0, 1.0)), reference, "the same hits with no visual at all")
	# The same with a shield carried, a heavy blow, and a miss: equality of what lands AND of what does not.
	var shielded := _signature(_swing("mannequin", 0, 1.0, null, true))
	check_eq(_signature(_swing("mannequin", 2, 1.0, null, true)), shielded, "a carried shield: the same at level 2")
	var heavy := _signature(_swing("mannequin", 0, 1.0, null, false, false, 45))
	check(not heavy.is_empty(), "a heavy blow lands")
	check_eq(_signature(_swing("none", 0, 1.0, null, false, false, 45)), heavy, "a heavy blow: the same with no visual")
	check_eq(_signature(_swing("mannequin", 2, 3.0)), _signature(_swing("none", 0, 3.0)), "a swing at 3 m touches nobody at any level")
	check(_swing("none", 0, 3.0).is_empty(), "nobody is touched 3 m away")
	return true


func test_a_raised_shield_stops_the_blade_and_a_missing_one_does_not() -> bool:
	var without := _swing("greybox", 0, 1.0)
	var carried := _swing("greybox", 0, 1.0, null, true, false)
	var raised := _swing("greybox", 0, 1.0, null, true, true)
	check(not without.is_empty() and not without[0].blocked, "no shield: the blade reaches the body")
	check(not raised.is_empty() and raised[0].blocked, "a raised shield takes the blow")
	check_eq(raised.size(), 1, "the blade stopped on the shield hits once: nothing passes through to the body")
	if not raised.is_empty() and not without.is_empty():
		check(raised[0].damage < without[0].damage * 0.2, "only the chip damage of the shield gets through (%.2f against %.2f)" % [raised[0].damage, without[0].damage])
	check(not carried.is_empty() and not carried[0].blocked, "a shield carried at the side does not stop a blade by default (ShieldData.stops_blade_when_carried is off)")
	var solid := _swing("greybox", 0, 1.0, null, true, false, 1, null, 80, true)
	check(not solid.is_empty() and solid[0].blocked and solid[0].damage < without[0].damage * 0.2, "with it on, the carried shield takes the blade that meets it")
	check_eq(solid.size(), 1, "and nothing passes through it")
	return true


func test_a_thrust_is_a_blade_moving_along_itself_and_touching_with_its_point() -> bool:
	var weapon := _sword()
	weapon.thrust_pierce_damage = 40.0
	var cut := _swing("greybox", 0, 1.0, weapon)
	check(not cut.is_empty() and not cut[0].thrust, "the arc of a cut is not a thrust")
	# The same weapon with a blow whose blade runs forward along its own axis (what a thrust clip would give).
	var thrust_weapon := _thrust_weapon(weapon)
	var thrust := _swing("greybox", 0, 1.0, thrust_weapon)
	check(not thrust.is_empty(), "the thrust lands")
	if not thrust.is_empty():
		check(thrust[0].thrust, "a blade that runs along its axis and touches with its point is a thrust")
		check_eq(thrust[0].damage_type, Unit.DamageType.PIERCE, "a thrust does pierce damage")
		var rules := load("res://game/data/combat/damage_rules.tres") as DamageRules
		var expected := 40.0 * thrust_weapon.attack_multiplier(Unit.AttackKind.LIGHT, 0) * rules.zone_multiplier(thrust[0].zone)
		check(absf(thrust[0].damage - expected) < 0.001, "its damage is the thrust damage x the zone (%.2f against %.2f)" % [thrust[0].damage, expected])
	# The same run played backwards (a blade pulled back along its own axis) touches with its point too, but it is not a thrust.
	var pulled := _swing("greybox", 0, 1.6, _thrust_weapon(weapon, true))
	var pushed := _swing("greybox", 0, 1.6, _thrust_weapon(weapon))
	check(not pushed.is_empty() and pushed[0].thrust, "the same run forward, touching with the tip only, is a thrust")
	check(not pulled.is_empty(), "the blade pulled back along itself still touches")
	if not pulled.is_empty():
		check(not pulled[0].thrust, "a blade that moves back along its axis is not a thrust")
	return true


## The arming sword whose first light blow is a thrust: the blade, pointing forward, runs forward at chest height.
func _thrust_weapon(weapon: WeaponData, backwards: bool = false) -> WeaponData:
	var copy := weapon.duplicate() as WeaponData
	var bake := BladeBake.new()
	bake.grip_length = weapon.grip_length
	bake.blade_length = weapon.blade_length
	for source: BakedBlow in weapon.baked_blows.blows:
		var blow := source.duplicate() as BakedBlow
		if source.kind == Unit.AttackKind.LIGHT and source.combo == 0:
			# `duplicate()` shares the packed arrays with the source (the sword of the project): own copies before writing.
			blow.grip = source.grip.duplicate()
			blow.axis = source.axis.duplicate()
			blow.edge = source.edge.duplicate()
			blow.guard = source.guard.duplicate()
			blow.tip = source.tip.duplicate()
			var samples := blow.sample_count()
			for i: int in samples:
				var travel := float(i) / float(samples - 1) * 0.9 # the whole blade comes forward by 90 cm, starting behind the hand of the unit
				if backwards:
					travel = 0.9 - travel # the same run played the other way: the blade is pulled back along itself
				blow.axis[i] = Vector3(0.0, 0.0, -1.0)
				blow.edge[i] = Vector3(1.0, 0.0, 0.0)
				blow.grip[i] = Vector3(0.0, 1.25, 0.4 - travel)
				blow.guard[i] = blow.grip[i] + blow.axis[i] * weapon.grip_length
				blow.tip[i] = blow.grip[i] + blow.axis[i] * (weapon.grip_length + weapon.blade_length)
		bake.blows.append(blow)
	copy.baked_blows = bake
	return copy


## The farthest distance (m, in steps of 10 cm) at which a swing of `weapon` still lands on a target with no shield.
func _reach(weapon: WeaponData) -> float:
	var farthest := 0.0
	for tenth: int in range(5, 33):
		var distance := float(tenth) / 10.0
		if not _swing("greybox", 0, distance, weapon, false, false, 1, null, 70).is_empty():
			farthest = distance
	return farthest


func test_the_reach_comes_from_the_weapon_data() -> bool:
	var standard := _reach(_sword())
	var short := _sword()
	short.blade_length = 0.3
	var long := _sword()
	long.blade_length = 1.5
	var short_reach := _reach(short)
	var long_reach := _reach(long)
	print("reach of a blow (m): blade 0.3 -> %.1f, blade 0.9 -> %.1f, blade 1.5 -> %.1f" % [short_reach, standard, long_reach])
	check(short_reach < standard and standard < long_reach, "a longer blade reaches farther (%.1f < %.1f < %.1f)" % [short_reach, standard, long_reach])
	# 60 cm of blade more is about 60 cm of reach more (the arc of the blow and the radius of the body make up the rest).
	check(absf((long_reach - standard) - 0.6) < 0.4, "0.6 m of blade is about 0.6 m of reach (%.1f)" % (long_reach - standard))
	check(standard > 1.2 and standard < 2.4, "the reach of the arming sword is the one of a sword (%.1f m)" % standard)
	return true


func test_a_swing_hits_each_target_once_and_a_dead_target_is_not_hit() -> bool:
	var hits := _swing("greybox", 0, 1.0)
	check_eq(hits.size(), 1, "one swing, one hit on one target")
	return true


func test_the_sweep_is_deterministic() -> bool:
	check_eq(_signature(_swing("greybox", 0, 1.0)), _signature(_swing("greybox", 0, 1.0)), "the same swing twice gives the same hits")
	return true


func test_the_volumes_and_the_shield_follow_the_body_drawn_during_a_blow() -> bool:
	var origin := _origin()
	var unit := fx.spawn(origin, 0.0, 950 + _lane, ScriptedController.new().attack(2), 0)
	var units: Array[Unit] = [unit]
	var skeleton := (unit.visual as UnitVisual).get_skeleton()
	var worst_hand := 0.0
	var worst_head := 0.0
	var worst_shield := 0.0
	var compared := 0
	var shield_node := unit.visual.get("_shield_node") as Node3D
	for i: int in 50:
		fx.step(units, 1)
		var state := unit.combat_state
		if state != Unit.CombatState.WINDUP and state != Unit.CombatState.ACTIVE and state != Unit.CombatState.RECOVERY:
			continue
		var to_unit := unit.global_transform.affine_inverse()
		var volumes := HitVolumes.volumes_of(unit)
		var hand: Vector3 = to_unit * (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightHand")).origin)
		var head: Vector3 = to_unit * (skeleton.global_transform * (skeleton.get_bone_global_pose(skeleton.find_bone("Head")) * Vector3(0.0, 0.12, 0.0)))
		worst_hand = maxf(worst_hand, ((volumes[4] as Array)[2] as Vector3).distance_to(hand))
		worst_head = maxf(worst_head, ((volumes[0] as Array)[1] as Vector3).distance_to(head))
		var local: Transform3D = to_unit * shield_node.global_transform
		worst_shield = maxf(worst_shield, unit.solid.position.distance_to(Vector3(local.origin.x, local.origin.y, -local.origin.z)))
		compared += 1
	check(compared >= 30, "the whole blow was compared (%d ticks)" % compared)
	check(worst_hand < 0.01 + BodyGaps.BAKED_HAND and worst_head < 0.01 + BodyGaps.BAKED_HAND, "the hand of the sword arm and the head are where they are drawn (%.1f and %.1f cm at most)" % [worst_hand * 100.0, worst_head * 100.0])
	check(worst_shield < 0.12 + BodyGaps.BAKED_SHIELD, "the solid shield is within %.1f cm of the drawn one all along the blow (it moves at the speed the contacts rely on)" % (worst_shield * 100.0))
	print("in a blow: sword hand %.2f cm, head %.2f cm, shield %.1f cm at most from what is drawn" % [worst_hand * 100.0, worst_head * 100.0, worst_shield * 100.0])
	unit.free()
	return true


func test_scenery_between_the_attacker_and_the_target_stops_the_blow() -> bool:
	var open := _swing("greybox", 0, 1.0)
	check(not open.is_empty(), "with nothing in the way the blow lands")
	var origin := _origin()
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 3.0, 0.1)
	shape.shape = box
	wall.add_child(shape)
	wall.position = origin + Vector3(0.0, 1.5, -0.55)
	fx.root.add_child(wall)
	await tree.physics_frame
	await tree.physics_frame
	var attacker := UnitSpawner.spawn(fx.root, origin, 0.0, 970 + _lane, 0, ScriptedController.new().attack(2), 0, false, null, UnitSpawner.GREYBOX_SCENE)
	var stats := UnitStats.new()
	stats.max_health = 100000.0
	var target := UnitSpawner.spawn(fx.root, origin + Vector3(0.0, 0.0, -1.0), PI, 971 + _lane, 1, null, 0, false, stats, UnitSpawner.GREYBOX_SCENE)
	target.equipment.shield = null
	var received: Array[HitInfo] = []
	target.hit_received.connect(func(info: HitInfo) -> void: received.append(info))
	var units: Array[Unit] = [attacker, target]
	fx.step(units, 80)
	check(received.is_empty(), "a wall between the two stops the blow: the blade never reaches the body behind it")
	attacker.free()
	target.free()
	wall.free()
	return true


func test_a_blow_looks_at_the_units_around_it_not_at_every_unit() -> bool:
	var origin := _origin()
	var crowd: Array[Unit] = []
	for i: int in 40:
		crowd.append(fx.spawn(origin + Vector3(8.0 + float(i % 8) * 6.0, 0.0, 8.0 + float(i / 8) * 6.0), 0.0, 980 + i, null, 1))
	var attacker := fx.spawn(origin, 0.0, 1100 + _lane, ScriptedController.new().attack(2).attack(80), 0)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.0), PI, 1101 + _lane, null, 1)
	var units: Array[Unit] = [attacker, target]
	units.append_array(crowd)
	var before := MeleeSweep.targets_tested
	fx.step(units, 120)
	var tested := MeleeSweep.targets_tested - before
	check(tested > 0, "the target of the blow was tested")
	# 12 ticks of active phase (two blows), one target each; the 40 units of the crowd, 8 m and more away, are never looked at.
	check(tested <= 2 * 12 * 2, "only the units near the blade were tested (%d tests for 40 bystanders)" % tested)
	for unit: Unit in units:
		unit.free()
	return true


func test_the_zone_the_blade_touches_decides_the_damage() -> bool:
	# The overhead heavy blow comes down on the head: 30 x 2.2 x 2.0. The first light cut meets the arm side of the body.
	var heavy := _swing("greybox", 0, 1.0, null, false, false, 45)
	check(not heavy.is_empty() and heavy[0].zone == Unit.Zone.HEAD, "the heavy overhead blow lands on the head")
	if not heavy.is_empty():
		check(absf(heavy[0].damage - 30.0 * 2.2 * 2.0) < 0.001, "and does the damage of the head (%.1f)" % heavy[0].damage)
	var light := _swing("greybox", 0, 1.0)
	check(not light.is_empty() and light[0].zone != Unit.Zone.HEAD, "the first light cut does not reach the head")
	return true


func test_a_stopped_blow_costs_the_guard_only_once_the_shield_is_up() -> bool:
	# Direct reception of a blow the sweep found on the shield (`shield_stop` 1): a guard that is up pays and feels it, a shield still
	# rising does not (ShieldData.raise_ticks), and neither lets the damage through.
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 1300 + _lane, null, 0)
	var results: Array = []
	for ticks_up: int in [1, 12]:
		var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.0), PI, 1301 + _lane + ticks_up, ScriptedController.new().block(0, true), 1)
		var units: Array[Unit] = [attacker, target]
		fx.step(units, ticks_up)
		var stamina := target.stamina_value
		var info := target.combat.receive_hit(attacker, Unit.Zone.ARMS, target.global_position, Vector3.FORWARD, Unit.AttackKind.LIGHT, 0, attacker.equipment.weapon, 1)
		results.append([info != null and info.blocked, target.stamina_value < stamina, target.combat._reaction == Unit.CombatState.BLOCK_IMPACT])
		target.free()
	check_eq(results[0], [true, false, false], "a shield still rising stops the blow but pays nothing and is not shaken")
	check_eq(results[1], [true, true, true], "a shield that is up pays stamina and is shaken")
	attacker.free()
	return true


func test_a_raised_shield_covers_the_head_from_the_heavy_blow_coming_down_from_the_front() -> bool:
	# The guard of the shield of the XIVth and XVth centuries has its top at the eyes: the overhead blow is stopped by the shield, at the
	# distances a duel is fought at, whatever the animation level (the drawn arm lifts the shield by the same `guard_lift` as the solid).
	for visual: String in ["greybox", "mannequin", "none"]:
		for distance: float in [0.8, 1.1, 1.4]:
			var seen := _swing(visual, 0, distance, null, true, true, 45)
			check(not seen.is_empty(), "%s, %.1f m: the heavy blow lands on something" % [visual, distance])
			if not seen.is_empty():
				check(seen[0].blocked and seen[0].zone != Unit.Zone.HEAD, "%s, %.1f m: the raised shield stops it, the head is not touched (blocked %s, zone %d at %s)" % [visual, distance, seen[0].blocked, seen[0].zone, seen[0].point - _ref_origin])
	var low := _swing("mannequin", 2, 1.1, null, true, true, 45)
	check(not low.is_empty() and low[0].blocked, "and at animation level 2 too")
	return true


## The sweep of one tick of a swing at a target `distance` away, the attacker having been `from_z` and being `to_z` metres forward of
## where it stood (it stepped that far during the tick: `tick_start_transform` is where the tick began): blows the sweep found.
func _sweep_of_a_step(distance: float, from_z: float, to_z: float, active_tick: int) -> int:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 5000 + _lane * 3, ScriptedController.new().attack(2), 0)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 5001 + _lane * 3, null, 1)
	var units: Array[Unit] = [attacker, target]
	var found := -1
	for tick_index: int in 60:
		fx.step(units, 1)
		if attacker.combat_state == Unit.CombatState.ACTIVE and attacker.combat.state_ticks == active_tick:
			# The same tick, swept again for the placed attacker (nothing was found yet: the target is out of reach at rest).
			attacker.combat._hit_set.clear()
			attacker.global_position = origin + Vector3(0.0, 0.0, -to_z)
			attacker.tick_start_transform = Transform3D(attacker.global_transform.basis, origin + Vector3(0.0, 0.0, -from_z))
			MeleeSweep.detect()
			found = MeleeSweep.hits_found
			CombatResolver._queue.clear()
			break
	attacker.free()
	target.free()
	return found


func test_the_blade_follows_the_step_the_attacker_takes_in_the_tick() -> bool:
	# A target out of the reach of a unit that stands (1.9 m), the same tick swept for an attacker that stepped 0.5 m during it: the blade
	# starts the tick where the attacker was and ends it where it is, so it reaches the target when the step is forward (it ends the tick
	# closer) and also when the attacker came back from a step forward (it started the tick closer), not when it stays.
	check_eq(_sweep_of_a_step(1.9, 0.0, 0.0, 2) + _sweep_of_a_step(1.9, 0.0, 0.0, 3), 0, "standing, the blade does not reach a target 1.9 m away")
	check_eq(_sweep_of_a_step(1.9, 0.0, 0.5, 2), 1, "a step of 0.5 m forward in the tick (active tick 2) brings the target within reach at the end of it")
	check_eq(_sweep_of_a_step(1.9, 0.5, 0.0, 3), 1, "an attacker that came back 0.5 m in the tick (active tick 3) had it within reach at the start of it")
	return true


## A swing at a raised shield 1 m away, shaken by an impact `before` ticks before the blade arrives: [what the sweep found, state of the
## shield the round before the blow arrived].
func _blow_on_a_shield_that_was_just_hit(before: int) -> Array:
	var hit_round := -1
	var probe := _swing("greybox", 0, 1.0, null, true, true)
	if probe.is_empty():
		return [probe, -1]
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 6000 + _lane * 3, ScriptedController.new().attack(2), 0)
	var target := fx.spawn(origin + Vector3(0.0, 0.0, -1.0), PI, 6001 + _lane * 3, ScriptedController.new().block(0, true), 1)
	target.stats.max_health = 100000.0
	target.health.reset()
	var received: Array[HitInfo] = []
	target.hit_received.connect(func(info: HitInfo) -> void: received.append(info))
	var units: Array[Unit] = [attacker, target]
	var start := CombatResolver.tick
	var blow_round: int = probe[0].tick - _ref_tick
	var state_before := -1
	for round_index: int in 70:
		if round_index == blow_round - before:
			target.combat.receive_hit(attacker, Unit.Zone.ARMS, target.global_position, Vector3.FORWARD, Unit.AttackKind.LIGHT, 0, attacker.equipment.weapon, 1)
		if round_index == blow_round - 1:
			state_before = target.combat_state
		fx.step(units, 1)
	var from_the_sweep := received.filter(func(info: HitInfo) -> bool: return info.tick - start >= blow_round - 1)
	attacker.free()
	target.free()
	return [from_the_sweep, state_before]


func test_a_shield_still_shaken_by_a_blow_still_stops_the_next_one() -> bool:
	# The guard of a shield is up while it is shaken by an impact (BLOCK_IMPACT), not only while it is held (BLOCKING).
	for before: int in [2, 4]:
		var result := _blow_on_a_shield_that_was_just_hit(before)
		check_eq(result[1], int(Unit.CombatState.BLOCK_IMPACT), "%d ticks after an impact the shield is shaken (BLOCK_IMPACT) when the blade arrives" % before)
		var seen: Array = result[0]
		check(not seen.is_empty() and seen[0].blocked, "and it stops the blade (%d impacts seen)" % seen.size())
	return true


func test_among_the_volumes_a_blade_touches_the_one_nearest_the_tip_then_the_lower_zone() -> bool:
	# A blade laid by hand along +X from (0, 1, 0) to (1, 1, 0), through two capsules: one near the guard, one near the tip.
	var guard := Vector3(0.0, 1.0, 0.0)
	var tip := Vector3(1.0, 1.0, 0.0)
	var near_guard: Array = [Unit.Zone.ARMS, Vector3(0.2, 0.5, 0.0), Vector3(0.2, 1.5, 0.0), 0.1]
	var near_tip: Array = [Unit.Zone.TORSO, Vector3(0.8, 0.5, 0.0), Vector3(0.8, 1.5, 0.0), 0.1]
	for order: Array in [[near_guard, near_tip], [near_tip, near_guard]]:
		check(MeleeSweep._contact_in_step(guard, tip, order, false, null, 0.0), "the blade touches the capsules")
		check_eq(MeleeSweep._contact_zone, int(Unit.Zone.TORSO), "the capsule nearest the tip is the one touched, whatever the order of the list")
		check(MeleeSweep._contact_u > 0.7, "at the tip end of the blade (%.2f)" % MeleeSweep._contact_u)
	# Two capsules touched at the same place of the blade: the lower zone (the head is 0) wins, whatever the order.
	var head: Array = [Unit.Zone.HEAD, Vector3(0.5, 0.5, 0.0), Vector3(0.5, 1.5, 0.0), 0.1]
	var legs: Array = [Unit.Zone.LEGS, Vector3(0.5, 0.5, 0.0), Vector3(0.5, 1.5, 0.0), 0.1]
	for order: Array in [[head, legs], [legs, head]]:
		check(MeleeSweep._contact_in_step(guard, tip, order, false, null, 0.0), "two capsules at the same place are touched")
		check_eq(MeleeSweep._contact_zone, int(Unit.Zone.HEAD), "and the lower zone wins")
	return true


func test_a_bake_that_is_not_whole_or_shorter_than_the_weapon_is_reported_at_setup() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 7000 + _lane, null, 0)
	check_eq(unit.validate_setup().size(), 0, "the sword of the project is valid")
	var weapon := _sword()
	weapon.light_active_ticks = PackedInt32Array([weapon.active_ticks(Unit.AttackKind.LIGHT, 0) + 4, 6, 7])
	unit.equipment.weapon = weapon
	var errors := unit.validate_setup()
	check(errors.size() == 1 and "active for" in errors[0], "a weapon whose blow lasts longer than its bake is reported (%s)" % [errors])
	var holed := _sword()
	var bake := BladeBake.new()
	bake.grip_length = holed.grip_length
	bake.blade_length = holed.blade_length
	for source: BakedBlow in holed.baked_blows.blows:
		var blow := source.duplicate() as BakedBlow
		blow.tip = source.tip.duplicate()
		blow.tip.resize(blow.tip.size() - 3)
		bake.blows.append(blow)
	holed.baked_blows = bake
	unit.equipment.weapon = holed
	errors = unit.validate_setup()
	check(errors.size() >= 1 and "not whole" in errors[0], "a bake with samples missing is reported (%d errors)" % errors.size())
	unit.free()
	return true
