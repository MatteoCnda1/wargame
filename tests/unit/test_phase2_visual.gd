extends TestSuite
## Phase 2, presentation side: mannequin, humanoid retarget, animation library, UnitVisual
## (AnimationTree, sockets, hitboxes), ragdoll. Driven by FakeUnit (tests/visual/fake_unit.gd).

const VISUAL_SCENE: PackedScene = preload("res://game/units/visual/unit_visual.tscn")
const MANNEQUIN: PackedScene = preload("res://assets/models/characters/mannequin/mannequin.glb")
const LIBRARY_PATH := "res://assets/animations/humanoid_v1.res"

## Every state the AnimationTree must contain (docs/ASSET_PIPELINE.md §4, V1 list).
const REQUIRED_STATES: PackedStringArray = [
	"Locomotion", "Crouch", "Sprint", "JumpStart", "Fall", "Land",
	"Attack1", "Attack2", "Attack3", "HeavyCharge", "HeavyHold", "HeavyStrike",
	"BlockEnter", "BlockHold", "BlockImpact",
	"DodgeForward", "DodgeBack", "DodgeLeft", "DodgeRight", "Stunned",
	"HitFront", "HitBack", "HitLeft", "HitRight", "Death",
]
const OPTIONAL_PROFILE_BONES: PackedStringArray = ["LeftEye", "RightEye", "Jaw"]

## Physics ticks to let a state change show up (travel + cross-fade).
const SETTLE: int = 8

var _world: Node3D


func before_all() -> void:
	_world = Node3D.new()
	tree.root.add_child(_world)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 2, 200)
	shape.shape = box
	shape.position = Vector3(0, -1, 0)
	floor_body.add_child(shape)
	_world.add_child(floor_body)


func after_all() -> void:
	_world.queue_free()
	await tree.process_frame


## A fake unit with a UnitVisual bound to it, in the test world.
func _spawn(at: Vector3 = Vector3.ZERO) -> Array:
	var unit := FakeUnit.new()
	_world.add_child(unit)
	unit.position = at
	var visual: UnitVisual = VISUAL_SCENE.instantiate()
	unit.add_child(visual)
	visual.bind(unit)
	return [unit, visual]


func _despawn(pair: Array) -> void:
	(pair[0] as Node).queue_free()
	await tree.process_frame


func _frames(count: int) -> void:
	for i in count:
		await tree.physics_frame


func test_mannequin_skeleton_matches_humanoid_profile() -> bool:
	var model: Node = MANNEQUIN.instantiate()
	var skeleton := model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	check(skeleton != null, "mannequin has a Skeleton3D named GeneralSkeleton")
	if skeleton == null:
		model.free()
		return true
	var profile := SkeletonProfileHumanoid.new()
	var missing: PackedStringArray = []
	for i in profile.bone_size:
		var bone_name: String = profile.get_bone_name(i)
		if skeleton.find_bone(bone_name) < 0 and not OPTIONAL_PROFILE_BONES.has(bone_name):
			missing.append(bone_name)
	check(missing.is_empty(), "every humanoid profile bone exists (missing: %s)" % ", ".join(missing))
	check_eq(skeleton.get_bone_parent(skeleton.find_bone("Head")), skeleton.find_bone("Neck"), "Head is a child of Neck")
	check_eq(skeleton.get_bone_parent(skeleton.find_bone("LeftHand")), skeleton.find_bone("LeftLowerArm"), "LeftHand is a child of LeftLowerArm")
	var height: float = skeleton.get_bone_global_rest(skeleton.find_bone("Head")).origin.y
	check(height > 1.4 and height < 1.8, "head bone at a human height (%.2f m)" % height)
	model.free()
	return true


