extends TestSuite
## Phase 2: hit reactions. The table that chooses a reaction (direction, zone, force, role), the additive
## flinch (a pure function of ticks, cut before a swing can be traced), the parry that does not flinch the
## body, nothing after death, the shove that the simulation applies, the camera shake, and the rule that
## none of it depends on the order of the units, the animation level, the camera mode or having a visual.

const EPS: float = 0.0001
const S := Unit.CombatState

var fx: Phase2Fixture
var profile: HitReactionProfile
var _spot: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	Unit.report_setup_errors = false
	profile = load("res://game/data/visual/hit_reaction_profile.tres") as HitReactionProfile


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_spot += 1
	return Vector3(-2000.0, 0.0, float(_spot) * 25.0 - 1500.0)


func _stats(health: float = 1.0e9) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


func _facts(role: int, sector: int, zone: int, heavy: bool, seed_value: int = 0) -> HitReactionFacts:
	var facts := HitReactionFacts.new()
	facts.role = role
	facts.sector = sector
	facts.zone = zone
	facts.heavy = heavy
	facts.seed_value = seed_value
	return facts


func _pick(role: int, sector: int, zone: int, heavy: bool, seed_value: int = 0) -> StringName:
	var reaction := profile.choose(_facts(role, sector, zone, heavy, seed_value))
	return reaction.id if reaction != null else &""


# --- The table ---------------------------------------------------------------------------------------

func test_the_profile_is_complete_and_every_clip_exists() -> bool:
	check(profile != null and profile.reactions.size() >= 12 and profile.rules.size() >= 12, "a table of reactions and rules (%d, %d)" % [profile.reactions.size(), profile.rules.size()])
	for rule: HitReactionRule in profile.rules:
		check(not rule.reactions.is_empty(), "every rule names a reaction")
		for id: StringName in rule.reactions:
			check(profile.reaction(id) != null, "rule reaction '%s' exists" % id)
	for reaction: HitReaction in profile.reactions:
		check(reaction.clip_state == &"" or UnitAnimationTree.LOGICAL.has(String(reaction.clip_state)), "clip state of '%s' is a logical state of the tree" % reaction.id)
		check(reaction.total_ticks() >= 1 and reaction.total_ticks() < 60, "'%s' lasts under a second (%d ticks)" % [reaction.id, reaction.total_ticks()])
	return true


func test_the_reaction_follows_direction_zone_and_force() -> bool:
	var struck := HitReactionRule.Role.STRUCK
	var sectors: Array = [[HitReactionRule.Sector.FRONT, &"front"], [HitReactionRule.Sector.BACK, &"back"], [HitReactionRule.Sector.LEFT, &"left"], [HitReactionRule.Sector.RIGHT, &"right"]]
	for pair: Array in sectors:
		check_eq(_pick(struck, pair[0], Unit.Zone.TORSO, false), StringName("%s_light" % pair[1]), "%s, light" % pair[1])
		check_eq(_pick(struck, pair[0], Unit.Zone.TORSO, true), StringName("%s_heavy" % pair[1]), "%s, heavy" % pair[1])
	check_eq(_pick(struck, HitReactionRule.Sector.FRONT, Unit.Zone.HEAD, false, 0), &"head_left", "head, light: the head snaps one way (seed 0)")
	check_eq(_pick(struck, HitReactionRule.Sector.FRONT, Unit.Zone.HEAD, false, 1), &"head_right", "head, light: or the other (seed 1)")
	check_eq(_pick(struck, HitReactionRule.Sector.FRONT, Unit.Zone.HEAD, true), &"head_heavy", "head, heavy")
	check_eq(_pick(struck, HitReactionRule.Sector.LEFT, Unit.Zone.HEAD, false), &"head_left", "head from the left")
	check_eq(_pick(struck, HitReactionRule.Sector.BACK, Unit.Zone.LEGS, true), &"legs", "legs")
	var parry := HitReactionRule.Role.PARRIED_BY_ME
	check_eq(_pick(parry, HitReactionRule.Sector.FRONT, Unit.Zone.TORSO, false), &"parry_light", "parry, light")
	check_eq(_pick(parry, HitReactionRule.Sector.FRONT, Unit.Zone.TORSO, true), &"parry_heavy", "parry, heavy")
	check_eq(_pick(HitReactionRule.Role.MY_BLADE_PARRIED, HitReactionRule.Sector.FRONT, Unit.Zone.TORSO, true), &"blade_parried_heavy", "own blade parried, heavy")
	check_eq(_pick(HitReactionRule.Role.MY_BLADE_PARRIED, HitReactionRule.Sector.FRONT, Unit.Zone.TORSO, false), &"blade_parried_light", "own blade parried, light")
	check_eq(_pick(HitReactionRule.Role.MY_BLADE_LANDED, HitReactionRule.Sector.FRONT, Unit.Zone.TORSO, false), &"blade_landed", "own blade lands")
	check_eq(_pick(HitReactionRule.Role.CLASH, HitReactionRule.Sector.FRONT, Unit.Zone.TORSO, false), &"clash", "clash")
	# Heavy is a heavy attack or a big blow.
	check(profile.is_heavy(0.0, Unit.AttackKind.HEAVY), "a heavy attack is heavy")
	check(profile.is_heavy(profile.heavy_damage, Unit.AttackKind.LIGHT), "a blow of heavy damage is heavy")
	check(not profile.is_heavy(profile.heavy_damage - 1.0, Unit.AttackKind.LIGHT), "a light blow is light")
	return true


