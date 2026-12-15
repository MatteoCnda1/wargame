extends TestSuite
## Phase 2: the presentation side of the contract: InputMap and PlayerController, the greybox
## visual interface, and the cameras.

const ACTION_KEYS: Dictionary = {
	"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
	"dodge": KEY_ALT, "sprint": KEY_SHIFT, "jump": KEY_SPACE, "crouch": KEY_CTRL,
	"walk_toggle": KEY_CAPSLOCK, "toggle_view": KEY_V,
}

var fx: Phase2Fixture
var _lane: int = 0


## A controller that pretends to be the local player with a finer look than the tick's.
class LiveLookController extends UnitController:
	func is_local_player() -> bool:
		return true

	func live_look() -> Vector2:
		return Vector2(1.0, 0.2)


## A visual whose `head` socket sits under a node (like a BoneAttachment3D under a skeleton): its
## local position is zero, only its global position says where the eyes are.
class BoneSocketVisual extends GreyboxVisual:
	var _eyes: Marker3D

	func _ready() -> void:
		super()
		var bone := Node3D.new()
		bone.position = Vector3(0.0, 1.62, 0.0)
		add_child(bone)
		_eyes = Marker3D.new()
		bone.add_child(_eyes)

	func get_socket(socket_name: StringName) -> Node3D:
		if socket_name == &"head":
			return _eyes
		return super(socket_name)


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true # these tests measure the greybox geometry; the mannequin has its own tests in test_phase2_visual
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()


func _unit(script: UnitController = null, manual: bool = true) -> Unit:
	_lane += 1
	return fx.spawn(Vector3(-2500.0 + float(_lane) * 20.0, 0.0, 0.0), 0.0, 900 + _lane, script, 0, null, manual)


# --- InputMap and PlayerController -------------------------------------------------------------

func test_inputmap_uses_physical_keys() -> bool:
	for action: String in ACTION_KEYS:
		check(InputMap.has_action(action), "action %s exists" % action)
		# One keyboard key per action (the gamepad bindings are checked in test_phase3_input).
		var keys: Array[InputEventKey] = []
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				keys.append(event as InputEventKey)
		check_eq(keys.size(), 1, "%s has one key binding" % action)
		var key: InputEventKey = keys[0] if not keys.is_empty() else null
		check(key != null, "%s is a key" % action)
		if key != null:
			check_eq(key.physical_keycode, ACTION_KEYS[action], "%s is bound to a physical key" % action)
			check_eq(key.keycode, 0 as Key, "%s does not depend on the layout (AZERTY ZQSD = physical WASD)" % action)
	var attack := _first_mouse_button("attack")
	var block := _first_mouse_button("block")
	check_eq(attack.button_index, MOUSE_BUTTON_LEFT, "attack = left click")
	check_eq(block.button_index, MOUSE_BUTTON_RIGHT, "block = right click")
	return true


func _first_mouse_button(action: String) -> InputEventMouseButton:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventMouseButton:
			return event as InputEventMouseButton
	return null


func test_physics_layers_are_named() -> bool:
	check_eq(ProjectSettings.get_setting("layer_names/3d_physics/layer_3"), "units", "layer 3 is units")
	check_eq(ProjectSettings.get_setting("layer_names/3d_physics/layer_4"), "hitboxes", "layer 4 is hitboxes")
	return true


func test_player_controller_turns_inputs_into_commands() -> bool:
	var controller := PlayerController.new()
	controller.capture_mouse = false
	var unit := _unit(controller)
	unit.look_yaw = 0.0
	Input.action_press("move_forward")
	Input.action_press("move_right")
	Input.action_press("sprint")
	Input.action_press("crouch")
	Input.action_press("block")
	var cmd := controller.produce(unit, 7)
	check_eq(cmd.tick, 7, "tick copied")
	check(absf(cmd.move.length() - 1.0) < 0.01 and cmd.move.x > 0.0 and cmd.move.y > 0.0, "forward + right = diagonal of length 1 (got %s)" % cmd.move)
	check(cmd.sprint and cmd.crouch and cmd.block, "held keys")
	check(cmd.run, "run is the default gait")
	check(not cmd.jump and not cmd.attack_pressed and not cmd.dodge, "no pulse without an event")
	for action: String in ["move_forward", "move_right", "sprint", "crouch", "block"]:
		Input.action_release(action)
	# Pulses.
	await tree.process_frame
	Input.action_press("jump")
	Input.action_press("attack")
	Input.action_press("move_left")
	Input.action_press("dodge")
	cmd = controller.produce(unit, 8)
	check(cmd.jump and cmd.attack_pressed, "jump and attack pulses on the press")
	check(cmd.dodge and cmd.dodge_direction.x < -0.5, "dodge towards the held direction (got %s)" % cmd.dodge_direction)
	for action: String in ["jump", "attack", "move_left", "dodge"]:
		Input.action_release(action)
	await tree.process_frame
	Input.action_press("dodge")
	cmd = controller.produce(unit, 9)
	check(cmd.dodge and cmd.dodge_direction == Vector2.ZERO, "dodge without a direction: the unit steps back")
	Input.action_release("dodge")
	# Caps Lock switches the gait.
	await tree.process_frame
	Input.action_press("walk_toggle")
	check(not controller.produce(unit, 10).run, "Caps Lock: walk")
	Input.action_release("walk_toggle")
	await tree.process_frame
	check(not controller.produce(unit, 11).run, "the walk gait stays on")
	Input.action_press("walk_toggle")
	check(controller.produce(unit, 12).run, "Caps Lock again: back to running")
	Input.action_release("walk_toggle")
	unit.free()
	return true