func test_animation_library_is_complete_and_retargeted() -> bool:
	var library := load(LIBRARY_PATH) as AnimationLibrary
	check(library != null, "humanoid_v1 library loads")
	if library == null:
		return true
	var model: Node = MANNEQUIN.instantiate()
	var skeleton := model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	# Every clip the tree uses exists, and every skeleton track points at a real bone.
	var clips: Array[String] = []
	for state: String in UnitAnimationTree.CLIP_STATES:
		clips.append(UnitAnimationTree.CLIP_STATES[state])
	for state: String in UnitAnimationTree.SEEK_STATES:
		clips.append(UnitAnimationTree.SEEK_STATES[state])
	clips.append_array(["idle", "idle_armed", "walk", "run", "sprint", "crouch_idle", "crouch_walk"])
	for clip: String in clips:
		check(library.has_animation(clip), "library has clip %s" % clip)
		if not library.has_animation(clip):
			continue
		var animation: Animation = library.get_animation(clip)
		var broken: int = 0
		for track in animation.get_track_count():
			var path: String = str(animation.track_get_path(track))
			if not path.begins_with("%GeneralSkeleton:") or skeleton.find_bone(path.get_slice(":", 1)) < 0:
				broken += 1
		check_eq(broken, 0, "clip %s only animates humanoid bones" % clip)
		check(animation.length > 0.05, "clip %s has a length" % clip)
	for looping: String in ["idle", "idle_armed", "walk", "run", "sprint", "crouch_idle", "crouch_walk", "jump_fall", "block_hold"]:
		check_eq(library.get_animation(looping).loop_mode, Animation.LOOP_LINEAR, "%s loops" % looping)
	# Root motion is removed: no clip moves the Root bone.
	for clip: String in library.get_animation_list():
		check_eq(library.get_animation(clip).find_track(NodePath("%GeneralSkeleton:Root"), Animation.TYPE_POSITION_3D), -1, "%s has no root motion" % clip)
	model.free()
	return true


func test_tuning_resource_loads() -> bool:
	var tuning := load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning
	check(tuning != null, "unit_visual_tuning.tres loads")
	if tuning != null:
		for clip: String in ["attack_light_1", "attack_light_2", "attack_light_3", "attack_heavy"]:
			check(tuning.attack_timings.has(clip), "attack timing for %s" % clip)
			var timing: Vector2 = tuning.attack_timings[clip]
			check(timing.x > 0.0 and timing.y > timing.x, "attack timing for %s is ordered" % clip)
	return true


func test_sockets_exist_and_are_placed() -> bool:
	var pair: Array = _spawn()
	var visual: UnitVisual = pair[1]
	await _frames(SETTLE)
	for socket_name: StringName in [&"weapon_r", &"shield_l", &"head", &"weapon_guard", &"weapon_tip"]:
		check(visual.get_socket(socket_name) != null, "socket %s exists" % socket_name)
	check(visual.get_socket(&"nonexistent") == null, "unknown socket is null")
	var skeleton: Skeleton3D = visual.get_skeleton()
	check_eq(visual.get_socket(&"weapon_r").get_parent().get_parent(), skeleton, "weapon_r hangs on the skeleton (BoneAttachment3D)")
	check_eq((visual.get_socket(&"weapon_r").get_parent() as BoneAttachment3D).bone_name, "RightHand", "weapon_r is on the right hand")
	check_eq((visual.get_socket(&"shield_l").get_parent() as BoneAttachment3D).bone_name, "LeftLowerArm", "shield_l is on the left forearm")
	check_eq((visual.get_socket(&"head").get_parent() as BoneAttachment3D).bone_name, "Head", "head socket is on the Head bone")
	var eye: Vector3 = visual.get_socket(&"head").global_position
	check(eye.y > 1.3 and eye.y < 1.8, "eyes at a human height (%.2f m)" % eye.y)
	var points: Array[Node3D] = visual.weapon_trace_points()
	check_eq(points.size(), 2, "two trace points (guard, tip)")
	if points.size() == 2:
		var blade: float = points[0].global_position.distance_to(points[1].global_position)
		check(absf(blade - 0.85) < 0.02, "blade is 0.85 m long (%.3f)" % blade)
	await _despawn(pair)
	return true