func test_the_sector_is_read_from_the_way_the_body_is_pushed() -> bool:
	# Unit looking along -Z (yaw 0): pushed along +Z, the blow came from the front.
	check_eq(profile.sector_of(Vector3(0, 0, 1), 0.0), HitReactionRule.Sector.FRONT, "pushed back: from the front")
	check_eq(profile.sector_of(Vector3(0, 0, -1), 0.0), HitReactionRule.Sector.BACK, "pushed forward: from behind")
	check_eq(profile.sector_of(Vector3(1, 0, 0), 0.0), HitReactionRule.Sector.LEFT, "pushed right: from the left")
	check_eq(profile.sector_of(Vector3(-1, 0, 0), 0.0), HitReactionRule.Sector.RIGHT, "pushed left: from the right")
	check_eq(profile.sector_of(Vector3(0, 0, -1), PI), HitReactionRule.Sector.FRONT, "turned around: the same push is now a blow from the front")
	return true


func test_the_envelope_rises_holds_and_lets_go() -> bool:
	for reaction: HitReaction in profile.reactions:
		check(absf(reaction.envelope(0)) < 0.5, "'%s' starts soft" % reaction.id)
		var peak := 0.0
		for tick: int in reaction.total_ticks() + 2:
			var value := reaction.envelope(tick)
			check(value >= 0.0 and value <= 1.0 + EPS, "'%s' stays in 0..1" % reaction.id)
			peak = maxf(peak, value)
		check(peak > 0.95, "'%s' reaches its full strength (%.2f)" % [reaction.id, peak])
		check(reaction.envelope(reaction.total_ticks() + 1) == 0.0, "'%s' is over after its total duration" % reaction.id)
	return true


# --- The flinch on the body ---------------------------------------------------------------------------

func _chest_basis(unit: Unit) -> Basis:
	var skeleton: Skeleton3D = (unit.visual as UnitVisual).get_skeleton()
	return skeleton.get_bone_global_pose(skeleton.find_bone("UpperChest")).basis


## World vector from the hips to the head: the line of the spine.
func _spine(unit: Unit) -> Vector3:
	var skeleton: Skeleton3D = (unit.visual as UnitVisual).get_skeleton()
	var hips := skeleton.get_bone_global_pose(skeleton.find_bone("Hips")).origin
	var head := skeleton.get_bone_global_pose(skeleton.find_bone("Head")).origin
	return skeleton.global_basis * (head - hips)


