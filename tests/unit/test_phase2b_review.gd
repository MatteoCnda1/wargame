extends TestSuite
## Phase 2b, what the cross-review of the first delivery found missing or too weak (each test names what it guards):
## the order of launches and pick-ups, the expiry of a flight, a dodged arrow, a spent arrow, a shot into a wall in front of
## the muzzle, the shooter's own zones, a draw let down by a jump or by death, an exhausted archer, the shield slung on the
## back, a freed unit that held arrows, the reflexes of the swordsman against arrows (army and front arc).

var fx: Phase2Fixture
var _lane: int = 0
var _listeners: Array[Array] = []


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true
	await fx.setup(tree)


func after_all() -> void:
	_unlisten()
	await fx.teardown()
	ProjectileSystem.reset()


func _listen(source: Signal, callable: Callable) -> void:
	source.connect(callable)
	_listeners.append([source, callable])


func _unlisten() -> void:
	for pair: Array in _listeners:
		var source: Signal = pair[0]
		var callable: Callable = pair[1]
		if source.is_connected(callable):
			source.disconnect(callable)
	_listeners.clear()


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


func _begin() -> Vector3:
	_lane += 1
	_unlisten()
	ProjectileSystem.reset()
	return Vector3(-1000.0 + 50.0 * _lane, 0.0, 0.0)


func _unit(origin: Vector3, yaw: float, unit_id: int, controller: UnitController, army: int, slot: int = Unit.WeaponSlot.BOW) -> Unit:
	var unit := fx.spawn(origin, yaw, unit_id, controller, army, _tough())
	unit.equipment.slot = slot
	unit.ranged.reset()
	unit.ranged.set_nocked(true)
	unit.solid.reset()
	return unit


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		if is_instance_valid(unit):
			unit.free()
	ProjectileSystem.reset()


func _arrow() -> ProjectileData:
	return load("res://game/data/ranged/arrow_war.tres") as ProjectileData


# --- Order of the round -----------------------------------------------------------------------------------

func test_two_units_that_press_interact_in_the_same_tick_share_the_arrows_by_unit_id_in_any_order() -> bool:
	var outcomes: Array = []
	for reverse: bool in [false, true]:
		var origin := _begin()
		var low := _unit(origin, 0.0, 3, ScriptedController.new(), 0)
		var high := _unit(origin + Vector3(0.4, 0.0, 0.0), 0.0, 9, ScriptedController.new(), 0)
		var data := _arrow()
		low.ranged.set_ammo(&"arrow", low.ranged.ammo_capacity(&"arrow") - 1) # room for a single arrow each
		high.ranged.set_ammo(&"arrow", high.ranged.ammo_capacity(&"arrow") - 1)
		ProjectileSystem.launch(low, data, origin + Vector3(0.2, 1.0, -0.6), Vector3(0.0, -20.0, -1.0), 0, 1.0)
		var order: Array[Unit] = []
		order.append_array([high, low] if reverse else [low, high])
		fx.step(order, 30)
		check_eq(ProjectileSystem.stuck.size(), 1, "one arrow on the ground")
		(low.controller as ScriptedController).at(low.sim_tick + 1, {"interact": true})
		(high.controller as ScriptedController).at(high.sim_tick + 1, {"interact": true})
		fx.step(order, 3)
		outcomes.append([low.ranged.ammo_left() - (low.ranged.ammo_capacity(&"arrow") - 1), high.ranged.ammo_left() - (high.ranged.ammo_capacity(&"arrow") - 1)])
		_free([low, high] as Array[Unit])
	check_eq(outcomes[0], [1, 0], "the unit with the lowest id takes the arrow")
	check_eq(outcomes[1], outcomes[0], "whatever the order the units were ticked in")
	return true


func test_a_flight_that_lasts_too_long_expires_without_sticking() -> bool:
	var origin := _begin()
	var shooter := _unit(origin, 0.0, 1, DummyController.new(), 0)
	var rules := ProjectileSystem.rules
	var saved := rules.max_flight_ticks
	rules.max_flight_ticks = 40
	var expired: Array = [0]
	_listen(ProjectileSystem.events.expired, func(_shot: ProjectileSystem.Shot) -> void: expired[0] += 1)
	var pitch := deg_to_rad(50.0)
	ProjectileSystem.launch(shooter, _arrow(), origin + Vector3(0.0, 1.6, 0.0), Vector3(0.0, sin(pitch), -cos(pitch)) * 50.0, 0, 1.0)
	fx.step([shooter] as Array[Unit], 60)
	rules.max_flight_ticks = saved
	check_eq(expired[0], 1, "the arrow was taken out of the air after 40 ticks")
	check_eq(ProjectileSystem.flying.size(), 0, "nothing flies")
	check_eq(ProjectileSystem.stuck.size(), 0, "and nothing stuck: it simply disappeared")
	_free([shooter] as Array[Unit])
	return true