func test_hitbox_bones_cover_the_four_zones() -> bool:
	var pair: Array = _spawn()
	var visual: UnitVisual = pair[1]
	var zones: Dictionary = visual.hitbox_bones()
	var seen: Dictionary = {}
	for bone: String in zones:
		seen[zones[bone]] = true
		check(visual.get_skeleton().find_bone(bone) >= 0, "hitbox bone %s exists" % bone)
	for zone: StringName in [&"HEAD", &"TORSO", &"ARMS", &"LEGS"]:
		check(seen.has(zone), "zone %s is covered" % zone)
	check_eq(zones["Head"], &"HEAD", "Head -> HEAD")
	check_eq(zones["Chest"], &"TORSO", "Chest -> TORSO")
	check_eq(zones["LeftLowerArm"], &"ARMS", "LeftLowerArm -> ARMS")
	check_eq(zones["RightLowerLeg"], &"LEGS", "RightLowerLeg -> LEGS")
	var areas: Array[Area3D] = visual.create_hitboxes()
	check(areas.size() >= 14, "a hitbox per main bone (%d)" % areas.size())
	var area_zones: Dictionary = {}
	for area: Area3D in areas:
		check_eq(area.collision_layer, 8, "hitbox on layer 4")
		check_eq(area.collision_mask, 0, "hitbox masks nothing")
		area_zones[area.get_meta(&"hit_zone")] = true
	check_eq(area_zones.size(), 4, "hitboxes carry the four zones")
	check_eq(visual.create_hitboxes().size(), areas.size(), "create_hitboxes is idempotent")
	await _despawn(pair)
	return true


func test_animation_tree_contains_every_state_and_runs_in_physics_mode() -> bool:
	var pair: Array = _spawn()
	var visual: UnitVisual = pair[1]
	var animation_tree: AnimationTree = visual.get_animation_tree()
	check_eq(animation_tree.callback_mode_process, AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS, "AnimationTree callback_mode_process is PHYSICS")
	check(animation_tree.active, "AnimationTree is active")
	check_eq(visual.get_skeleton().modifier_callback_mode_process, Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS, "skeleton updates in physics")
	var machine := animation_tree.tree_root as AnimationNodeStateMachine
	check(machine != null, "tree root is a state machine")
	for state: String in REQUIRED_STATES:
		check(machine.has_node(state), "state %s exists" % state)
	var space := (machine.get_node("Locomotion") as AnimationNodeBlendTree).get_node("Space") as AnimationNodeBlendSpace2D
	check_eq(space.get_blend_point_count(), 17, "locomotion blend space: rest + 8 walk + 8 run")
	# The 8 walk directions are really covered (right, forward-right, back-left...).
	var directions: Dictionary = {}
	for point in space.get_blend_point_count():
		var position: Vector2 = space.get_blend_point_position(point)
		if position.length() > 0.1:
			directions[snappedf(rad_to_deg(position.angle()), 1.0)] = true
	check_eq(directions.size(), 8, "8 distinct directions in the blend space")
	await _despawn(pair)
	return true


func test_fake_unit_follows_the_contract() -> bool:
	var unit := FakeUnit.new()
	for property: String in ["unit_id", "player_id", "army_id", "velocity", "is_crouching", "look_yaw", "look_pitch",
			"combat_state", "attack_kind", "combo_index", "state_progress", "dodge_direction", "health", "stamina"]:
		check(property in unit, "fake unit has property %s" % property)
	check(unit.has_method("is_on_floor"), "fake unit has is_on_floor()")
	for signal_name: String in ["combat_state_changed", "attack_started", "hit_landed", "hit_received", "blocked", "jumped",
			"landed", "footstep", "health_changed", "stamina_changed", "exhausted", "died"]:
		check(unit.has_signal(signal_name), "fake unit has signal %s" % signal_name)
	check_eq(FakeUnit.CombatState.keys(), ["IDLE", "WINDUP", "ACTIVE", "RECOVERY", "BLOCKING", "BLOCK_IMPACT", "DODGING", "STAGGERED", "DEAD"], "CombatState order of the contract")
	check_eq(UnitVisual.CombatState.keys(), FakeUnit.CombatState.keys(), "UnitVisual reads the same enum order")
	unit.free()
	return true