func _info(direction: Vector3, attacker: Unit = null, target: Unit = null, blocked: bool = false, heavy: bool = false) -> HitInfo:
	var info := HitInfo.new()
	info.direction = direction
	info.attacker = attacker
	info.target = target
	info.blocked = blocked
	info.zone = Unit.Zone.TORSO
	info.damage = 10.0
	info.attack_kind = Unit.AttackKind.HEAVY if heavy else Unit.AttackKind.LIGHT
	info.point = target.global_position + Vector3.UP if target != null else Vector3.ZERO
	info.tick = CombatResolver.tick
	return info


## Two identical units; the second one has no reaction table: it plays the same hit clip but gets no
## additive push, so the difference between them is the flinch alone.
func _twins(heavy: bool, ticks: int) -> Array:
	var units: Array[Unit] = []
	for plain: bool in [true, false]:
		var unit := fx.spawn(_origin(), 0.0, 6000, null, 0, _stats())
		if plain:
			(unit.visual as UnitVisual).reaction_profile = null
		units.append(unit)
	fx.step(units, 12)
	for unit: Unit in units:
		unit.hit_received.emit(_info(Vector3(0, 0, 1), null, unit, false, heavy))
	fx.step(units, ticks)
	return units


func test_a_blow_leans_the_torso_away_and_lets_it_go() -> bool:
	var units := _twins(false, 4)
	var plain := _chest_basis(units[0])
	var pushed := _chest_basis(units[1])
	var angle := rad_to_deg(plain.get_rotation_quaternion().angle_to(pushed.get_rotation_quaternion()))
	check(angle > 3.0 and angle < 25.0, "the chest leans a few degrees on top of the clip (%.1f)" % angle)
	check(_spine(units[1]).z > _spine(units[0]).z + 0.01, "the torso is pushed along the blow (spine z %.3f -> %.3f)" % [_spine(units[0]).z, _spine(units[1]).z])
	fx.step(units, 40)
	var settled := rad_to_deg(_chest_basis(units[0]).get_rotation_quaternion().angle_to(_chest_basis(units[1]).get_rotation_quaternion()))
	check(settled < 0.5, "and it comes back (%.2f deg)" % settled)
	_free(units)
	return true


func test_a_heavy_blow_pushes_more_than_a_light_one() -> bool:
	var leans: Array[float] = []
	for heavy: bool in [false, true]:
		var units := _twins(heavy, 5)
		leans.append(rad_to_deg(_chest_basis(units[0]).get_rotation_quaternion().angle_to(_chest_basis(units[1]).get_rotation_quaternion())))
		_free(units)
	check(leans[1] > leans[0] + 2.0, "heavy %.1f deg against light %.1f deg" % [leans[1], leans[0]])
	return true


func test_the_flinch_is_gone_before_a_swing_can_be_traced() -> bool:
	# Same swing, with and without a blow received just before the swing: the blade is where it would have been.
	var traces: Array = []
	for hit: bool in [false, true]:
		var origin := _origin()
		var unit := fx.spawn(origin, 0.0, 6200, ScriptedController.new().attack(20), 0, _stats())
		var list: Array[Unit] = [unit]
		var seen: Array = []
		for i: int in 80:
			if hit and i == 18:
				unit.hit_received.emit(_info(Vector3(0, 0, 1), null, unit, false, true))
			fx.step(list)
			if unit.combat_state == S.ACTIVE or (unit.combat_state == S.WINDUP and unit.state_progress > 0.5):
				var points := unit.weapon_trace_points()
				var guard := points[0].global_position - origin
				var tip := points[1].global_position - origin
				seen.append([i, snappedf(guard.x, 0.0001), snappedf(guard.y, 0.0001), snappedf(tip.z, 0.0001)])
		traces.append(seen)
		unit.free()
	check(not (traces[0] as Array).is_empty(), "the swing was traced")
	check_eq(traces[1], traces[0], "a blow received at the start of a wind-up does not move the blade the simulation reads")
	return true


