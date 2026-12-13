extends TestSuite
## Phase 2: locomotion on a flat floor. Real physics frames (60 Hz), several units in parallel.

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()


func _unit(script: ScriptedController, position_y: float = 0.0, yaw: float = 0.0) -> Unit:
	_lane += 1
	return fx.spawn(Vector3(1200.0 + float(_lane) * 14.0, position_y, 0.0), yaw, 600 + _lane, script, 0, null, false)


func _speed(unit: Unit) -> float:
	return Vector2(unit.velocity.x, unit.velocity.z).length()


func test_gait_speeds() -> bool:
	var forward := Vector2(0.0, 1.0)
	var walk := _unit(ScriptedController.new().run(0, false).move(0, forward))
	var run := _unit(ScriptedController.new().move(0, forward))
	var sprint := _unit(ScriptedController.new().move(0, forward).sprint(0, true))
	var crouch := _unit(ScriptedController.new().move(0, forward).crouch(0, true))
	var backward := _unit(ScriptedController.new().move(0, Vector2(0.0, -1.0)))
	var strafe := _unit(ScriptedController.new().move(0, Vector2(1.0, 0.0)))
	var mail := _unit(ScriptedController.new().move(0, forward))
	mail.equipment.armor = load("res://game/data/combat/mail.tres") as ArmorData
	var blocking := _unit(ScriptedController.new().move(0, forward).block(0, true))
	var charging := _unit(ScriptedController.new().move(0, forward).attack(0, 400))
	await fx.run_ticks(90)
	check(absf(_speed(walk) - 1.7) < 0.05, "walk speed 1.7 (got %s)" % _speed(walk))
	check(absf(_speed(run) - 4.2) < 0.05, "run speed 4.2 (got %s)" % _speed(run))
	check(absf(_speed(sprint) - 6.2) < 0.05, "sprint speed 6.2 (got %s)" % _speed(sprint))
	check(sprint.is_sprinting, "is_sprinting is exposed")
	check(absf(_speed(crouch) - 1.6) < 0.05, "crouch speed 1.6 (got %s)" % _speed(crouch))
	check(absf(_speed(backward) - 4.2 * 0.7) < 0.05, "backward speed 2.94 (got %s)" % _speed(backward))
	check(absf(_speed(strafe) - 4.2 * 0.9) < 0.05, "strafe speed 3.78 (got %s)" % _speed(strafe))
	check(absf(_speed(mail) - 4.2 * 0.97) < 0.05, "mail slows to 4.07 (got %s)" % _speed(mail))
	check(absf(_speed(blocking) - 4.2 * 0.5) < 0.05, "blocking halves the speed (got %s)" % _speed(blocking))
	check(absf(_speed(charging) - 4.2 * 0.35) < 0.05, "charging a heavy attack: 35 pct (got %s)" % _speed(charging))
	check(not walk.is_sprinting and not run.is_sprinting, "no sprint flag without the sprint key")
	# Directions: the unit faces -Z at yaw 0; forward is -Z, right is +X, backward is +Z.
	check(run.global_position.z < -5.0, "forward is -Z")
	check(strafe.velocity.x > 3.0 and absf(strafe.velocity.z) < 0.01, "strafing right is +X")
	check(backward.velocity.z > 2.0, "backing up is +Z")
	check(run.is_on_floor(), "stays on the floor")
	check(absf(run.global_position.y) < 0.01, "does not sink into the floor")
	for unit: Unit in [walk, run, sprint, crouch, backward, strafe, mail, blocking, charging]:
		unit.free()
	return true


func test_look_yaw_turns_the_unit_and_the_movement_frame() -> bool:
	var unit := _unit(ScriptedController.new().look(0, PI * 0.5).move(0, Vector2(0.0, 1.0)))
	await fx.run_ticks(60)
	check(absf(unit.rotation.y - PI * 0.5) < 0.001, "the body follows look_yaw")
	check(unit.velocity.x < -3.0 and absf(unit.velocity.z) < 0.05, "forward is now -X (got %s)" % unit.velocity)
	check_eq(unit.look_yaw, PI * 0.5, "look_yaw exposed")
	unit.free()
	return true