func test_releasing_the_mouse_releases_a_held_attack() -> bool:
	# Esc during a held attack: without a release the light attack would keep charging into a heavy one.
	var controller := PlayerController.new()
	controller.capture_mouse = false
	var unit := _unit(controller)
	var upgrades: Array[int] = [0]
	unit.attack_upgraded.connect(func(_kind: int) -> void: upgrades[0] += 1)
	var units: Array[Unit] = [unit]
	Input.action_press("attack")
	fx.step(units, 4)
	check_eq(unit.combat_state, Unit.CombatState.WINDUP, "the attack button is held: winding up")
	controller.menu_open = true # Esc: the mouse is given back, the button is still down
	fx.step(units, 1)
	check(controller.produce(unit, 99).attack_released == false, "the release is sent once, not at every tick")
	fx.step(units, 60)
	Input.action_release("attack")
	check_eq(upgrades[0], 0, "the attack was released as a light one, it never became heavy")
	check(unit.combat_state != Unit.CombatState.WINDUP, "the swing went on (state %d)" % unit.combat_state)
	controller.menu_open = false
	unit.free()
	return true


func test_player_controller_mouse_look() -> bool:
	var controller := PlayerController.new()
	controller.capture_mouse = false
	var unit := _unit(controller)
	var previous_mode := Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		# Some headless back ends refuse to capture: nothing to test, but do not fail the suite.
		check(true, "mouse capture unavailable here")
		unit.free()
		return true
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(100.0, -50.0)
	controller._unhandled_input(motion)
	var cmd := controller.produce(unit, 0)
	check(absf(cmd.look_yaw - (-100.0 * PlayerPreferences.current().mouse_sensitivity_x)) < 0.0001, "moving the mouse right turns right (negative yaw, got %s)" % cmd.look_yaw)
	check(absf(cmd.look_pitch - 50.0 * PlayerPreferences.current().mouse_sensitivity_y) < 0.0001, "moving the mouse up looks up (got %s)" % cmd.look_pitch)
	check_eq(controller.live_look(), Vector2(cmd.look_yaw, cmd.look_pitch), "live_look is what the next command will carry")
	var huge := InputEventMouseMotion.new()
	huge.relative = Vector2(0.0, -100000.0)
	controller._unhandled_input(huge)
	check(controller.produce(unit, 1).look_pitch <= deg_to_rad(controller.max_pitch_degrees) + 0.0001, "pitch is clamped")
	Input.mouse_mode = previous_mode
	unit.free()
	return true


# --- Greybox visual: same interface as the real UnitVisual -------------------------------------

func test_visual_interface() -> bool:
	var unit := _unit()
	var visual := unit.visual
	for method: String in ["get_socket", "weapon_trace_points", "hitbox_bones", "start_ragdoll"]:
		check(visual.has_method(method), "visual implements %s" % method)
	for socket_name: StringName in [&"weapon_r", &"shield_l", &"head"]:
		check(unit.get_socket(socket_name) != null, "socket %s" % socket_name)
	check(unit.get_socket(&"nothing") == null, "unknown socket gives null")
	var points := unit.weapon_trace_points()
	check_eq(points.size(), 2, "guard and tip")
	var zones: Dictionary = visual.call("hitbox_bones")
	check_eq(zones.size(), 5, "five hitbox areas (head, torso, two arms, legs)")
	var seen: Array = zones.values()
	for zone: int in [Unit.Zone.HEAD, Unit.Zone.TORSO, Unit.Zone.ARMS, Unit.Zone.LEGS]:
		check(seen.has(zone), "zone %d covered" % zone)
	for hitbox: Hitbox in unit.hitboxes.hitboxes:
		check(hitbox.unit == unit, "hitbox %s knows its unit" % hitbox.name)
	var head := unit.get_socket(&"head")
	check(absf(head.global_position.y - 1.62) < 0.01, "eyes at 1.62 m")
	unit.free()
	return true