func test_a_unit_that_is_swinging_does_not_flinch() -> bool:
	var units: Array[Unit] = []
	for plain: bool in [true, false]:
		var unit := fx.spawn(_origin(), 0.0, 6300, ScriptedController.new().attack(5), 0, _stats())
		if plain:
			(unit.visual as UnitVisual).reaction_profile = null
		units.append(unit)
	fx.step(units, 8)
	check(units[1].combat_state == S.WINDUP, "in wind-up")
	var emitted: Array = []
	(units[1].visual as UnitVisual).flinched.connect(func(reaction: HitReaction, _push: Vector3, _scale: float) -> void: emitted.append(reaction.id))
	for unit: Unit in units:
		unit.hit_received.emit(_info(Vector3(0, 0, 1), null, unit, false, true))
	fx.step(units, 3)
	check(emitted.size() == 1, "the camera and the sound are told (%s)" % [emitted])
	var drift := rad_to_deg(_chest_basis(units[0]).get_rotation_quaternion().angle_to(_chest_basis(units[1]).get_rotation_quaternion()))
	check(drift < 0.5, "but the body keeps its swing (%.2f deg from the same swing without a table)" % drift)
	_free(units)
	return true


func test_no_reaction_after_death() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 6400, null, 0, _stats())
	var list: Array[Unit] = [unit]
	fx.step(list, 5)
	var emitted: Array = []
	(unit.visual as UnitVisual).flinched.connect(func(reaction: HitReaction, _push: Vector3, _scale: float) -> void: emitted.append(reaction.id))
	unit.combat.kill()
	fx.step(list, 3)
	var count := emitted.size()
	unit.hit_received.emit(_info(Vector3(0, 0, 1), null, unit))
	unit.shield_clashed.emit(unit, Vector3.ZERO, 1.0)
	fx.step(list, 3)
	check_eq(emitted.size(), count, "a dead unit reacts to nothing")
	unit.free()
	return true


# --- Parry, rebound, clash ------------------------------------------------------------------------------

func _duel(attacker_script: UnitController, victim_script: UnitController, gap: float = 1.2, ids: Vector2i = Vector2i(6500, 6501)) -> Array[Unit]:
	var origin := _origin()
	var victim := fx.spawn(origin, 0.0, ids.x, victim_script, 0, _stats())
	var attacker := fx.spawn(origin + Vector3(0.0, 0.0, -gap), PI, ids.y, attacker_script, 1, _stats())
	return [victim, attacker]


func test_a_parried_blow_does_not_play_a_hit_clip_and_gives_a_parry_reaction() -> bool:
	var duel := _duel(ScriptedController.new().look(0, PI).attack(30), ScriptedController.new().block(0, true))
	var victim := duel[0]
	var attacker := duel[1]
	var ids: Array = []
	var attacker_ids: Array = []
	(victim.visual as UnitVisual).flinched.connect(func(reaction: HitReaction, _push: Vector3, _scale: float) -> void: ids.append(reaction.id))
	(attacker.visual as UnitVisual).flinched.connect(func(reaction: HitReaction, _push: Vector3, _scale: float) -> void: attacker_ids.append(reaction.id))
	var blocked := [0]
	victim.blocked.connect(func(_info: HitInfo) -> void: blocked[0] += 1)
	var states: Array[StringName] = []
	for i: int in 120:
		fx.step(duel)
		states.append((victim.visual as UnitVisual).current_state())
	check(blocked[0] >= 1, "the shield took the blow (%d)" % blocked[0])
	check(ids.size() >= 1 and ids.all(func(id: StringName) -> bool: return String(id).begins_with("parry")), "the one who parries gets a parry reaction (%s)" % [ids])
	check(not states.any(func(name: StringName) -> bool: return String(name).begins_with("Hit")), "and no hit clip at all")
	check(attacker_ids.any(func(id: StringName) -> bool: return String(id).begins_with("blade_parried")), "the attacker's blade is told it was parried (%s)" % [attacker_ids])
	check(victim.health_value > victim.stats.max_health - 20.0, "only the chip damage a parry lets through (%.1f)" % (victim.stats.max_health - victim.health_value))
	_free(duel)
	return true