func test_combat_states_lead_to_the_expected_animation() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	var S := FakeUnit.CombatState
	await _frames(2)
	check_eq(visual.current_state(), &"Locomotion", "idle unit -> Locomotion")
	# Light attacks: the combo index picks the clip, every phase stays on it.
	for combo in 3:
		for phase: int in [S.WINDUP, S.ACTIVE, S.RECOVERY]:
			unit.set_combat_state(phase, FakeUnit.AttackKind.LIGHT, combo)
			unit.state_progress = 0.5
			await _frames(SETTLE)
			check_eq(visual.current_state(), StringName("Attack%d" % (combo + 1)), "light %d phase %d -> Attack%d" % [combo, phase, combo + 1])
	# Heavy: charge, hold (charged, progress stays at 1), strike.
	unit.set_combat_state(S.WINDUP, FakeUnit.AttackKind.HEAVY)
	unit.state_progress = 0.5
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"HeavyCharge", "heavy windup -> HeavyCharge")
	unit.state_progress = 1.0
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"HeavyHold", "heavy charged -> HeavyHold")
	unit.set_combat_state(S.ACTIVE, FakeUnit.AttackKind.HEAVY)
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"HeavyStrike", "heavy active -> HeavyStrike")
	unit.set_combat_state(S.RECOVERY, FakeUnit.AttackKind.HEAVY)
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"HeavyStrike", "heavy recovery -> HeavyStrike")
	# Block: enter, then hold; impact.
	unit.set_combat_state(S.BLOCKING)
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"BlockEnter", "blocking -> BlockEnter")
	await _frames(int(visual.tuning.block_enter_time * 60.0) + 6)
	check_eq(visual.current_state(), &"BlockHold", "blocking for a while -> BlockHold")
	unit.set_combat_state(S.BLOCK_IMPACT)
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"BlockImpact", "block impact -> BlockImpact")
	# Dodges: contract directions are Input.get_vector style (forward = -y).
	for case: Array in [[Vector2(0, -1), &"DodgeForward"], [Vector2(0, 1), &"DodgeBack"], [Vector2(-1, 0), &"DodgeLeft"], [Vector2(1, 0), &"DodgeRight"]]:
		unit.set_combat_state(S.DODGING, FakeUnit.AttackKind.LIGHT, 0, case[0])
		await _frames(SETTLE)
		check_eq(visual.current_state(), case[1], "dodge %s -> %s" % [case[0], case[1]])
	unit.set_combat_state(S.STAGGERED)
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"Stunned", "staggered -> Stunned")
	unit.set_combat_state(S.IDLE)
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"Locomotion", "back to idle -> Locomotion")
	await _despawn(pair)
	return true