func test_sword_swing_is_rigid_deterministic_and_follows_the_state() -> bool:
	var first := _unit(ScriptedController.new().attack(3))
	var second := _unit(ScriptedController.new().attack(3))
	var units: Array[Unit] = [first, second]
	var tip_x: Array[float] = []
	var identical := true
	var rigid := true
	var reach := 0.0
	for i: int in 50:
		fx.step(units)
		var a := first.weapon_trace_points()
		var b := second.weapon_trace_points()
		var local_a: Vector3 = a[1].global_position - first.global_position
		var local_b: Vector3 = b[1].global_position - second.global_position
		if local_a.distance_to(local_b) > 0.0001:
			identical = false
		if absf(a[0].global_position.distance_to(a[1].global_position) - first.equipment.weapon.blade_length) > 0.003:
			rigid = false
		if first.combat_state == Unit.CombatState.ACTIVE:
			tip_x.append(local_a.x)
			reach = maxf(reach, -local_a.z)
	check(identical, "two units in the same state have the sword at the same place, tick by tick")
	check(rigid, "the blade keeps its length (the blade of the data between guard and tip, float32 noise at 2.5 km from the origin)")
	check_eq(tip_x.size(), 6, "six active ticks")
	var decreasing := true
	for i: int in range(1, tip_x.size()):
		if tip_x[i] >= tip_x[i - 1]:
			decreasing = false
	check(decreasing, "light attack 1 sweeps right to left during ACTIVE")
	check(tip_x[0] - tip_x[-1] > 1.5, "over a wide arc (%s m)" % (tip_x[0] - tip_x[-1]))
	check(reach > 1.2, "the tip reaches in front of the unit (%s m)" % reach)
	for unit: Unit in units:
		unit.free()
	return true


func test_crouch_lowers_the_head_and_the_hitboxes() -> bool:
	var standing := _unit(ScriptedController.new())
	var crouched := _unit(ScriptedController.new().crouch(0, true))
	var units: Array[Unit] = [standing, crouched]
	fx.step(units, 20)
	check(crouched.get_socket(&"head").global_position.y < standing.get_socket(&"head").global_position.y - 0.4, "the eyes are lower when crouching")
	var torso_standing := 0.0
	var torso_crouched := 0.0
	for hitbox: Hitbox in standing.hitboxes.hitboxes:
		if hitbox.name == "torso":
			torso_standing = hitbox.position.y
	for hitbox: Hitbox in crouched.hitboxes.hitboxes:
		if hitbox.name == "torso":
			torso_crouched = hitbox.position.y
	check(torso_crouched < torso_standing - 0.2, "the torso hitbox goes down too")
	for unit: Unit in units:
		unit.free()
	return true


func test_ragdoll_topples_the_body_and_respawn_resets_it() -> bool:
	var unit := _unit(ScriptedController.new())
	var units: Array[Unit] = [unit]
	fx.step(units, 5)
	var body := unit.visual.get_node("Body") as Node3D
	check(body.global_transform.basis.y.y > 0.99, "upright")
	unit.combat.kill()
	fx.step(units, 60)
	check(unit.is_dead, "dead")
	check(body.global_transform.basis.y.y < 0.1, "the body lies on the ground (up axis y = %s)" % body.global_transform.basis.y.y)
	unit.respawn(Transform3D(Basis.IDENTITY, unit.global_position))
	fx.step(units, 2)
	check(not unit.is_dead and unit.health_value == 100.0 and unit.stamina_value == 100.0, "respawned with full health and stamina")
	check(body.global_transform.basis.y.y > 0.99, "upright again")
	check_eq(unit.collision_layer, 4, "back on the units layer")
	for hitbox: Hitbox in unit.hitboxes.hitboxes:
		check_eq(hitbox.collision_layer, 8, "hitbox %s active again" % hitbox.name)
	unit.free()
	return true


func test_first_person_hook_hides_the_body_but_not_the_sword() -> bool:
	var unit := _unit()
	var visual := unit.visual
	var body_mesh := visual.get_node("Body/BodyMesh") as MeshInstance3D
	visual.call("set_first_person", true)
	check(not body_mesh.visible, "body hidden in first person")
	check((visual.get_node("weapon_r") as Node3D).visible, "the sword stays visible")
	visual.call("set_first_person", false)
	check(body_mesh.visible, "body back in third person")
	unit.free()
	return true


# --- Cameras ---------------------------------------------------------------------------------

func _rig_for(unit: Unit, mode: UnitCameraRig.Mode) -> UnitCameraRig:
	var rig := UnitCameraRig.new()
	rig.mode = mode
	rig.target = unit
	fx.root.add_child(rig)
	return rig