func test_a_blow_that_lands_flinches_the_victim_and_stops_the_blade() -> bool:
	var duel := _duel(ScriptedController.new().look(0, PI).attack(30), null)
	var victim := duel[0]
	var attacker := duel[1]
	var ids: Array = []
	var attacker_ids: Array = []
	(victim.visual as UnitVisual).flinched.connect(func(reaction: HitReaction, _push: Vector3, _scale: float) -> void: ids.append(reaction.id))
	(attacker.visual as UnitVisual).flinched.connect(func(reaction: HitReaction, _push: Vector3, _scale: float) -> void: attacker_ids.append(reaction.id))
	var states: Array[StringName] = []
	for i: int in 120:
		fx.step(duel)
		states.append((victim.visual as UnitVisual).current_state())
	check(victim.health_value < victim.stats.max_health, "the blow landed")
	check(ids.size() >= 1 and not ids.any(func(id: StringName) -> bool: return String(id).begins_with("parry")), "the victim flinches (%s)" % [ids])
	check(states.has(&"HitFront"), "with the hit clip from the front")
	check(attacker_ids.has(&"blade_landed"), "the attacker's blade stops (%s)" % [attacker_ids])
	_free(duel)
	return true


# --- Camera shake ----------------------------------------------------------------------------------------

func test_the_camera_shakes_a_little_and_calms_down() -> bool:
	var unit := fx.spawn(_origin(), 0.0, 6600, null, 0, _stats())
	var rig := UnitCameraRig.new()
	rig.target = unit
	fx.root.add_child(rig)
	await tree.process_frame
	await tree.process_frame
	var settings: UnitCameraSettings = rig.settings
	check(settings.shake_max_degrees > 0.0 and settings.shake_max_degrees <= 3.0, "the shake is sober (%.1f deg at most)" % settings.shake_max_degrees)
	(unit.visual as UnitVisual).flinched.emit(profile.reaction(&"front_heavy"), Vector3(0, 0, 1), 1.0)
	check(rig._trauma > 0.3, "a heavy blow shakes the camera (trauma %.2f)" % rig._trauma)
	var worst := 0.0
	for i: int in 30:
		rig._process(1.0 / 60.0)
		worst = maxf(worst, maxf(absf(rig.camera.rotation.x), maxf(absf(rig.camera.rotation.y), absf(rig.camera.rotation.z))))
	check(worst <= deg_to_rad(settings.shake_max_degrees) + EPS, "never more than the maximum (%.2f deg)" % rad_to_deg(worst))
	for i: int in 180:
		rig._process(1.0 / 60.0)
	check(rig._trauma == 0.0 and rig.camera.rotation == Vector3.ZERO, "and it calms down")
	(unit.visual as UnitVisual).flinched.emit(profile.reaction(&"parry_light"), Vector3(0, 0, 1), 1.0)
	check(rig._trauma < 0.2, "a light parry hardly moves it")
	rig.free()
	unit.free()
	return true



func test_the_shake_follows_the_intensity_preference() -> bool:
	var peaks: Array[float] = []
	for intensity: float in [0.0, 1.0, 2.0]:
		var unit := fx.spawn(_origin(), 0.0, 6601, null, 0, _stats())
		var prefs := PlayerPreferences.new()
		prefs.camera_shake_intensity = intensity
		var rig := UnitCameraRig.new()
		rig.preferences = prefs
		rig.target = unit
		fx.root.add_child(rig)
		await tree.process_frame
		await tree.process_frame
		(unit.visual as UnitVisual).flinched.emit(profile.reaction(&"front_heavy"), Vector3(0, 0, 1), 1.0)
		var worst := 0.0
		for i: int in 30:
			rig._process(1.0 / 60.0)
			worst = maxf(worst, maxf(absf(rig.camera.rotation.x), maxf(absf(rig.camera.rotation.y), absf(rig.camera.rotation.z))))
		peaks.append(worst)
		rig.free()
		unit.free()
	check(peaks[0] == 0.0, "intensity 0 turns the shake off (%.4f rad)" % peaks[0])
	check(peaks[1] > 0.0, "intensity 1 shakes (%.4f rad)" % peaks[1])
	check(absf(peaks[2] - 2.0 * peaks[1]) <= 1e-4, "intensity 2 doubles it (%.4f vs %.4f rad)" % [peaks[2], peaks[1]])
	return true