func test_locomotion_air_and_reactions() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	await _frames(2)
	unit.velocity = Vector3(0, 0, -5.8)
	unit.is_sprinting = true
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"Sprint", "fast movement -> Sprint")
	unit.is_sprinting = false
	unit.velocity = Vector3(1.5, 0, 0)
	unit.is_crouching = true
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"Crouch", "crouched -> Crouch")
	unit.is_crouching = false
	unit.velocity = Vector3.ZERO
	unit.airborne = true
	unit.jumped.emit()
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"JumpStart", "jump -> JumpStart")
	await _frames(int(visual.tuning.jump_start_time * 60.0) + 6)
	check_eq(visual.current_state(), &"Fall", "airborne a while -> Fall")
	unit.airborne = false
	unit.landed.emit(3.0)
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"Land", "landed -> Land")
	await _frames(int(visual.tuning.land_min_time * 60.0) + 6)
	check_eq(visual.current_state(), &"Locomotion", "landing over -> Locomotion")
	# Hit reactions by the side the blow comes from (unit looks along -Z at yaw 0).
	for case: Array in [[Vector3(0, 0, 1), &"HitFront"], [Vector3(0, 0, -1), &"HitBack"], [Vector3(-1, 0, 0), &"HitRight"], [Vector3(1, 0, 0), &"HitLeft"]]:
		unit.hit_received.emit({"direction": case[0]})
		await _frames(SETTLE)
		check_eq(visual.current_state(), case[1], "blow along %s -> %s" % [case[0], case[1]])
		await _frames(int(visual.tuning.hit_reaction_time * 60.0) + 6)
	check_eq(visual.current_state(), &"Locomotion", "reaction over -> Locomotion")
	# A blow during an attack does not interrupt the swing.
	unit.set_combat_state(FakeUnit.CombatState.ACTIVE)
	unit.hit_received.emit({"direction": Vector3(0, 0, 1)})
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"Attack1", "hit during an attack keeps the attack")
	await _despawn(pair)
	return true


func test_attack_clip_time_follows_state_progress() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	var tuning: UnitVisualTuning = visual.tuning
	var timing: Vector2 = tuning.attack_timings["attack_light_1"]
	var animation_tree: AnimationTree = visual.get_animation_tree()
	var playback := animation_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	unit.set_combat_state(FakeUnit.CombatState.WINDUP, FakeUnit.AttackKind.LIGHT, 0)
	var previous: float = -1.0
	for progress: float in [0.25, 0.5, 0.75, 1.0]:
		unit.state_progress = progress
		await _frames(SETTLE)
		var position: float = playback.get_current_play_position()
		check(absf(position - timing.x * progress) < 0.04, "windup progress %.2f plays clip time %.3f (got %.3f)" % [progress, timing.x * progress, position])
		check(position > previous, "clip time advances with progress")
		previous = position
	unit.set_combat_state(FakeUnit.CombatState.RECOVERY, FakeUnit.AttackKind.LIGHT, 0)
	unit.state_progress = 0.5
	await _frames(SETTLE)
	var expected: float = lerpf(timing.y, (load(LIBRARY_PATH) as AnimationLibrary).get_animation("attack_light_1").length, 0.5)
	check(absf(playback.get_current_play_position() - expected) < 0.05, "recovery progress 0.5 plays clip time %.3f (got %.3f)" % [expected, playback.get_current_play_position()])
	await _despawn(pair)
	return true


func test_animation_lod_and_first_person_helpers() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	var animation_tree: AnimationTree = visual.get_animation_tree()
	await _frames(2)
	visual.set_animation_lod(1)
	check_eq(animation_tree.callback_mode_process, AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL, "LOD 1 advances by hand")
	unit.set_combat_state(FakeUnit.CombatState.STAGGERED)
	await _frames(SETTLE + 8)
	check_eq(visual.current_state(), &"Stunned", "LOD 1 still follows the unit")
	visual.set_animation_lod(2)
	check(not animation_tree.active, "LOD 2 freezes the pose")
	visual.set_animation_lod(0)
	check_eq(animation_tree.callback_mode_process, AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS, "LOD 0 is the physics mode again")
	check(animation_tree.active, "LOD 0 reactivates the tree")
	visual.set_body_visible(false)
	var mesh := visual.get_skeleton().find_child("Mannequin", false, false) as MeshInstance3D
	check(mesh != null and not mesh.visible, "set_body_visible(false) hides the mannequin")
	visual.set_body_visible(true)
	check(mesh.visible, "set_body_visible(true) shows it again")
	await _despawn(pair)
	return true