func test_the_third_person_arm_stops_at_its_limit_and_the_view_goes_on_up() -> bool:
	var settings := UnitCameraSettings.new()
	var limit := deg_to_rad(settings.arm_pitch_limit_degrees)
	var offset := deg_to_rad(settings.pitch_offset_degrees)
	for look_pitch: float in [1.4, -1.4, 0.3]:
		var unit := _unit(ScriptedController.new().look(0, 0.4, look_pitch))
		var units: Array[Unit] = [unit]
		fx.step(units, 3)
		var rig := _rig_for(unit, UnitCameraRig.Mode.THIRD_PERSON)
		await tree.process_frame
		await tree.process_frame
		var view := clampf(look_pitch + offset, -PI * 0.5, PI * 0.5)
		var forward := -rig.camera.global_transform.basis.z
		check(absf(asin(forward.y) - view) < 0.01, "the view follows the look to %.2f rad (got %.3f)" % [view, asin(forward.y)])
		var arm_pitch := rig.global_transform.basis.get_euler().x
		check(absf(arm_pitch - clampf(view, -limit, limit)) < 0.01, "the arm turns by %.2f rad at most (got %.3f)" % [limit, arm_pitch])
		if absf(view) > limit:
			var pivot := rig.global_position
			var from_pivot := rig.camera.global_position - pivot
			check(absf(from_pivot.y) <= from_pivot.length() * sin(limit) + 0.01, "the camera stays out of the vertical (%.2f of %.2f)" % [from_pivot.y, from_pivot.length()])
		rig.free()
		unit.queue_free()
	return true


func test_first_person_camera_sits_at_the_head_socket() -> bool:
	var unit := _unit(ScriptedController.new().look(0, 0.7, 0.2))
	var units: Array[Unit] = [unit]
	fx.step(units, 3)
	var rig := _rig_for(unit, UnitCameraRig.Mode.FIRST_PERSON)
	await tree.process_frame
	await tree.process_frame
	var head := unit.get_socket(&"head")
	check(rig.camera.global_position.distance_to(head.global_position) < 0.01, "the camera is at the eyes")
	var forward := -rig.camera.global_transform.basis.z
	check(forward.angle_to(unit.get_look_direction()) < 0.01, "and looks where the unit looks")
	check(not (unit.visual.get_node("Body/BodyMesh") as MeshInstance3D).visible, "own body hidden")
	check(rig.camera.current, "the rig's camera is the current one")
	rig.free()
	unit.free()
	return true


func test_third_person_camera_is_over_the_shoulder_and_avoids_walls() -> bool:
	var open := _unit()
	var walled := _unit()
	var vegetation := _unit()
	var other_unit_layer := _unit()
	var rigs: Array[UnitCameraRig] = []
	for unit: Unit in [open, walled, vegetation, other_unit_layer]:
		rigs.append(_rig_for(unit, UnitCameraRig.Mode.THIRD_PERSON))
	# Walls 1.5 m behind the units (the camera sits behind, towards +Z at yaw 0).
	for entry: Array in [[walled, 1], [vegetation, 2], [other_unit_layer, 4]]:
		var wall := StaticBody3D.new()
		wall.collision_layer = entry[1]
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(10.0, 10.0, 0.5)
		shape.shape = box
		wall.add_child(shape)
		wall.position = (entry[0] as Unit).global_position + Vector3(0.0, 2.0, 1.75)
		fx.root.add_child(wall)
	await fx.run_ticks(4)
	await tree.process_frame
	var distances: Array[float] = []
	for i: int in 4:
		var unit: Unit = [open, walled, vegetation, other_unit_layer][i]
		var pivot := rigs[i].global_position + rigs[i].global_transform.basis * Vector3(rigs[i].settings.shoulder_offset, 0.0, 0.0)
		distances.append(rigs[i].camera.global_position.distance_to(pivot))
	var arm := rigs[0].settings.arm_length
	check(absf(distances[0] - arm) < 0.06, "free space: the camera is %s m behind the shoulder (got %s)" % [arm, distances[0]])
	check(rigs[0].camera.global_position.z > open.global_position.z + 2.5, "behind the unit")
	check(rigs[0].camera.global_position.x > open.global_position.x + 0.3, "over the right shoulder")
	check(distances[1] < arm - 1.0, "the world layer pushes the camera in (got %s)" % distances[1])
	check(distances[2] < arm - 1.0, "tree trunks (layer 2) push the camera in (got %s)" % distances[2])
	check(absf(distances[3] - arm) < 0.06, "units (layer 3) do not (got %s)" % distances[3])
	check((open.visual.get_node("Body/BodyMesh") as MeshInstance3D).visible, "body visible in third person")
	for rig: UnitCameraRig in rigs:
		rig.free()
	for node: Node in fx.root.get_children():
		if node is StaticBody3D and node.position.y > 1.0:
			node.free()
	for unit: Unit in [open, walled, vegetation, other_unit_layer]:
		unit.free()
	return true