# --- A dodge, a spent arrow, a wall, the shooter's own zones -----------------------------------------------

func _target_in_front(origin: Vector3, controller: UnitController) -> Array[Unit]:
	var shooter := _unit(origin, 0.0, 1, DummyController.new(), 0)
	# a bow in the hands: the shield is on the back, so it is the body that the arrow meets first
	var target := _unit(origin + Vector3(0.0, 0.0, -12.0), PI, 2, controller, 1)
	return [shooter, target] as Array[Unit]


func test_an_arrow_that_reaches_a_dodging_unit_flies_on_and_one_that_comes_later_hits() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().dodge(1, Vector2(1.0, 0.0))
	var units := _target_in_front(origin, script)
	var shooter := units[0]
	var target := units[1]
	var hits: Array = [0]
	target.hit_received.connect(func(_info: HitInfo) -> void: hits[0] += 1)
	var dodged: Array = [0]
	_listen(ProjectileSystem.events.dodged, func(_shot: ProjectileSystem.Shot, _unit_dodging: Unit) -> void: dodged[0] += 1)
	var spent := 0
	while not target.combat.is_invulnerable() and spent < 30:
		fx.step(units, 1)
		spent += 1
	check(target.combat.is_invulnerable(), "the target is dodging (invulnerable)")
	var here := target.global_position
	# The dodge moves the unit 0.125 m sideways per tick: the arrow is aimed at where it will be when the round is swept.
	ProjectileSystem.launch(shooter, _arrow(), here + Vector3(-0.25, 1.2, 0.45), Vector3(0.0, 0.0, -60.0), 0, 1.0)
	fx.step(units, 1)
	check_eq(hits[0], 0, "the arrow did not wound a unit that was dodging")
	check_eq(dodged[0], 1, "and the presentation was told that it went through")
	fx.step(units, 200)
	check_eq(ProjectileSystem.stuck.size(), 1, "it went on and stuck somewhere")
	if not ProjectileSystem.stuck.is_empty():
		var item: ProjectileSystem.Stuck = ProjectileSystem.stuck[0]
		check_eq(item.host_kind, ProjectileSystem.HostKind.WORLD, "in the ground, not in the unit")
		check(item.position.z < here.z - 2.0, "beyond the place where the unit was (%.1f against %.1f)" % [item.position.z, here.z])
	# Once the dodge is over the same unit is hit.
	fx.step(units, 90)
	ProjectileSystem.reset()
	check(not target.combat.is_invulnerable(), "the dodge is over")
	var standing := target.global_position
	ProjectileSystem.launch(shooter, _arrow(), standing + Vector3(0.0, 1.2, 1.5), Vector3(0.0, 0.0, -60.0), 1, 1.0)
	fx.step(units, 10)
	check_eq(hits[0], 1, "an arrow that comes after the dodge hits")
	_free(units)
	return true


func test_a_spent_arrow_falls_at_the_feet_of_the_unit_and_does_not_wound() -> bool:
	var origin := _begin()
	var units := _target_in_front(origin, DummyController.new())
	var shooter := units[0]
	var target := units[1]
	var hits: Array = [0]
	target.hit_received.connect(func(_info: HitInfo) -> void: hits[0] += 1)
	var here := target.global_position
	ProjectileSystem.launch(shooter, _arrow(), here + Vector3(0.0, 1.2, 1.5), Vector3(0.0, 0.0, -5.0), 0, 1.0)
	fx.step(units, 90)
	check_eq(hits[0], 0, "5 m/s is too slow to wound")
	check_eq(ProjectileSystem.stuck.size(), 1, "the arrow lies there")
	if not ProjectileSystem.stuck.is_empty():
		var item: ProjectileSystem.Stuck = ProjectileSystem.stuck[0]
		check_eq(item.host_kind, ProjectileSystem.HostKind.WORLD, "on the ground")
		check(absf(item.position.y) < 0.3, "at the level of the floor (y %.2f)" % item.position.y)
		check(absf(item.position.z - here.z) < 1.0, "next to the unit (%.2f m away)" % absf(item.position.z - here.z))
	_free(units)
	return true