func test_death_hands_over_to_the_ragdoll() -> bool:
	var pair: Array = _spawn(Vector3(0, 0.02, 0))
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	await _frames(2)
	unit.set_combat_state(FakeUnit.CombatState.DEAD)
	unit.died.emit({"direction": Vector3(0, 0, -1)})
	await _frames(SETTLE)
	check_eq(visual.current_state(), &"Death", "died -> Death animation")
	check(not visual.is_ragdoll_active(), "ragdoll waits for the death delay")
	await _frames(int(visual.tuning.death_ragdoll_delay * 60.0) + 10)
	check(visual.is_ragdoll_active(), "ragdoll starts after the death delay")
	await _despawn(pair)
	return true


func test_ragdoll_settles_on_flat_ground_without_exploding() -> bool:
	var pair: Array = _spawn(Vector3(0, 0.0, 0))
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	unit.velocity = Vector3(0, 0, -3.0)
	await _frames(20)
	visual.start_ragdoll(Vector3(0, 40, -120))
	check(visual.is_ragdoll_active(), "ragdoll is active")
	var bodies: Array[PhysicalBone3D] = visual.ragdoll_bodies()
	check_eq(bodies.size(), UnitRagdoll.BODIES.size(), "one physical bone per ragdoll body")
	var layers_ok: bool = true
	for body: PhysicalBone3D in bodies:
		layers_ok = layers_ok and body.collision_layer == 16 and body.collision_mask == 1
	check(layers_ok, "ragdoll bodies are on layer 5 and collide with world (layer 1)")
	unit.velocity = Vector3.ZERO
	var finite: bool = true
	var highest: float = 0.0
	var farthest: float = 0.0
	var lowest: float = 99.0
	var fastest: float = 0.0
	var rest_ticks: int = 0
	var settled_at: int = -1
	for tick in 300:
		await tree.physics_frame
		var speed: float = 0.0
		for body: PhysicalBone3D in bodies:
			var p: Vector3 = body.global_position
			finite = finite and is_finite(p.x) and is_finite(p.y) and is_finite(p.z)
			highest = maxf(highest, p.y)
			farthest = maxf(farthest, Vector2(p.x, p.z).length())
			lowest = minf(lowest, p.y)
		speed = visual.ragdoll_max_speed()
		fastest = maxf(fastest, speed)
		rest_ticks = rest_ticks + 1 if speed < 0.15 else 0
		if rest_ticks >= 15 and settled_at < 0:
			settled_at = tick
	check(finite, "no NaN in the ragdoll")
	check(highest < 4.0, "no explosion upwards (highest %.2f m)" % highest)
	check(farthest < 12.0, "no explosion sideways (farthest %.2f m)" % farthest)
	check(lowest > -0.05, "bodies stay above the floor (lowest %.3f m)" % lowest)
	check(fastest < 20.0, "no body flies off (fastest %.1f m/s)" % fastest)
	check(settled_at >= 0 and settled_at < 300, "at rest within 5 s (settled at tick %d)" % settled_at)
	var pelvis: PhysicalBone3D = bodies[0]
	check(pelvis.bone_name == "Hips" and pelvis.global_position.y < 0.35, "pelvis lies near the ground")
	await _despawn(pair)
	return true


func test_active_ragdolls_are_capped() -> bool:
	var pairs: Array = []
	for i in 22:
		var pair: Array = _spawn(Vector3(i * 2.0, 0.0, 10.0))
		pairs.append(pair)
	await _frames(2)
	for pair: Array in pairs:
		(pair[1] as UnitVisual).start_ragdoll()
	var cap: int = (pairs[0][1] as UnitVisual).tuning.max_active_ragdolls
	check_eq(UnitVisual._active_ragdolls.size(), cap, "at most %d active ragdolls" % cap)
	await _frames(5)
	for pair: Array in pairs:
		await _despawn(pair)
	check_eq(UnitVisual._active_ragdolls.size(), 0, "registry is empty once the visuals are gone")
	return true