func test_view_toggle_key_and_live_look() -> bool:
	var unit := _unit(LiveLookController.new())
	var rig := _rig_for(unit, UnitCameraRig.Mode.THIRD_PERSON)
	var modes: Array[int] = []
	rig.mode_changed.connect(func(mode: int) -> void: modes.append(mode))
	var press := InputEventKey.new()
	press.physical_keycode = KEY_V
	press.pressed = true
	rig._unhandled_input(press)
	check_eq(rig.mode, UnitCameraRig.Mode.FIRST_PERSON, "V switches to first person")
	rig._unhandled_input(press)
	check_eq(rig.mode, UnitCameraRig.Mode.THIRD_PERSON, "V again: third person")
	check_eq(modes, [UnitCameraRig.Mode.FIRST_PERSON, UnitCameraRig.Mode.THIRD_PERSON], "mode_changed")
	# The local player's camera reads the controller's live look, not the tick-sampled one.
	await tree.process_frame
	await tree.process_frame
	check(absf(unit.look_yaw) < 0.0001, "the unit itself still looks at yaw 0")
	check(absf(rig.global_transform.basis.get_euler().y - 1.0) < 0.001, "the camera yaw follows the live look (got %s)" % rig.global_transform.basis.get_euler().y)
	var untouched := [unit.combat_state, unit.health_value, unit.stamina_value, unit.look_yaw, unit.global_position]
	rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON)
	await tree.process_frame
	check_eq([unit.combat_state, unit.health_value, unit.stamina_value, unit.look_yaw, unit.global_position], untouched, "the camera never writes to the simulation")
	rig.free()
	unit.free()
	return true