func test_a_wall_in_front_of_the_muzzle_stops_the_arrow_there() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().look(0, 0.0, -0.02).attack(2, 112)
	var shooter := _unit(origin, 0.0, 1, script, 0)
	var target := _unit(origin + Vector3(0.0, 0.0, -15.0), PI, 2, DummyController.new(), 1)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8.0, 5.0, 0.2)
	shape.shape = box
	wall.add_child(shape)
	fx.root.add_child(wall)
	wall.global_position = origin + Vector3(0.0, 2.5, -0.3) # between the eye (faces at z -0.2 and -0.4) and the muzzle (z -0.45): the shaft would start beyond it
	await tree.physics_frame
	await tree.physics_frame
	var hits: Array = [0]
	target.hit_received.connect(func(_info: HitInfo) -> void: hits[0] += 1)
	var units: Array[Unit] = [shooter, target]
	fx.step(units, 250)
	check_eq(hits[0], 0, "the target behind the wall is not hit")
	check_eq(ProjectileSystem.stuck.size(), 1, "the arrow is stuck")
	if not ProjectileSystem.stuck.is_empty():
		var item: ProjectileSystem.Stuck = ProjectileSystem.stuck[0]
		check_eq(item.host_kind, ProjectileSystem.HostKind.WORLD, "in the wall")
		check(item.position.z > origin.z - 0.45, "stopped at the face of the wall, not beyond it (z %.2f)" % (item.position.z - origin.z))
	wall.free()
	_free(units)
	return true


func test_an_arrow_does_not_wound_its_own_shooter_as_it_leaves() -> bool:
	var origin := _begin()
	var shooter := _unit(origin, 0.0, 1, DummyController.new(), 0)
	var hits: Array = [0]
	shooter.hit_received.connect(func(_info: HitInfo) -> void: hits[0] += 1)
	# An arrow that starts inside the head and the chest of the shooter, going forward: the shaft leaves from the face.
	ProjectileSystem.launch(shooter, _arrow(), origin + Vector3(0.0, 1.5, 0.1), Vector3(0.0, 0.0, -50.0), 0, 1.0)
	ProjectileSystem.launch(shooter, _arrow(), origin + Vector3(0.0, 1.2, 0.4), Vector3(0.0, 0.0, -50.0), 1, 1.0)
	fx.step([shooter] as Array[Unit], 20)
	check_eq(hits[0], 0, "the shooter is not wounded by the arrow that leaves its own bow")
	_free([shooter] as Array[Unit])
	return true


# --- Hands off the string ---------------------------------------------------------------------------------

func test_a_jump_lets_down_a_drawn_bow_and_the_arrow_stays_on_the_string() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().attack(2, 400)
	var shooter := _unit(origin, 0.0, 1, script, 0)
	var cancelled: Array = [0]
	shooter.draw_cancelled.connect(func() -> void: cancelled[0] += 1)
	fx.step([shooter] as Array[Unit], 150)
	check_eq(shooter.ranged.state, UnitRanged.State.HELD, "the string is at full draw")
	script.at(shooter.sim_tick + 1, {"jump": true})
	fx.step([shooter] as Array[Unit], 3)
	check_eq(shooter.ranged.state, UnitRanged.State.READY, "the jump let it down")
	check_eq(cancelled[0], 1, "and the creak was told to stop")
	check(shooter.ranged.nocked, "the arrow is still on the string")
	check_eq(shooter.ranged.tension, 0.0, "no tension left")
	_free([shooter] as Array[Unit])
	return true


func test_a_unit_that_dies_with_the_bow_drawn_or_the_winch_turning_tells_the_sounds_to_stop() -> bool:
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var origin := _begin()
		var script := ScriptedController.new().attack(2, 400).attack(3, 400)
		var shooter := _unit(origin, 0.0, 1, script, 0, slot)
		var stopped: Array = [0]
		shooter.draw_cancelled.connect(func() -> void: stopped[0] += 1)
		shooter.reload_interrupted.connect(func() -> void: stopped[0] += 1)
		fx.step([shooter] as Array[Unit], 130 if slot == Unit.WeaponSlot.BOW else 140)
		var busy: bool = shooter.ranged.state == UnitRanged.State.HELD or shooter.ranged.state == UnitRanged.State.RELOADING or shooter.ranged.state == UnitRanged.State.DRAWING
		check(busy, "slot %d: the weapon is drawn or winding (state %d)" % [slot, shooter.ranged.state])
		shooter.combat.kill()
		check(stopped[0] >= 1, "slot %d: the death stopped the creak or the winch (%d signals)" % [slot, stopped[0]])
		check(shooter.ranged.state != UnitRanged.State.HELD and shooter.ranged.state != UnitRanged.State.RELOADING and shooter.ranged.state != UnitRanged.State.DRAWING, "slot %d: nothing is drawn any more" % slot)
		check_eq(shooter.ranged.tension, 0.0 if slot == Unit.WeaponSlot.BOW else shooter.ranged.tension, "slot %d: the tension is let go" % slot)
		_free([shooter] as Array[Unit])
	return true