# --- Order and visual independence -------------------------------------------------------------------------

func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		unit.free()


func _spawn(position: Vector3, yaw: float, unit_id: int, controller: UnitController, army_id: int, bare: bool) -> Unit:
	if not bare:
		return fx.spawn(position, yaw, unit_id, controller, army_id, _stats(), false)
	var unit := UnitSpawner.UNIT_SCENE.instantiate() as Unit
	var visual := unit.get_node("Visual")
	unit.remove_child(visual)
	visual.free()
	unit.stats = _stats()
	unit.unit_id = unit_id
	unit.army_id = army_id
	unit.auto_tick = true
	unit.position = position
	unit.rotation.y = yaw
	fx.root.add_child(unit)
	unit.set_controller(controller)
	return unit


## A fight with a charge, a clash, blows, parries and a heavy blow, ticked by the engine's physics frames
## (a hand-stepped unit moves by the frame time, not the tick); the trace is everything the simulation made of it.
func _fight(swapped_creation: bool, bare: bool, lod: int, first_person: bool, attacks: bool = true, reactions: bool = true) -> Dictionary:
	var origin := Vector3(-2500.0, 0.0, 1500.0) # the same place every time: no rounding difference between runs
	var script_a := ScriptedController.new().block(0, true).move(20, Vector2(0.0, 1.0)).move(100, Vector2.ZERO).block(130, false)
	var script_b := ScriptedController.new().look(0, PI).block(0, true).move(20, Vector2(0.0, 1.0)).sprint(20, true).move(100, Vector2.ZERO).sprint(100, false)
	if attacks:
		script_a.attack(140).attack(175, 40).block(230, true)
		script_b.block(170, false).attack(185).block(230, true)
	var a: Unit
	var b: Unit
	if swapped_creation:
		b = _spawn(origin + Vector3(0.0, 0.0, -4.0), PI, 6701, script_b, 1, bare)
		a = _spawn(origin, 0.0, 6700, script_a, 0, bare)
	else:
		a = _spawn(origin, 0.0, 6700, script_a, 0, bare)
		b = _spawn(origin + Vector3(0.0, 0.0, -4.0), PI, 6701, script_b, 1, bare)
	if not bare:
		for unit: Unit in [a, b]:
			(unit.visual as UnitVisual).set_animation_lod(lod)
		(a.visual as UnitVisual).set_first_person(first_person)
		if not reactions:
			for unit: Unit in [a, b]:
				(unit.visual as UnitVisual).reaction_profile = null
	var log: Array = []
	var started := CombatResolver.tick
	for pair: Array in [["A", a], ["B", b]]:
		var tag: String = pair[0]
		var unit: Unit = pair[1]
		unit.hit_received.connect(func(info: HitInfo) -> void: log.append([tag, "hit", CombatResolver.tick - started, info.zone, snappedf(info.damage, 0.001), info.blocked]))
		unit.shield_clashed.connect(func(other: Unit, _point: Vector3, strength: float) -> void: log.append([tag, "clash", other.unit_id, snappedf(strength, 0.0001), CombatResolver.tick - started]))
	var trace: Array = []
	for i: int in 270:
		await tree.physics_frame
		trace.append([a.global_position - origin, b.global_position - origin, a.combat_state, b.combat_state, snappedf(a.health_value, 0.001), snappedf(b.health_value, 0.001), snappedf(a.stamina_value, 0.001), snappedf(b.stamina_value, 0.001)])
	a.free()
	b.free()
	return {"log": log, "trace": trace}