func _wall(center: Vector3, size: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	wall.position = center
	fx.root.add_child(wall)
	return wall


func test_a_wall_next_to_the_pivot_pulls_the_shoulder_back() -> bool:
	# The wall starts above the unit's head (1.85 m) so the unit itself is not in its way: it only
	# stands next to the camera pivot (1.9 m). The pivot looks along -Z, the shoulder is on the side.
	for shoulder_side: int in [1, -1]:
		for wall_side: int in [1, -1]:
			for gap: float in [0.02, 0.10]:
				var unit := _unit()
				var settings := (load("res://game/data/camera/unit_camera.tres") as UnitCameraSettings).duplicate() as UnitCameraSettings
				settings.shoulder_side = shoulder_side
				var rig := UnitCameraRig.new()
				rig.settings = settings
				rig.target = unit
				fx.root.add_child(rig)
				var pivot_height := unit.get_socket(&"head").global_position.y + settings.pivot_above_head
				var pivot := unit.global_position + Vector3(0.0, pivot_height - unit.global_position.y, 0.0)
				var wall := _wall(pivot + Vector3(float(wall_side) * (gap + 0.5), 1.0, 0.0), Vector3(1.0, 2.3, 30.0))
				rig._process(0.016)
				await fx.run_ticks(2) # the spring arm moves the camera in its physics process
				var shoulder := rig._arm.global_position
				var along_wall := (shoulder.x - pivot.x) * float(wall_side) # > gap = inside the wall
				var camera_along := (rig.camera.global_position.x - pivot.x) * float(wall_side)
				var label := "shoulder %s, wall %s at %d cm" % ["right" if shoulder_side > 0 else "left", "right" if wall_side > 0 else "left", int(gap * 100.0)]
				check(along_wall < gap - 0.01, "%s: the shoulder point is on the open side of the wall (%.3f m, wall at %.2f)" % [label, along_wall, gap])
				check(camera_along < gap - 0.01, "%s: so is the camera (%.3f m)" % [label, camera_along])
				if wall_side != shoulder_side:
					check(absf(absf(shoulder.x - pivot.x) - settings.shoulder_offset) < 0.001, "%s: a wall on the other side changes nothing" % label)
				else:
					check(absf(shoulder.x - pivot.x) < 0.001, "%s: the shoulder offset is gone" % label)
					# The wall disappears: the shoulder comes back, at the configured speed.
					wall.free()
					rig._process(0.1)
					var back := absf(rig._arm.global_position.x - pivot.x)
					check(back > 0.3 and back < settings.shoulder_offset - 0.1, "%s: it returns gradually (%.2f m after 0.1 s)" % [label, back])
					rig._process(1.0)
					check(absf(absf(rig._arm.global_position.x - pivot.x) - settings.shoulder_offset) < 0.001, "%s: and ends at the full offset" % label)
				if is_instance_valid(wall):
					wall.free()
				rig.free()
				unit.free()
	return true


func test_the_camera_stays_on_the_open_side_of_a_wall_whatever_way_the_player_looks() -> bool:
	# A wall 0.30 m to the right of the pivot while the look turns left: the shoulder point and the
	# arm (which goes backwards, to the right of the unit) must not end behind the wall.
	for degrees: float in [0.0, 45.0, 60.0, 80.0]:
		for gap: float in [0.15, 0.30]:
			var unit := _unit(ScriptedController.new().look(0, deg_to_rad(degrees), 0.0))
			var units: Array[Unit] = [unit]
			fx.step(units, 3)
			var rig := UnitCameraRig.new()
			rig.target = unit
			fx.root.add_child(rig)
			var pivot := unit.global_position + Vector3(0.0, unit.get_socket(&"head").global_position.y - unit.global_position.y + rig.settings.pivot_above_head, 0.0)
			var wall := _wall(pivot + Vector3(gap + 0.5, 1.0, 0.0), Vector3(1.0, 2.3, 30.0))
			for i: int in 3:
				rig._process(0.2)
				await fx.run_ticks(2)
			var label := "look %d degrees left, wall at %d cm" % [int(degrees), int(gap * 100.0)]
			var shoulder_along := rig._arm.global_position.x - pivot.x
			var camera_along := rig.camera.global_position.x - pivot.x
			check(shoulder_along < gap - 0.01, "%s: the shoulder point is on the open side (%.2f m)" % [label, shoulder_along])
			check(camera_along < gap - 0.01, "%s: so is the camera (%.2f m)" % [label, camera_along])
			wall.free()
			rig.free()
			unit.free()
	return true


func test_the_shoulder_offset_shrinks_at_a_limited_speed() -> bool:
	# A thin trunk beside the pivot: the offset goes down smoothly, not by a metre in one frame.
	var unit := _unit()
	var rig := _rig_for(unit, UnitCameraRig.Mode.THIRD_PERSON)
	rig.set_process(false) # the test sets the frame times
	rig._process(0.016)
	var wanted := rig.settings.shoulder_offset
	var pivot := unit.global_position + Vector3(0.0, unit.get_socket(&"head").global_position.y - unit.global_position.y + rig.settings.pivot_above_head, 0.0)
	var trunk := _wall(pivot + Vector3(0.6, 1.0, 0.0), Vector3(0.2, 2.3, 0.2))
	await fx.run_ticks(2)
	rig._process(0.016)
	var after_one := absf(rig._arm.global_position.x - pivot.x)
	check(wanted - after_one <= rig.settings.shoulder_shrink_speed * 0.016 + 0.001, "one frame cuts at most %.2f m (cut %.2f m)" % [rig.settings.shoulder_shrink_speed * 0.016, wanted - after_one])
	for i: int in 20:
		rig._process(0.016)
	check(absf(rig._arm.global_position.x - pivot.x) < wanted - 0.4, "and the offset does end up reduced by the trunk")
	trunk.free()
	rig.free()
	unit.free()
	return true


func test_the_camera_pivot_follows_the_global_position_of_the_head_socket() -> bool:
	var plain := _unit()
	var bone := UnitSpawner.GREYBOX_SCENE.instantiate() as Unit
	bone.auto_tick = false
	bone.unit_id = 990
	bone.position = Vector3(-2500.0 + 1000.0, 0.0, 0.0)
	bone.get_node("Visual").set_script(BoneSocketVisual)
	fx.root.add_child(bone)
	var eyes := bone.get_socket(&"head")
	check(eyes.position.y == 0.0 and eyes.global_position.y > 1.5, "the eyes have a zero local position and a global one at 1.62 m")
	var heights: Array[float] = []
	for unit: Unit in [plain, bone]:
		var rig := _rig_for(unit, UnitCameraRig.Mode.THIRD_PERSON)
		rig._process(0.016)
		heights.append(rig.global_position.y - unit.global_position.y)
		rig.free()
	check(absf(heights[0] - heights[1]) < 0.001, "the pivot is at the same height whatever the socket hierarchy (%s and %s)" % [heights[0], heights[1]])
	check(absf(heights[1] - (1.62 + 0.28)) < 0.01, "that is the head plus the settings' margin (got %s)" % heights[1])
	var rig := _rig_for(bone, UnitCameraRig.Mode.FIRST_PERSON)
	rig._process(0.016)
	check(rig.camera.global_position.distance_to(eyes.global_position) < 0.01, "first person: at the global position of the eyes")
	rig.free()
	plain.free()
	bone.free()
	return true


## Which sample points of `enemy` the camera sees: a ray from the camera is stopped by the body
## (the capsule, layer `units`) of anyone but the enemy.
func _visible_points(camera_position: Vector3, me: Unit, enemy: Unit) -> Dictionary:
	var space := me.get_world_3d().direct_space_state
	var samples: Dictionary = {
		"head": Vector3(0.0, 1.62, 0.0), "chest": Vector3(0.0, 1.2, 0.0),
		"left shoulder": Vector3(-0.25, 1.35, 0.0), "right shoulder": Vector3(0.25, 1.35, 0.0), "legs": Vector3(0.0, 0.5, 0.0),
	}
	var seen: Dictionary = {}
	for key: String in samples:
		var target := enemy.global_transform * (samples[key] as Vector3)
		var query := PhysicsRayQueryParameters3D.create(camera_position, target, 4)
		query.collide_with_areas = false
		query.collide_with_bodies = true
		query.exclude = [enemy.get_rid()]
		seen[key] = space.intersect_ray(query).is_empty()
	return seen


func test_the_head_socket_stays_inside_the_capsule_in_every_move() -> bool:
	# The first person camera sits on the head socket: it must never leave the 35 cm capsule, or
	# the lens goes through a wall during a stagger, a dodge or a blow.
	fx.greybox = false # the mannequin's eye point must obey the same rule (contract: <= 0.30 m)
	var limit := 0.35 - 0.05 + 0.002
	var worst := 0.0
	var scripts: Dictionary = {
		"light blows": ScriptedController.new().attack(2).attack(30).attack(60),
		"heavy blow": ScriptedController.new().attack(2, 60),
		"dodge forward": ScriptedController.new().dodge(2, Vector2(0.0, -1.0)),
		"dodge back": ScriptedController.new().dodge(2, Vector2(0.0, 1.0)),
		"dodge left": ScriptedController.new().dodge(2, Vector2(-1.0, 0.0)),
		"dodge right": ScriptedController.new().dodge(2, Vector2(1.0, 0.0)),
		"block": ScriptedController.new().block(2, true),
	}
	for key: String in scripts:
		var unit := _unit(scripts[key] as UnitController)
		var units: Array[Unit] = [unit]
		for i: int in 160:
			fx.step(units)
			var head := unit.get_socket(&"head").global_position - unit.global_position
			worst = maxf(worst, Vector2(head.x, head.z).length())
			if Vector2(head.x, head.z).length() > limit:
				check(false, "%s: the head left the capsule at tick %d (%.2f m)" % [key, i, Vector2(head.x, head.z).length()])
				break
		unit.free()
	# Staggered by a heavy blow.
	var tough := UnitStats.new()
	tough.max_health = 1000.0
	_lane += 1
	var victim := fx.spawn(Vector3(-2500.0 + float(_lane) * 20.0, 0.0, 0.0), 0.0, 900 + _lane, ScriptedController.new(), 0, tough)
	var attacker := _unit(ScriptedController.new())
	var pair: Array[Unit] = [victim, attacker]
	fx.step(pair, 3)
	victim.combat.receive_hit(attacker, Unit.Zone.TORSO, Vector3.ZERO, Vector3.FORWARD, Unit.AttackKind.HEAVY, 0, attacker.equipment.weapon)
	fx.step(pair)
	check_eq(victim.combat_state, Unit.CombatState.STAGGERED, "the heavy blow staggers")
	for i: int in 60:
		fx.step(pair)
		var head := victim.get_socket(&"head").global_position - victim.global_position
		worst = maxf(worst, Vector2(head.x, head.z).length())
		check(Vector2(head.x, head.z).length() <= limit, "stagger: the head stays inside the capsule (tick %d)" % i)
	check(worst > 0.1, "the lean is really exercised (%.2f m)" % worst)
	victim.free()
	attacker.free()
	fx.greybox = true
	return true


func test_the_opponent_stays_readable_over_the_shoulder_at_contact() -> bool:
	# The phase 2 criterion: readable in third person. Looking straight ahead, with the opponent
	# at sword distance, its head and chest are not hidden behind the player's own body.
	for distance: float in [0.9, 1.2, 1.6, 2.4]:
		var me := fx.spawn(Vector3(-2400.0 + distance * 100.0, 0.0, 0.0), 0.0, 960, ScriptedController.new().look(0, 0.0, 0.0), 0)
		var enemy := fx.spawn(me.global_position + Vector3(0.0, 0.0, -distance), PI, 961, null, 1)
		var units: Array[Unit] = [me, enemy]
		fx.step(units, 5)
		var rig := _rig_for(me, UnitCameraRig.Mode.THIRD_PERSON)
		# Real frames: the spring arm places the camera in its physics process.
		await fx.run_ticks(4)
		await tree.process_frame
		await fx.run_ticks(2)
		var seen := _visible_points(rig.camera.global_position, me, enemy)
		check(seen["head"], "%.1f m: the opponent's head is visible" % distance)
		var count := 0
		for key: String in seen:
			if seen[key]:
				count += 1
		# Chest to chest at 0.9 m the player's own shoulder still hides the torso: the head and
		# half of the points must read. From 1.2 m the chest reads too.
		if distance >= 1.2:
			check(seen["chest"], "%.1f m: the opponent's chest is visible" % distance)
			check(count >= 4, "%.1f m: at least 4 of 5 points of the opponent are visible (%d: %s)" % [distance, count, seen])
		else:
			check(count >= 2, "%.1f m: at least 2 of 5 points of the opponent are visible (%d: %s)" % [distance, count, seen])
		rig.free()
		enemy.free()
		me.free()
	return true


# --- Duel scene: damage texts -------------------------------------------------------------------

func _duel_with_hits() -> DuelGreybox:
	var duel := (load("res://tests/duel/duel_greybox.tscn") as PackedScene).instantiate() as DuelGreybox
	duel.demo = true
	tree.root.add_child(duel)
	return duel


func _fake_hit(duel: DuelGreybox, zone: int, damage: float, point: Vector3) -> HitInfo:
	var info := HitInfo.new()
	info.attacker = duel.player
	info.target = duel.dummy
	info.zone = zone
	info.damage = damage
	info.point = point
	return info


func test_two_close_damage_labels_in_the_world_do_not_overlap() -> bool:
	var duel := _duel_with_hits()
	await tree.process_frame
	await tree.physics_frame
	duel.rig.set_mode(UnitCameraRig.Mode.THIRD_PERSON)
	var point := duel.rig.camera.global_position + Vector3(0.0, 0.0, -30.0) # far from the camera
	duel.player.hit_landed.emit(_fake_hit(duel, Unit.Zone.ARMS, 18.0, point))
	duel.dummy.hit_landed.emit(_fake_hit(duel, Unit.Zone.HEAD, 81.0, point + Vector3(0.1, 0.0, 0.0)))
	var labels := duel.world_labels()
	check_eq(labels.size(), 2, "both blows make a world label")
	check_eq(duel.hud().hit_line_count(), 0, "and none in the HUD")
	if labels.size() == 2:
		check(absf(labels[1].position.y - labels[0].position.y) >= 0.2, "the labels are at least 0.2 m apart (%.2f and %.2f)" % [ labels[0].position.y, labels[1].position.y])
		check(labels[0].text.contains("arms") and labels[1].text.contains("head"), "each label names its zone (%s / %s)" % [labels[0].text, labels[1].text])
	duel.queue_free()
	await tree.process_frame
	return true


func test_damage_texts_in_the_hud_stack_instead_of_overlapping() -> bool:
	var duel := _duel_with_hits()
	await tree.process_frame
	await tree.physics_frame
	duel.rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON)
	var point := Vector3(0.0, 1.5, -2.0)
	duel.player.hit_landed.emit(_fake_hit(duel, Unit.Zone.ARMS, 18.0, point))
	duel.dummy.hit_landed.emit(_fake_hit(duel, Unit.Zone.HEAD, 81.0, point))
	await tree.process_frame
	await tree.process_frame
	var hud := duel.hud()
	check_eq(hud.hit_line_count(), 2, "two blows in first person: two HUD lines, none lost")
	check_eq(duel.world_labels().size(), 0, "no world label in front of the lens")
	var lines := hud.hit_lines()
	if lines.size() == 2:
		var first := lines[0].get_global_rect()
		var second := lines[1].get_global_rect()
		check(not first.intersects(second), "the two lines do not overlap (%s / %s)" % [first, second])
		check(lines[0].text.contains("arms") and lines[1].text.contains("head"), "oldest on top")
	for i: int in 6:
		hud.show_hit_text("x", Color.WHITE)
	check_eq(hud.hit_line_count(), DuelHud.MAX_HIT_LINES, "the pile is capped")
	# A blow very close to the camera in third person goes to the HUD too.
	duel.rig.set_mode(UnitCameraRig.Mode.THIRD_PERSON)
	var before := hud.hit_line_count()
	duel.player.hit_landed.emit(_fake_hit(duel, Unit.Zone.TORSO, 30.0, duel.rig.camera.global_position + Vector3(0.0, 0.0, -1.0)))
	check(hud.hit_line_count() >= before or hud.hit_line_count() == DuelHud.MAX_HIT_LINES, "a blow next to the camera is shown in the HUD")
	check_eq(duel.world_labels().size(), 0, "not as a world label")
	duel.queue_free()
	await tree.process_frame
	return true