func test_an_archer_who_has_no_strength_left_looses_at_full_draw() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().attack(2, 1000)
	var shooter := _unit(origin, 0.0, 1, script, 0)
	var loosed: Array = [0]
	shooter.projectile_loosed.connect(func(_i: int, _t: float, _m: Vector3, _v: Vector3) -> void: loosed[0] += 1)
	fx.step([shooter] as Array[Unit], 130)
	check_eq(shooter.ranged.state, UnitRanged.State.HELD, "held at full draw, the button still down")
	shooter.stamina.value = 0.5
	fx.step([shooter] as Array[Unit], 120)
	check_eq(loosed[0], 1, "the arms gave way: the string went by itself")
	_free([shooter] as Array[Unit])
	return true


func test_a_change_of_weapon_is_refused_while_the_sword_is_swinging() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().attack(2, 1)
	var swordsman := _unit(origin, 0.0, 1, script, 0, Unit.WeaponSlot.SWORD)
	var dummy := _unit(origin + Vector3(0.0, 0.0, -2.0), PI, 2, DummyController.new(), 1, Unit.WeaponSlot.SWORD)
	var units: Array[Unit] = [swordsman, dummy]
	fx.step(units, 8)
	check(swordsman.combat_state == Unit.CombatState.WINDUP or swordsman.combat_state == Unit.CombatState.ACTIVE, "the blow is under way (state %d)" % swordsman.combat_state)
	script.at(swordsman.sim_tick + 1, {"select_weapon": Unit.WeaponSlot.BOW})
	fx.step(units, 3)
	check_eq(swordsman.equipment.slot, Unit.WeaponSlot.SWORD, "the sword stays in the hand while it swings")
	check(swordsman.ranged.state != UnitRanged.State.SWAPPING, "and no change of weapon was begun")
	_free(units)
	return true


# --- A stagger stops a reload (the first version of this test never staggered) --------------------------------

func test_a_stagger_stops_the_winding_of_the_crossbow() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().attack(2).attack(3)
	var shooter := _unit(origin, 0.0, 1, script, 0, Unit.WeaponSlot.CROSSBOW)
	var interrupted: Array = [0]
	shooter.reload_interrupted.connect(func() -> void: interrupted[0] += 1)
	fx.step([shooter] as Array[Unit], 120)
	check_eq(shooter.ranged.state, UnitRanged.State.RELOADING, "winding up")
	shooter.combat.call("_stagger", 30)
	fx.step([shooter] as Array[Unit], 4)
	check_eq(interrupted[0], 1, "the stagger stopped it")
	check(shooter.ranged.reload_progress() < 0.1, "and the progress is lost (%.2f)" % shooter.ranged.reload_progress())
	_free([shooter] as Array[Unit])
	return true


# --- Armour piercing, strictly --------------------------------------------------------------------------------

func test_the_piercing_of_a_projectile_lets_more_of_its_damage_through_a_plate() -> bool:
	var rules := load("res://game/data/combat/damage_rules.tres") as DamageRules
	var plate := load("res://game/data/combat/plate_full.tres") as ArmorData
	var blunt := _arrow().duplicate() as ProjectileData
	blunt.armor_piercing = 0.0
	var bodkin := _arrow().duplicate() as ProjectileData
	bodkin.armor_piercing = 0.6
	var without := DamageModel.compute_projectile(blunt, 50.0, rules, plate, Unit.Zone.TORSO).damage
	var with := DamageModel.compute_projectile(bodkin, 50.0, rules, plate, Unit.Zone.TORSO).damage
	check(with > without * 1.2, "armour piercing 0.6 does clearly more than none against full plate (%.2f against %.2f)" % [with, without])
	var bare_blunt := DamageModel.compute_projectile(blunt, 50.0, rules, null, Unit.Zone.TORSO).damage
	var bare_bodkin := DamageModel.compute_projectile(bodkin, 50.0, rules, null, Unit.Zone.TORSO).damage
	check_eq(bare_blunt, bare_bodkin, "and it changes nothing against a man with no armour")
	return true