func _compare(label: String, run: Dictionary, reference: Dictionary) -> void:
	check_eq(run["log"], reference["log"], "%s: the same blows, parries and clashes" % label)
	var first_difference := -1
	var trace: Array = run["trace"]
	var expected: Array = reference["trace"]
	for i: int in expected.size():
		if trace[i] != expected[i]:
			first_difference = i
			break
	check(first_difference < 0, "%s: identical tick by tick (first difference at %d: %s against %s)" % [label, first_difference, trace[first_difference] if first_difference >= 0 else "", expected[first_difference] if first_difference >= 0 else ""])


func test_blows_parries_clashes_and_shoves_are_the_same_in_every_order_and_camera_mode() -> bool:
	await tree.physics_frame
	await tree.physics_frame
	var reference: Dictionary = await _fight(false, false, 0, false)
	var hits: Array = (reference["log"] as Array).filter(func(entry: Array) -> bool: return entry[1] == "hit")
	var clashes: Array = (reference["log"] as Array).filter(func(entry: Array) -> bool: return entry[1] == "clash")
	check(hits.size() >= 2, "the fight has blows (%d)" % hits.size())
	check(hits.any(func(entry: Array) -> bool: return entry[5]), "and parries")
	check(hits.any(func(entry: Array) -> bool: return not entry[5]), "and blows that land")
	check(clashes.size() >= 2, "and a clash told to both (%d)" % clashes.size())
	_compare("tree order swapped", await _fight(true, false, 0, false), reference)
	_compare("first person on A", await _fight(false, false, 0, true), reference)
	return true


func test_clashes_and_shoves_do_not_depend_on_the_visual_or_its_animation_level() -> bool:
	# Without blows (a unit without a visual has no hit zones, and the blade of a far unit is read from a
	# coarser pose by design): the charge, the clash and the shoves are the same.
	var reference: Dictionary = await _fight(false, false, 0, false, false)
	check((reference["log"] as Array).any(func(entry: Array) -> bool: return entry[1] == "clash"), "there is a clash")
	_compare("without a visual", await _fight(false, true, 0, false, false), reference)
	_compare("without a visual, swapped", await _fight(true, true, 0, false, false), reference)
	_compare("animation level 1", await _fight(false, false, 1, false, false), reference)
	_compare("animation level 2", await _fight(false, false, 2, false, false), reference)
	return true


func test_the_blade_stop_and_rebound_never_reach_the_simulation_at_any_animation_level() -> bool:
	# The stop and the rebound move the sword on screen, once per frame; the blade the simulation reads is the one
	# of the pose, whatever the animation level (1: the pose is evaluated one tick in four; 2: never) and
	# however many frames were drawn. Blows, parries and positions are the same with and without them.
	for lod: int in [0, 1]:
		var with_reactions: Dictionary = await _fight(false, false, lod, false)
		var without: Dictionary = await _fight(false, false, lod, false, true, false)
		check((with_reactions["log"] as Array).any(func(entry: Array) -> bool: return entry[1] == "hit"), "animation level %d: the fight has blows" % lod)
		_compare("animation level %d, with the blade stop and rebound against without" % lod, with_reactions, without)
	return true