func test_jump_height_and_airtime() -> bool:
	var unit := _unit(ScriptedController.new().jump(10))
	var jumped: Array[int] = [0]
	var landed: Array[float] = []
	unit.jumped.connect(func() -> void: jumped[0] += 1)
	unit.landed.connect(func(speed: float) -> void: landed.append(speed))
	var apex := 0.0
	var airborne := 0
	for i: int in 90:
		await tree.physics_frame
		apex = maxf(apex, unit.global_position.y)
		if not unit.is_on_floor() and i > 5:
			airborne += 1
	check(absf(apex - 1.0) < 0.06, "jump apex about 1.0 m (got %s)" % apex)
	check(airborne >= 36 and airborne <= 44, "about 0.64 s in the air (got %d ticks)" % airborne)
	check_eq(jumped[0], 1, "jumped emitted once")
	check_eq(landed.size(), 1, "landed emitted once")
	if landed.size() == 1:
		check(absf(landed[0] - sqrt(2.0 * 19.6)) < 0.6, "landing speed about 6.3 (got %s)" % landed[0])
	check(unit.is_on_floor(), "back on the floor")
	check(absf(unit.global_position.y) < 0.01, "lands on the floor")
	unit.free()
	return true


func test_falling_uses_gravity_and_reports_the_landing() -> bool:
	var unit := _unit(ScriptedController.new(), 3.0)
	var landed: Array[float] = []
	unit.landed.connect(func(speed: float) -> void: landed.append(speed))
	await fx.run_ticks(60)
	check_eq(landed.size(), 1, "one landing")
	if landed.size() == 1:
		check(absf(landed[0] - sqrt(2.0 * 19.6 * 3.0)) < 0.8, "fall speed sqrt(2 g h) = 10.8 (got %s)" % landed[0])
	check(unit.is_on_floor(), "on the floor")
	unit.free()
	return true


func test_no_jump_while_crouching_or_blocked_states() -> bool:
	var crouched := _unit(ScriptedController.new().crouch(0, true).jump(20))
	var attacking := _unit(ScriptedController.new().attack(10, 400).jump(30))
	var apex_crouched := 0.0
	var apex_attacking := 0.0
	for i: int in 60:
		await tree.physics_frame
		apex_crouched = maxf(apex_crouched, crouched.global_position.y)
		apex_attacking = maxf(apex_attacking, attacking.global_position.y)
	check(apex_crouched < 0.01, "a crouching unit does not jump")
	check(apex_attacking < 0.01, "a unit that is attacking does not jump")
	crouched.free()
	attacking.free()
	return true


func test_crouch_shrinks_the_capsule_and_needs_headroom_to_stand() -> bool:
	var unit := _unit(ScriptedController.new().crouch(5, true).crouch(40, false))
	var shape := unit.get_node("CollisionShape3D") as CollisionShape3D
	var capsule := shape.shape as CapsuleShape3D
	check(absf(capsule.height - 1.8) < 0.001, "standing capsule 1.8 m")
	await fx.run_ticks(20)
	check(unit.is_crouching, "crouching")
	check(absf(capsule.height - 1.2) < 0.001, "crouched capsule 1.2 m")
	check(absf(shape.position.y - 0.6) < 0.001, "the capsule stays glued to the floor")
	# A low ceiling above the unit: it cannot stand up under it.
	var ceiling := StaticBody3D.new()
	ceiling.collision_layer = 1
	var ceiling_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 0.5, 4.0)
	ceiling_shape.shape = box
	ceiling.add_child(ceiling_shape)
	ceiling.position = unit.global_position + Vector3(0.0, 1.45, 0.0)
	fx.root.add_child(ceiling)
	await fx.run_ticks(30) # the crouch key is released at tick 40
	check(unit.is_crouching, "still crouched under a low ceiling")
	ceiling.free()
	await fx.run_ticks(5)
	check(not unit.is_crouching, "stands up once the ceiling is gone")
	check(absf(capsule.height - 1.8) < 0.001, "standing capsule again")
	unit.free()
	return true