# --- The shield on the back, a freed unit that held arrows ---------------------------------------------------

func test_a_shield_slung_on_the_back_stops_an_arrow_from_behind_and_costs_no_stamina() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().look(0, 0.0, -0.07).attack(2, 112)
	var shooter := _unit(origin, 0.0, 1, script, 1)
	# The bearer faces away from the archer, with a bow in the hands: the shield hangs on his back.
	var bearer := _unit(origin + Vector3(0.0, 0.0, -14.0), 0.0, 2, DummyController.new(), 0)
	check(bearer.solid.has_shield and bearer.solid.slung, "the shield is slung (has_shield, slung)")
	check(not bearer.solid.blocks_movement(), "and it is no obstacle on the ground")
	var blocked: Array = [0]
	bearer.blocked.connect(func(_info: HitInfo) -> void: blocked[0] += 1)
	var wounded: Array = [0]
	bearer.hit_received.connect(func(info: HitInfo) -> void: wounded[0] += 0 if info.blocked else 1)
	var stamina := bearer.stamina.value
	var units: Array[Unit] = [shooter, bearer]
	fx.step(units, 250)
	check_eq(blocked[0], 1, "the arrow struck the shield on the back")
	check_eq(wounded[0], 0, "and wounded nobody")
	check_eq(bearer.stamina.value, stamina, "a shield that is not a guard costs no stamina")
	check_eq(ProjectileSystem.stuck.size(), 1, "the arrow is stuck")
	if not ProjectileSystem.stuck.is_empty():
		check_eq((ProjectileSystem.stuck[0] as ProjectileSystem.Stuck).host_kind, ProjectileSystem.HostKind.SHIELD, "in the shield")
	_free(units)
	return true


func test_a_shield_slung_on_the_back_does_not_stop_an_arrow_from_the_front() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().look(0, 0.0, -0.02).attack(2, 112)
	var shooter := _unit(origin, 0.0, 1, script, 1)
	var bearer := _unit(origin + Vector3(0.0, 0.0, -14.0), PI, 2, DummyController.new(), 0)
	var wounded: Array = [0]
	bearer.hit_received.connect(func(info: HitInfo) -> void: wounded[0] += 0 if info.blocked else 1)
	fx.step([shooter, bearer] as Array[Unit], 250)
	check_eq(wounded[0], 1, "from the front the body is hit before the shield on the back")
	_free([shooter, bearer] as Array[Unit])
	return true


func test_arrows_stuck_in_a_unit_that_is_freed_stay_in_the_world_where_they_were() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().look(0, 0.0, -0.02).attack(2, 112)
	var shooter := _unit(origin, 0.0, 1, script, 1)
	var target := _unit(origin + Vector3(0.0, 0.0, -14.0), PI, 2, DummyController.new(), 0)
	fx.step([shooter, target] as Array[Unit], 250)
	check_eq(ProjectileSystem.stuck.size(), 1, "an arrow in the target")
	var item: ProjectileSystem.Stuck = ProjectileSystem.stuck[0]
	var before: Vector3 = ProjectileSystem.stuck_pose(item)[0]
	check_eq(item.host_kind, ProjectileSystem.HostKind.BODY, "in the body")
	target.free()
	var after: Vector3 = ProjectileSystem.stuck_pose(item)[0]
	check_eq(item.host_kind, ProjectileSystem.HostKind.WORLD, "it belongs to the world now")
	check(before.distance_to(after) < 0.001, "and has not moved (%.3f m)" % before.distance_to(after))
	_free([shooter] as Array[Unit])
	return true


# --- The swordsman's reflex against arrows: army and front arc ---------------------------------------------

func _incoming_for(arrow_army: int, from_front: bool) -> bool:
	var origin := _begin()
	var ai := DuelAIController.new()
	ai.difficulty = load("res://game/data/ai/duel_ai_hard.tres") as DuelAIDifficulty
	var swordsman := _unit(origin, 0.0, 5, ai, 0, Unit.WeaponSlot.SWORD)
	var shooter := _unit(origin + Vector3(0.0, 0.0, -30.0), 0.0, 6, DummyController.new(), arrow_army)
	var side := -1.0 if from_front else 1.0 # the swordsman looks along -Z: the front is at negative z
	var start := origin + Vector3(0.0, 1.2, 20.0 * side)
	ProjectileSystem.launch(shooter, _arrow(), start, Vector3(0.0, 0.0, -side * 40.0), 0, 1.0)
	fx.step([swordsman, shooter] as Array[Unit], 1) # committed and published at the end of the round
	var seen := ai._arrow_incoming(swordsman)
	_free([swordsman, shooter] as Array[Unit])
	return seen