func test_the_drawn_sword_offset_is_never_read_by_the_trace_at_any_animation_level() -> bool:
	# Two identical swinging units; on one the blade stop is on screen, frame after frame (a `_process` after
	# every tick, as the engine does). The trace points the simulation reads are the same on both, tick by tick.
	var reaction: HitReaction = UnitVisual.DEFAULT_REACTIONS.reaction(&"blade_landed")
	check(reaction != null and reaction.blade_stop_seconds > 0.0, "the profile has a blade that stops")
	for lod: int in [0, 1, 2]:
		var units: Array[Unit] = []
		var origins: Array[Vector3] = []
		for k: int in 2:
			var origin := Vector3(-2500.0, 0.0, 1700.0 + float(k) * 30.0 + float(lod) * 60.0)
			origins.append(origin)
			units.append(fx.spawn(origin, 0.0, 6800 + lod, ScriptedController.new().attack(14).attack(60), 0, _stats()))
			(units[k].visual as UnitVisual).set_animation_lod(lod)
		fx.step(units, 6)
		var shown := units[1].visual as UnitVisual
		shown._blade_reaction = reaction
		shown._blade_dir = Vector3(0.0, 0.0, -1.0)
		shown._blade_point = units[1].global_position + Vector3(0.0, 1.0, -0.8)
		shown._blade_start = shown._tick
		var same := true
		var first_difference := -1
		for i: int in 120:
			fx.step(units)
			var read: Array[Vector3] = [] # what the simulation reads at the end of the tick
			for k: int in 2:
				for point: Node3D in units[k].weapon_trace_points():
					read.append(point.global_position - origins[k])
			shown._process(1.0 / 60.0) # then the frame is drawn, with the offset
			shown._blade_start = maxi(shown._blade_start, shown._tick - 3) # keeps the offset on during the whole swing
			if not read[0].is_equal_approx(read[2]) or not read[1].is_equal_approx(read[3]):
				same = false
				if first_difference < 0:
					first_difference = i
		check(same, "animation level %d: the trace points are the same with the offset drawn (first difference at tick %d)" % [lod, first_difference])
		_free(units)
	return true


# --- The shove the simulation applies -------------------------------------------------------------------------

func test_a_blow_that_lands_shoves_the_victim_a_little_and_never_far() -> bool:
	var duel := _duel(ScriptedController.new().look(0, PI).attack(30, 40), null, 1.2)
	var victim := duel[0]
	var start := victim.global_position
	var rules: HitReactionRules = victim.combat.reactions
	var farthest := 0.0
	for i: int in 160:
		fx.step(duel)
		farthest = maxf(farthest, victim.global_position.distance_to(start))
	check(victim.health_value < victim.stats.max_health, "the blow landed")
	check(farthest > 0.05, "the victim is moved (%.2f m)" % farthest)
	check(farthest < 3.0, "but not far (%.2f m)" % farthest)
	check(rules != null and rules.shove_heavy > rules.shove_light, "a heavy blow shoves more than a light one")
	_free(duel)
	return true


func test_a_parry_pushes_the_one_who_parries_back_more_for_a_heavy_blow() -> bool:
	var moved: Array[float] = []
	var heavy_parried := false
	for heavy: bool in [false, true]:
		var attacker_script := ScriptedController.new().look(0, PI).attack(30, 40 if heavy else 1)
		var duel := _duel(attacker_script, ScriptedController.new().block(0, true), 1.3)
		var victim := duel[0]
		var start := victim.global_position
		var farthest := 0.0
		var parried: Array[int] = [0]
		victim.blocked.connect(func(_info: HitInfo) -> void: parried[0] += 1)
		var over_the_shield: Array[int] = [0]
		victim.hit_received.connect(func(info: HitInfo) -> void: over_the_shield[0] += 1 if (not info.blocked and info.zone == Unit.Zone.HEAD) else 0)
		for i: int in 140:
			fx.step(duel)
			farthest = maxf(farthest, victim.global_position.distance_to(start))
		if heavy:
			# The overhead blow comes down on the head, whose top clears the raised shield (shield top 1.57 m, head 1.5 to 1.8 m): the
			# blade is stopped by what it meets first (TECH 5.10). Parried when the shield is met first, the head otherwise.
			check(parried[0] >= 1 or over_the_shield[0] >= 1, "the heavy blow is parried, or lands on the head above the shield")
			heavy_parried = parried[0] >= 1
		else:
			check(parried[0] >= 1, "parried (light)")
		moved.append(farthest)
		_free(duel)
	if heavy_parried:
		check(moved[1] > moved[0] + 0.03, "a heavy parried blow pushes further (%.2f m against %.2f m)" % [moved[1], moved[0]])
	return true