func test_dodge_step_distance_and_directions() -> bool:
	var back := _unit(ScriptedController.new().dodge(5, Vector2(0.0, -1.0)))
	var right := _unit(ScriptedController.new().dodge(5, Vector2(1.0, 0.0)))
	var forward := _unit(ScriptedController.new().dodge(5, Vector2(0.0, 1.0)))
	var back_start := back.global_position
	var right_start := right.global_position
	var forward_start := forward.global_position
	await fx.run_ticks(50)
	var back_delta := back.global_position - back_start
	var right_delta := right.global_position - right_start
	var forward_delta := forward.global_position - forward_start
	# 20 ticks at 8 m/s x (1 - p^2): 1.84 m.
	check(absf(back_delta.z - 1.84) < 0.12 and absf(back_delta.x) < 0.01, "dodge back = 1.84 m towards +Z (got %s)" % back_delta)
	check(absf(right_delta.x - 1.84) < 0.12 and absf(right_delta.z) < 0.01, "dodge right = 1.84 m towards +X (got %s)" % right_delta)
	check(absf(forward_delta.z + 1.84) < 0.12, "dodge forward = 1.84 m towards -Z (got %s)" % forward_delta)
	check(_speed(back) < 0.01, "stopped after the dodge")
	for unit: Unit in [back, right, forward]:
		unit.free()
	return true


func test_footsteps_alternate() -> bool:
	var unit := _unit(ScriptedController.new().move(0, Vector2(0.0, 1.0)))
	var feet: Array[int] = []
	unit.footstep.connect(func(foot: int) -> void: feet.append(foot))
	await fx.run_ticks(100)
	check(feet.size() >= 4, "several footsteps while running (got %d)" % feet.size())
	for i: int in range(1, feet.size()):
		check(feet[i] != feet[i - 1], "feet alternate")
	unit.free()
	return true


func test_units_collide_on_the_units_layer() -> bool:
	var unit := _unit(ScriptedController.new())
	check_eq(unit.collision_layer, 4, "units live on layer 3 (value 4)")
	check_eq(unit.collision_mask & 3, 3, "units collide with the world and the vegetation")
	for hitbox: Hitbox in unit.hitboxes.hitboxes:
		# A mannequin zone sleeps (layer 0) until an attacker is near; awake it is on layer 4.
		check(hitbox.collision_layer == 8 or hitbox.collision_layer == 0, "hitbox %s on layer 4 (value 8) or asleep" % hitbox.name)
		check_eq(hitbox.collision_mask, 0, "hitboxes detect nothing")
	unit.free()
	return true


## A ramp that goes down towards -Z at `angle_deg`, whose upper end is at (`start`). The unit
## spawns on it. The 15 m of height give a long run before the floor.
func _ramp(start: Vector3, angle_deg: float) -> StaticBody3D:
	var basis := Basis(Vector3.RIGHT, -deg_to_rad(angle_deg))
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10.0, 1.0, 60.0)
	shape.shape = box
	body.add_child(shape)
	body.transform = Transform3D(basis, start + basis * Vector3(0.0, -0.5, -25.0))
	fx.root.add_child(body)
	return body


func test_a_sprint_down_a_steep_slope_stays_on_the_ground() -> bool:
	# At 44 degrees the floor drops 10 cm per tick at the sprint speed: the engine's default snap
	# distance (0.1 m) lets go of the ground, the unit flies and lands over and over.
	var results: Dictionary = {}
	for snap: float in [0.1, 0.3, -1.0]:
		_lane += 1
		var start := Vector3(1200.0 + float(_lane) * 14.0, 15.0, 0.0)
		var ramp := _ramp(start, 44.0)
		var stats := UnitStats.new()
		if snap > 0.0:
			stats.sprint_floor_snap_length = snap
		var unit := fx.spawn(start + Vector3(0.0, 0.05, 0.0), 0.0, 700 + _lane, ScriptedController.new().move(0, Vector2(0.0, 1.0)).sprint(0, true), 0, stats, false)
		var landings: Array[int] = [0]
		unit.landed.connect(func(_speed: float) -> void: landings[0] += 1)
		var airborne := 0
		for i: int in 80:
			await tree.physics_frame
			if not unit.is_on_floor():
				airborne += 1
		results[snap] = [airborne, landings[0], absf(Vector2(unit.velocity.x, unit.velocity.z).length() - 6.2)]
		unit.free()
		ramp.free()
	check(results[0.1][0] > 10, "with the engine default snap length the unit loses the ground (%d ticks airborne)" % results[0.1][0])
	check_eq(results[0.3][0], 0, "with a 0.3 m sprint snap length it never leaves the slope")
	check_eq(results[0.3][1], 0, "and never reports a landing")
	check_eq(results[-1.0][0], 0, "the default of the stats is the 0.3 m one")
	check(results[-1.0][2] < 0.05, "at full sprint speed all the way down")
	return true