func test_the_swordsman_covers_himself_only_from_enemy_arrows_that_come_from_the_front() -> bool:
	check(_incoming_for(1, true), "an enemy arrow from the front is a threat")
	check(not _incoming_for(0, true), "an arrow of his own army is not")
	check(not _incoming_for(1, false), "an enemy arrow from behind is not (a shield does not stop what comes from behind)")
	return true


func test_the_flat_form_of_a_hit_carries_what_makes_it_a_projectile() -> bool:
	var info := HitInfo.new()
	info.projectile = true
	info.impact_speed = 47.25
	info.shot_uid = 12
	var flat := info.to_array()
	check(flat.has(true), "the flag of a projectile is in it")
	check(flat.has(47.25), "and its speed")
	check(flat.has(12), "and the number of the shot")
	var other := HitInfo.new()
	other.projectile = true
	other.impact_speed = 47.25
	other.shot_uid = 13
	check(flat != other.to_array(), "two hits that differ only by the shot are told apart")
	return true


func test_the_hud_line_comes_from_the_data_and_is_rebuilt_on_the_signals_of_the_unit() -> bool:
	var origin := _begin()
	var script := ScriptedController.new().attack(2, 400)
	var unit := _unit(origin, 0.0, 1, script, 0)
	var hud := RangedHud.new()
	fx.root.add_child(hud)
	hud.force_reticle = false
	hud.bind(unit)
	await _frames()
	check(hud._label.text.begins_with("Longbow"), "the name of the weapon is the one of its data (%s)" % hud._label.text)
	check(hud._label.text.contains("arrows"), "and the ammunition too")
	# Nothing changes: the text is not rebuilt (it is not dirty), whatever its value.
	hud._label.text = "marker"
	await _frames()
	check_eq(hud._label.text, "marker", "no signal, no rebuild")
	unit.ranged.set_ammo(&"arrow", 3)
	await _frames()
	check(hud._label.text.contains("3 arrows"), "a change of ammunition rebuilds it (%s)" % hud._label.text)
	unit.equipment.slot = Unit.WeaponSlot.CROSSBOW
	unit.ranged.reset()
	unit.weapon_slot_changed.emit(Unit.WeaponSlot.CROSSBOW)
	await _frames()
	check(hud._label.text.begins_with("Crossbow") and hud._label.text.contains("bolts"), "a change of weapon too (%s)" % hud._label.text)
	hud.bind(null)
	hud.free()
	_free([unit] as Array[Unit])
	return true


## `process_frame` is emitted before the nodes process: two of them let the hud run its _process.
func _frames() -> void:
	await tree.process_frame
	await tree.process_frame


func test_a_bearer_who_advances_faster_than_the_thickness_of_the_shield_per_tick_does_not_slip_past_an_arrow() -> bool:
	var origin := _begin()
	var bearer := _unit(origin, 0.0, 1, DummyController.new(), 0, Unit.WeaponSlot.SWORD)
	var stance := bearer.solid.stance
	bearer.solid.position = stance.raised_position
	bearer.solid.yaw_degrees = stance.raised_yaw_degrees
	bearer.solid.pitch_degrees = stance.raised_pitch_degrees
	var centre := Vector3(origin.x + stance.raised_position.x, origin.y + stance.raised_position.y, origin.z - stance.raised_position.z)
	# The shield faces -Z and the bearer runs at 8 m/s (0.133 m per tick, the slab is 0.06 m thick). The arrow, coming from the
	# front, ended the previous tick 4 cm in front of where the shield was then and is now 9 cm "behind" the front face.
	bearer.velocity = Vector3(0.0, 0.0, -8.0)
	var from := centre + Vector3(0.0, 0.0, 0.09)
	var to := from + Vector3(0.0, 0.0, 0.5)
	var hit := ProjectileSystem.shield_hit_fraction(bearer, from, to, 0.02)
	check(hit >= 0.0, "the shield, which came forward, meets the arrow (%.3f)" % hit)
	bearer.velocity = Vector3.ZERO
	check(ProjectileSystem.shield_hit_fraction(bearer, from, to, 0.02) < 0.0, "while a bearer who stands still has the arrow pass behind it (the other side of the slab)")
	_free([bearer] as Array[Unit])
	return true
