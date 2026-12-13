extends TestSuite
## Phase 2, presentation side: mannequin, humanoid retarget, animation library, UnitVisual
## (AnimationTree, sockets, hit zones, blade traces, block, dodge, death), ragdoll.
## Driven by FakeUnit (tests/visual/fake_unit.gd), which ticks like the real unit: every
## `simulate_tick()` ends with `visual.advance_pose()`.

const VISUAL_SCENE: PackedScene = preload("res://game/units/visual/unit_visual.tscn")
const MANNEQUIN: PackedScene = preload("res://assets/models/characters/mannequin/mannequin.glb")
const LIBRARY_PATH := "res://assets/animations/humanoid_v1.res"

## Every state the AnimationTree must contain (docs/ASSET_PIPELINE.md §4, V1 list).
const REQUIRED_STATES: PackedStringArray = [
	"Locomotion", "Crouch", "Sprint", "JumpStart", "Fall", "Land",
	"Attack1", "Attack2", "Attack3", "HeavyCharge", "HeavyHold", "HeavyStrike",
	"Block", "ShieldBash",
	"DodgeForward", "DodgeBack", "DodgeLeft", "DodgeRight", "Stunned",
	"HitFront", "HitBack", "HitLeft", "HitRight", "Death",
]
## The states of the shared state machine (the logical states above map onto them).
const MACHINE_STATES: PackedStringArray = [
	"Locomotion", "Crouch", "Sprint", "Block", "Air", "Attack", "Dodge", "Hit", "Stunned", "Death", "ShieldBash",
]
const OPTIONAL_PROFILE_BONES: PackedStringArray = ["LeftEye", "RightEye", "Jaw"]
## Class names of the simulation branch (t3/phase2-core-*): the presentation must not redefine them.
const SIM_CLASS_NAMES: PackedStringArray = [
	"Unit", "UnitHitboxes", "Hitbox", "HitInfo", "UnitCombat", "UnitController", "UnitEquipment",
	"UnitHealth", "UnitLocomotion", "UnitSpawner", "UnitStamina", "UnitStats", "UnitCommand",
	"UnitCameraRig", "GreyboxVisual", "WeaponData", "ShieldData", "ArmorData", "DamageModel",
	"DamageResult", "DamageRules", "DummyController", "PlayerController", "ScriptedController",
	"Phase2Fixture", "DuelGreybox", "DuelHud",
]

const S := FakeUnit.CombatState
## Ticks to let a state change show up (travel + cross-fade).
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


## A fake unit with a UnitVisual bound to it, in the test world. It does not tick by itself.
func _spawn(at: Vector3 = Vector3.ZERO, yaw: float = 0.0, id: int = 1, with_stats: bool = false) -> Array:
	var unit := FakeUnit.new()
	unit.auto_tick = false
	unit.unit_id = id
	unit.look_yaw = yaw
	if with_stats:
		unit.stats = FakeStats.new()
		unit.equipment = FakeEquipment.new()
	_world.add_child(unit)
	unit.position = at
	var visual: UnitVisual = VISUAL_SCENE.instantiate()
	visual.name = "Visual"
	unit.add_child(visual)
	visual.bind_unit(unit)
	return [unit, visual]


func _despawn(pair: Array) -> void:
	(pair[0] as Node).queue_free()
	await tree.process_frame


func _ticks(unit: FakeUnit, count: int) -> void:
	for i in count:
		unit.simulate_tick()


## Ticks and physics frames together (ragdoll and areas live in the physics server).
func _run(unit: FakeUnit, count: int) -> void:
	for i in count:
		unit.simulate_tick()
		await tree.physics_frame


func _frames(count: int) -> void:
	for i in count:
		await tree.physics_frame


# ------------------------------------------------------------------ assets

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
	var clips: Array[String] = []
	for state: String in UnitAnimationTree.all_states():
		if UnitAnimationTree.clip_of(StringName(state)) != "":
			clips.append(UnitAnimationTree.clip_of(StringName(state)))
	clips.append_array(["idle", "idle_armed", "walk", "run", "sprint", "crouch_idle", "crouch_walk", "block_hold", "hands_grip"])
	for clip: String in clips:
		check(library.has_animation(clip), "library has clip %s" % clip)
		if not library.has_animation(clip):
			continue
		var animation: Animation = library.get_animation(clip)
		var broken: int = 0
		var scale_tracks: int = 0
		var finger_tracks: int = 0
		for track in animation.get_track_count():
			var path: String = str(animation.track_get_path(track))
			if not path.begins_with("%GeneralSkeleton:") or skeleton.find_bone(path.get_slice(":", 1)) < 0:
				broken += 1
			if animation.track_get_type(track) == Animation.TYPE_SCALE_3D:
				scale_tracks += 1
			if path.contains("Thumb") or path.contains("Index") or path.contains("Middle") or path.contains("Ring") or path.contains("Little"):
				finger_tracks += 1
		check_eq(broken, 0, "clip %s only animates humanoid bones" % clip)
		check(animation.length > 0.05 or clip == "hands_grip", "clip %s has a length" % clip)
		if clip != "hands_grip":
			check_eq(scale_tracks, 0, "clip %s has no scale track" % clip)
			check_eq(finger_tracks, 0, "clip %s has no finger track (the grip is set once)" % clip)
			check(animation.get_track_count() <= 40, "clip %s is lean (%d tracks)" % [clip, animation.get_track_count()])
	for looping: String in ["idle", "idle_armed", "walk", "run", "sprint", "crouch_idle", "crouch_walk", "jump_fall", "block_hold"]:
		check_eq(library.get_animation(looping).loop_mode, Animation.LOOP_LINEAR, "%s loops" % looping)
	for clip: String in library.get_animation_list():
		check_eq(library.get_animation(clip).find_track(NodePath("%GeneralSkeleton:Root"), Animation.TYPE_POSITION_3D), -1, "%s has no root motion" % clip)
	for removed: String in ["block_enter", "block_impact", "dodge_roll"]:
		check(not library.has_animation(removed), "clip %s is gone (the sim durations drive block and dodge)" % removed)
	# Attack markers: windup_end < active_end < length.
	for clip: String in ["attack_light_1", "attack_light_2", "attack_light_3", "attack_heavy"]:
		var animation: Animation = library.get_animation(clip)
		check(animation.has_marker(&"windup_end") and animation.has_marker(&"active_end"), "%s has the windup_end and active_end markers" % clip)
		if animation.has_marker(&"windup_end") and animation.has_marker(&"active_end"):
			var windup: float = animation.get_marker_time(&"windup_end")
			var active: float = animation.get_marker_time(&"active_end")
			check(windup > 0.05 and active > windup and active < animation.length - 0.05, "%s markers are ordered (%.3f, %.3f, %.3f)" % [clip, windup, active, animation.length])
	model.free()
	return true


func test_tuning_and_profiles_load() -> bool:
	var tuning := load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning
	check(tuning != null, "unit_visual_tuning.tres loads")
	if tuning != null:
		check(tuning.hit_zones.size() >= 7 and tuning.hit_zones.size() <= 9, "a handful of hit zones (%d)" % tuning.hit_zones.size())
		var zones: Dictionary = {}
		for data: HitZoneData in tuning.hit_zones:
			zones[data.zone] = true
		check_eq(zones.size(), 4, "hit zones carry the four zones")
		check(tuning.max_active_ragdolls == 20, "20 active ragdolls at most (TECH §2.2)")
		check(tuning.ragdoll_impulse > 0.0 and tuning.ragdoll_min_horizontal > 0.0, "ragdoll push is tuned")
		check(tuning.eye_max_offset > 0.0 and tuning.eye_max_offset <= 0.30, "the eye point stays within 0.30 m of the capsule axis")
		check(tuning.hit_zone_alert_margin > 0.0 and tuning.hit_zone_arm_reach > 0.0, "the zone wake-up radius comes from the weapon reach")
	var gear := load("res://game/data/visual/dropped_gear.tres") as DroppedGearProfile
	check(gear != null and gear.max_pieces > 0 and gear.sword_mass > 0.0, "dropped_gear.tres loads")
	var profile := load("res://game/data/visual/ragdoll_humanoid.tres") as RagdollProfile
	check(profile != null and profile.bodies.size() == 14, "ragdoll profile has 14 bodies")
	if profile != null:
		check(profile.total_mass() > 60.0 and profile.total_mass() < 100.0, "ragdoll mass is human (%.0f kg)" % profile.total_mass())
	return true


func test_class_names_do_not_collide_with_the_simulation() -> bool:
	var mine: Dictionary = {}
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		var path: String = entry["path"]
		if path.begins_with("res://game/units/visual/") or path.begins_with("res://game/data/visual/") or path.begins_with("res://tests/visual/"):
			mine[String(entry["class"])] = path
	check(mine.has("UnitVisual") and mine.has("HumanoidHitZones"), "the presentation classes are registered")
	for reserved: String in SIM_CLASS_NAMES:
		check(not mine.has(reserved), "the presentation does not define class %s (it belongs to the simulation)" % reserved)
	check(not mine.has("UnitHitboxes"), "no UnitHitboxes in the presentation (renamed HumanoidHitZones)")
	return true


# ------------------------------------------------------------------ contract

func test_fake_unit_follows_the_contract() -> bool:
	var unit := FakeUnit.new()
	for property: String in ["unit_id", "player_id", "army_id", "velocity", "is_crouching", "is_sprinting", "look_yaw", "look_pitch",
			"combat_state", "attack_kind", "combo_index", "state_progress", "dodge_direction", "health", "stamina", "auto_tick"]:
		check(property in unit, "fake unit has property %s" % property)
	check(unit.has_method("is_on_floor") and unit.has_method("simulate_tick"), "fake unit has is_on_floor() and simulate_tick()")
	for signal_name: String in ["combat_state_changed", "attack_started", "attack_upgraded", "hit_landed", "hit_received", "blocked", "jumped",
			"landed", "footstep", "health_changed", "stamina_changed", "exhausted", "died"]:
		check(unit.has_signal(signal_name), "fake unit has signal %s" % signal_name)
	check_eq(FakeUnit.CombatState.keys(), ["IDLE", "WINDUP", "ACTIVE", "RECOVERY", "BLOCKING", "BLOCK_IMPACT", "DODGING", "STAGGERED", "DEAD"], "CombatState order of the contract")
	check_eq(UnitVisual.CombatState.keys(), FakeUnit.CombatState.keys(), "UnitVisual reads the same enum order")
	unit.free()
	var visual: UnitVisual = VISUAL_SCENE.instantiate()
	for method: String in ["bind_unit", "advance_pose", "set_first_person", "reset_visual", "get_socket", "weapon_trace_points", "hitbox_bones", "start_ragdoll"]:
		check(visual.has_method(method), "UnitVisual has %s() (contract §5.1)" % method)
	visual.free()
	return true


func test_sockets_exist_and_are_placed_by_advance_pose() -> bool:
	var pair: Array = _spawn(Vector3(3, 0, 2), PI * 0.5)
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	_ticks(unit, SETTLE)
	for socket_name: StringName in [&"weapon_r", &"shield_l", &"head", &"weapon_guard", &"weapon_tip"]:
		check(visual.get_socket(socket_name) != null, "socket %s exists" % socket_name)
	check(visual.get_socket(&"nonexistent") == null, "unknown socket is null")
	var skeleton: Skeleton3D = visual.get_skeleton()
	check_eq(visual.get_socket(&"weapon_r").get_parent(), skeleton, "sockets hang on the skeleton")
	# Sockets follow the bones as soon as advance_pose() returns (no frame of delay).
	unit.set_combat_state(S.WINDUP, FakeUnit.AttackKind.LIGHT, 0)
	unit.state_progress = 0.6
	unit.simulate_tick()
	var hand: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightHand")).origin
	check(visual.get_socket(&"weapon_r").global_position.distance_to(hand) < 0.2, "weapon_r is at the right hand right after the tick (%.3f m)" % visual.get_socket(&"weapon_r").global_position.distance_to(hand))
	var neck: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Neck")).origin
	var eye: Vector3 = visual.get_socket(&"head").global_position
	check(eye.y > 1.3 and eye.y < 1.8, "eyes at a human height (%.2f m)" % eye.y)
	check(eye.distance_to(neck) < 0.3, "the eye socket is just above the Neck bone")
	var points: Array[Node3D] = visual.weapon_trace_points()
	check_eq(points.size(), 2, "two trace points (guard, tip)")
	if points.size() == 2:
		var blade: float = points[0].global_position.distance_to(points[1].global_position)
		check(absf(blade - 0.9) < 0.01, "default blade is 0.9 m between guard and tip (%.3f)" % blade)
		var hand_to_tip: float = visual.get_socket(&"weapon_r").global_position.distance_to(points[1].global_position)
		check(absf(hand_to_tip - 1.1) < 0.01, "tip at 1.10 m from the socket origin (WeaponData 0.2 + 0.9: %.3f)" % hand_to_tip)
	await _despawn(pair)
	return true


func test_blade_geometry_comes_from_the_weapon_data() -> bool:
	var pair: Array = _spawn(Vector3.ZERO, 0.0, 1, true)
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	# The default weapon of FakeEquipment is the arming sword (0.2 + 0.9).
	_ticks(unit, 2)
	var points: Array[Node3D] = visual.weapon_trace_points()
	var origin: Vector3 = visual.get_socket(&"weapon_r").global_position
	check(absf(points[0].global_position.distance_to(origin) - 0.2) < 0.01, "guard at grip_length from the socket origin")
	check(absf(points[1].global_position.distance_to(origin) - 1.1) < 0.01, "tip at grip_length + blade_length")
	await _despawn(pair)
	# A longer weapon: the trace points follow it.
	var long_pair: Array = []
	var long_unit := FakeUnit.new()
	long_unit.auto_tick = false
	long_unit.stats = FakeStats.new()
	long_unit.equipment = FakeEquipment.new()
	(long_unit.equipment.weapon as FakeEquipment.Weapon).grip_length = 0.3
	(long_unit.equipment.weapon as FakeEquipment.Weapon).blade_length = 1.2
	_world.add_child(long_unit)
	var long_visual: UnitVisual = VISUAL_SCENE.instantiate()
	long_visual.name = "Visual"
	long_unit.add_child(long_visual)
	long_visual.bind_unit(long_unit)
	long_pair = [long_unit, long_visual]
	long_unit.simulate_tick()
	var long_origin: Vector3 = long_visual.get_socket(&"weapon_r").global_position
	check(absf(long_visual.weapon_trace_points()[1].global_position.distance_to(long_origin) - 1.5) < 0.01, "a 0.3 + 1.2 m weapon puts the tip at 1.5 m")
	await _despawn(long_pair)
	return true


func test_orientation_matches_the_unit() -> bool:
	# Unit yaw 0 looks along -Z; its right hand (sword) is on its right, +X.
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	_ticks(unit, SETTLE)
	var right_hand: Vector3 = visual.get_socket(&"weapon_r").global_position
	var left_hand: Vector3 = visual.get_socket(&"shield_l").global_position
	check(right_hand.x > left_hand.x + 0.2, "the sword hand is on the unit's right (x %.2f vs %.2f)" % [right_hand.x, left_hand.x])
	var knee: Vector3 = visual.get_skeleton().global_transform * visual.get_skeleton().get_bone_global_pose(visual.get_skeleton().find_bone("RightLowerLeg")).origin
	var foot: Vector3 = visual.get_skeleton().global_transform * visual.get_skeleton().get_bone_global_pose(visual.get_skeleton().find_bone("RightFoot")).origin
	check(foot.z < knee.z + 0.3, "the feet do not point behind the unit")
	# Turn the unit by 90 degrees (the unit rotates itself): the sword hand follows to its right.
	unit.look_yaw = PI * 0.5
	_ticks(unit, SETTLE)
	var turned: Vector3 = visual.get_socket(&"weapon_r").global_position - unit.global_position
	check(turned.z < -0.2, "after a quarter turn left the sword hand is at -Z (z %.2f)" % turned.z)
	await _despawn(pair)
	return true


func test_hit_zones_are_hitboxes_on_layer_4_and_gated() -> bool:
	var pair: Array = _spawn(Vector3.ZERO, 0.0, 1)
	var other: Array = _spawn(Vector3(0, 0, -2.0), PI, 2)
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	var rival: FakeUnit = other[0]
	var zones: Dictionary = visual.hitbox_bones()
	var seen: Dictionary = {}
	for bone: String in zones:
		seen[zones[bone]] = true
		check(visual.get_skeleton().find_bone(bone) >= 0, "hitbox bone %s exists" % bone)
	check_eq(seen.size(), 4, "the four zones are covered")
	check_eq(zones["Head"], 0, "Head -> HEAD (0)")
	check_eq(zones["Chest"], 1, "Chest -> TORSO (1)")
	check_eq(zones["LeftUpperArm"], 2, "LeftUpperArm -> ARMS (2)")
	check_eq(zones["RightUpperLeg"], 3, "RightUpperLeg -> LEGS (3)")
	var areas: Array[Node3D] = visual.create_hitboxes()
	check(areas.size() >= 7 and areas.size() <= 9, "a handful of shapes (%d)" % areas.size())
	var kinds: Dictionary = {}
	for area: Node3D in areas:
		kinds[area.get_script().get_global_name()] = true
		check("zone" in area and "unit" in area and area.has_method("set_active"), "%s has the Hitbox members (zone, unit, set_active)" % area.name)
		check_eq((area as Area3D).collision_mask, 0, "hit zone masks nothing")
		check(area.get_parent() == visual.get_skeleton(), "hit zones ride on the skeleton")
	check_eq(visual.create_hitboxes().size(), areas.size(), "create_hitboxes is idempotent")
	# Gating: no one close is swinging -> every zone is off.
	_ticks(unit, 3)
	_ticks(rival, 3)
	for area: Node3D in areas:
		check_eq((area as Area3D).collision_layer, 0, "zone %s is off while nobody threatens" % area.name)
	# The rival winds up: the zones of the neighbour come on (layer 4 = value 8).
	rival.set_combat_state(S.WINDUP, FakeUnit.AttackKind.LIGHT, 0)
	_ticks(rival, 2)
	_ticks(unit, 2)
	for area: Node3D in areas:
		check_eq((area as Area3D).collision_layer, 8, "zone %s is on layer 4 while a swing is near" % area.name)
	# The rival's own zones stay off (nobody threatens it).
	for area: Node3D in (other[1] as UnitVisual).hit_zones().nodes:
		check_eq((area as Area3D).collision_layer, 0, "the attacker's zones stay off")
	# The swing ends and the hold runs out: off again.
	rival.set_combat_state(S.IDLE)
	_ticks(rival, 2)
	_ticks(unit, visual.tuning.hit_zone_hold_ticks + 4)
	for area: Node3D in areas:
		check_eq((area as Area3D).collision_layer, 0, "zone %s is off again once the swing is over" % area.name)
	# Far away: a swing 30 m away does not wake the zones.
	rival.position = Vector3(0, 0, -30.0)
	rival.set_combat_state(S.WINDUP, FakeUnit.AttackKind.LIGHT, 0)
	_ticks(rival, 2)
	_ticks(unit, 2)
	for area: Node3D in areas:
		check_eq((area as Area3D).collision_layer, 0, "a distant swing leaves zone %s off" % area.name)
	await _despawn(pair)
	await _despawn(other)
	return true


func test_animation_tree_is_manual_and_contains_every_state() -> bool:
	var pair: Array = _spawn()
	var visual: UnitVisual = pair[1]
	var animation_tree: AnimationTree = visual.get_animation_tree()
	check_eq(animation_tree.callback_mode_process, AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL, "AnimationTree is advanced by advance_pose()")
	check(animation_tree.active, "AnimationTree is active")
	check_eq(visual.get_skeleton().modifier_callback_mode_process, Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL, "skeleton modifiers are advanced by hand")
	var machine := animation_tree.tree_root as AnimationNodeStateMachine
	check(machine != null, "tree root is a state machine")
	for state: String in MACHINE_STATES:
		check(machine.has_node(state), "machine state %s exists" % state)
	check_eq(machine.get_transition_count(), 11 * 10 + 1, "11 states, 110 edges (a full mesh of 24 states doubled the tick)")
	for state: String in REQUIRED_STATES:
		check(UnitAnimationTree.LOGICAL.has(state), "logical state %s maps onto the machine" % state)
		check(machine.has_node(UnitAnimationTree.machine_state(StringName(state))), "logical state %s has its machine state" % state)
	for removed: String in ["BlockEnter", "BlockHold", "BlockImpact"]:
		check(not machine.has_node(removed), "state %s is gone (Block follows state_progress)" % removed)
	var space := (machine.get_node("Locomotion") as AnimationNodeBlendTree).get_node("Space") as AnimationNodeBlendSpace2D
	check_eq(space.get_blend_point_count(), 17, "locomotion blend space: rest + 8 walk + 8 run")
	var directions: Dictionary = {}
	for point in space.get_blend_point_count():
		var position: Vector2 = space.get_blend_point_position(point)
		if position.length() > 0.1:
			directions[snappedf(rad_to_deg(position.angle()), 1.0)] = true
	check_eq(directions.size(), 8, "8 distinct directions in the blend space")
	await _despawn(pair)
	return true


func test_blend_space_rings_come_from_the_unit_stats() -> bool:
	var default_pair: Array = _spawn()
	var default_space := ((default_pair[1] as UnitVisual).get_animation_tree().tree_root as AnimationNodeStateMachine).get_node("Locomotion") as AnimationNodeBlendTree
	var ring_default: float = 0.0
	for point in (default_space.get_node("Space") as AnimationNodeBlendSpace2D).get_blend_point_count():
		ring_default = maxf(ring_default, (default_space.get_node("Space") as AnimationNodeBlendSpace2D).get_blend_point_position(point).length())
	check(absf(ring_default - (default_pair[1] as UnitVisual).tuning.run_ring_speed) < 0.01, "without stats the run ring is the tuning default (%.2f)" % ring_default)
	await _despawn(default_pair)
	var pair: Array = _spawn(Vector3.ZERO, 0.0, 1, true)
	var visual: UnitVisual = pair[1]
	var machine := visual.get_animation_tree().tree_root as AnimationNodeStateMachine
	var space := (machine.get_node("Locomotion") as AnimationNodeBlendTree).get_node("Space") as AnimationNodeBlendSpace2D
	var rings: Array[float] = []
	for point in space.get_blend_point_count():
		var length: float = snappedf(space.get_blend_point_position(point).length(), 0.01)
		if length > 0.1 and not rings.has(length):
			rings.append(length)
	rings.sort()
	check_eq(rings, [2.0, 5.0], "rings are the walk and run speeds of the unit (2.0, 5.0)")
	var crouch := (machine.get_node("Crouch") as AnimationNodeBlendTree).get_node("Space") as AnimationNodeBlendSpace1D
	check(absf(crouch.max_space - 1.2) < 0.01, "crouch space ends at the crouch speed (1.2)")
	await _despawn(pair)
	return true


# ------------------------------------------------------------------ combat states and poses

func test_combat_states_lead_to_the_expected_animation() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	_ticks(unit, 2)
	check_eq(visual.current_state(), &"Locomotion", "idle unit -> Locomotion")
	for combo in 3:
		for phase: int in [S.WINDUP, S.ACTIVE, S.RECOVERY]:
			unit.set_combat_state(phase, FakeUnit.AttackKind.LIGHT, combo)
			unit.state_progress = 0.5
			_ticks(unit, SETTLE)
			check_eq(visual.current_state(), StringName("Attack%d" % (combo + 1)), "light %d phase %d -> Attack%d" % [combo, phase, combo + 1])
	unit.set_combat_state(S.WINDUP, FakeUnit.AttackKind.HEAVY)
	unit.state_progress = 0.5
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"HeavyCharge", "heavy windup -> HeavyCharge")
	unit.state_progress = 1.0
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"HeavyHold", "heavy charged -> HeavyHold")
	unit.set_combat_state(S.ACTIVE, FakeUnit.AttackKind.HEAVY)
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"HeavyStrike", "heavy active -> HeavyStrike")
	unit.set_combat_state(S.RECOVERY, FakeUnit.AttackKind.HEAVY)
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"HeavyStrike", "heavy recovery -> HeavyStrike")
	unit.set_combat_state(S.BLOCKING)
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Block", "blocking -> Block")
	unit.set_combat_state(S.BLOCK_IMPACT)
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Block", "block impact stays on Block (the shield shakes)")
	# Dodges: contract directions have forward = +y (x right); no direction means backwards.
	for case: Array in [[Vector2(0, 1), &"DodgeForward"], [Vector2(0, -1), &"DodgeBack"], [Vector2(-1, 0), &"DodgeLeft"], [Vector2(1, 0), &"DodgeRight"], [Vector2.ZERO, &"DodgeBack"]]:
		unit.set_combat_state(S.DODGING, FakeUnit.AttackKind.LIGHT, 0, case[0])
		_ticks(unit, SETTLE)
		check_eq(visual.current_state(), case[1], "dodge %s -> %s" % [case[0], case[1]])
	unit.set_combat_state(S.STAGGERED)
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Stunned", "staggered -> Stunned")
	unit.set_combat_state(S.IDLE)
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Locomotion", "back to idle -> Locomotion")
	await _despawn(pair)
	return true


func test_locomotion_air_and_reactions() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	_ticks(unit, 2)
	unit.velocity = Vector3(0, 0, -5.8)
	unit.is_sprinting = true
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Sprint", "fast movement -> Sprint")
	unit.is_sprinting = false
	unit.velocity = Vector3(1.5, 0, 0)
	unit.is_crouching = true
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Crouch", "crouched -> Crouch")
	unit.is_crouching = false
	unit.velocity = Vector3.ZERO
	unit.airborne = true
	unit.jumped.emit()
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"JumpStart", "jump -> JumpStart")
	_ticks(unit, int(visual.tuning.jump_start_time * 60.0) + 6)
	check_eq(visual.current_state(), &"Fall", "airborne a while -> Fall")
	unit.airborne = false
	unit.landed.emit(3.0)
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Land", "landed -> Land")
	_ticks(unit, int(visual.tuning.land_min_time * 60.0) + 6)
	check_eq(visual.current_state(), &"Locomotion", "landing over -> Locomotion")
	# Hit reactions by the side the blow comes from (unit looks along -Z at yaw 0).
	for case: Array in [[Vector3(0, 0, 1), &"HitFront"], [Vector3(0, 0, -1), &"HitBack"], [Vector3(-1, 0, 0), &"HitRight"], [Vector3(1, 0, 0), &"HitLeft"]]:
		unit.hit_received.emit(FakeHitInfo.make(case[0]))
		_ticks(unit, SETTLE)
		check_eq(visual.current_state(), case[1], "blow along %s -> %s" % [case[0], case[1]])
		_ticks(unit, int(visual.tuning.hit_reaction_time * 60.0) + 6)
	check_eq(visual.current_state(), &"Locomotion", "reaction over -> Locomotion")
	# A blocked hit arrives as hit_received too (info.blocked): no flinch.
	unit.hit_received.emit(FakeHitInfo.make(Vector3(0, 0, 1), true))
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Locomotion", "a blocked hit does not flinch")
	# A second hit during a reaction restarts the clip.
	unit.hit_received.emit(FakeHitInfo.make(Vector3(0, 0, 1)))
	_ticks(unit, 12)
	var playback := visual.get_animation_tree().get("parameters/playback") as AnimationNodeStateMachinePlayback
	var before: float = playback.get_current_play_position()
	check(before > 0.1, "the reaction is playing (%.3f s)" % before)
	unit.hit_received.emit(FakeHitInfo.make(Vector3(0, 0, 1)))
	_ticks(unit, 2)
	check(playback.get_current_play_position() < before - 0.05, "a second hit restarts the reaction clip (%.3f -> %.3f)" % [before, playback.get_current_play_position()])
	_ticks(unit, 40)
	# A blow during an attack does not interrupt the swing.
	unit.set_combat_state(S.ACTIVE)
	unit.hit_received.emit(FakeHitInfo.make(Vector3(0, 0, 1)))
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Attack1", "hit during an attack keeps the attack")
	await _despawn(pair)
	return true


func test_attack_clip_time_follows_state_progress_and_markers() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	var library := load(LIBRARY_PATH) as AnimationLibrary
	var clip: Animation = library.get_animation("attack_light_1")
	var windup_end: float = clip.get_marker_time(&"windup_end")
	var active_end: float = clip.get_marker_time(&"active_end")
	var playback := visual.get_animation_tree().get("parameters/playback") as AnimationNodeStateMachinePlayback
	unit.set_combat_state(S.WINDUP, FakeUnit.AttackKind.LIGHT, 0)
	var previous: float = -1.0
	for progress: float in [0.25, 0.5, 0.75, 1.0]:
		unit.state_progress = progress
		_ticks(unit, SETTLE)
		var position: float = playback.get_current_play_position()
		check(absf(position - windup_end * progress) < 0.04, "windup progress %.2f plays clip time %.3f (got %.3f)" % [progress, windup_end * progress, position])
		check(position > previous, "clip time advances with progress")
		previous = position
	unit.set_combat_state(S.ACTIVE, FakeUnit.AttackKind.LIGHT, 0)
	unit.state_progress = 1.0
	_ticks(unit, SETTLE)
	check(absf(playback.get_current_play_position() - active_end) < 0.04, "end of ACTIVE plays the active_end marker (%.3f vs %.3f)" % [playback.get_current_play_position(), active_end])
	unit.set_combat_state(S.RECOVERY, FakeUnit.AttackKind.LIGHT, 0)
	unit.state_progress = 0.5
	_ticks(unit, SETTLE)
	var expected: float = lerpf(active_end, clip.length, 0.5)
	check(absf(playback.get_current_play_position() - expected) < 0.05, "recovery progress 0.5 plays clip time %.3f (got %.3f)" % [expected, playback.get_current_play_position()])
	await _despawn(pair)
	return true


func test_blade_is_in_front_during_every_active_phase() -> bool:
	var pair: Array = _spawn(Vector3(0, 0, 0))
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	for attack: Array in [["light 1", FakeUnit.AttackKind.LIGHT, 0], ["light 2", FakeUnit.AttackKind.LIGHT, 1], ["light 3", FakeUnit.AttackKind.LIGHT, 2], ["heavy", FakeUnit.AttackKind.HEAVY, 0]]:
		unit.set_combat_state(S.WINDUP, attack[1], attack[2])
		unit.state_progress = 1.0
		_ticks(unit, SETTLE)
		unit.set_combat_state(S.ACTIVE, attack[1], attack[2])
		var deepest: float = 0.0
		var widest: float = 0.0
		for step in 6:
			unit.state_progress = float(step + 1) / 6.0
			unit.simulate_tick()
			var tip: Vector3 = visual.weapon_trace_points()[1].global_position
			deepest = maxf(deepest, -tip.z)
			widest = maxf(widest, absf(tip.x))
			if step == 3:
				check(-tip.z > 0.3, "%s: mid-swing the tip is in front of the unit (%.2f m ahead)" % [attack[0], -tip.z])
				check(tip.y > 0.1 and tip.y < 2.2, "%s: mid-swing the tip is at a sensible height (%.2f m)" % [attack[0], tip.y])
		check(deepest > 0.7, "%s: the blade reaches out in front during the swing (%.2f m)" % [attack[0], deepest])
		unit.set_combat_state(S.IDLE)
		_ticks(unit, 30)
	await _despawn(pair)
	return true


func test_blade_samples_lie_between_the_ticks() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	unit.set_combat_state(S.WINDUP, FakeUnit.AttackKind.LIGHT, 0)
	unit.state_progress = 1.0
	_ticks(unit, SETTLE)
	unit.simulate_tick()
	check(visual.weapon_blade_samples(3).is_empty(), "no samples outside ACTIVE")
	unit.set_combat_state(S.ACTIVE, FakeUnit.AttackKind.LIGHT, 0)
	unit.state_progress = 1.0 / 6.0
	unit.simulate_tick()
	var before_guard: Vector3 = visual.weapon_trace_points()[0].global_position
	var before_tip: Vector3 = visual.weapon_trace_points()[1].global_position
	unit.state_progress = 3.0 / 6.0
	unit.simulate_tick()
	var after_tip: Vector3 = visual.weapon_trace_points()[1].global_position
	var travelled: float = before_tip.distance_to(after_tip)
	check(travelled > 0.2, "the tip moves between two ticks (%.2f m)" % travelled)
	for count: int in [1, 3, 7]:
		var samples: PackedVector3Array = visual.weapon_blade_samples(count)
		check_eq(samples.size(), count * 2, "%d blades = %d points (guard and tip each)" % [count, count * 2])
		var last: Vector3 = before_tip
		var monotonic: bool = true
		var bounded: bool = true
		for i: int in count:
			var guard: Vector3 = samples[i * 2]
			var tip: Vector3 = samples[i * 2 + 1]
			check(absf(guard.distance_to(tip) - 0.9) < 0.02, "sample %d/%d: the blade is 0.9 m long (%.3f)" % [i + 1, count, guard.distance_to(tip)])
			monotonic = monotonic and last.distance_to(tip) < travelled
			bounded = bounded and tip.distance_to(before_tip) < travelled * 1.2 and tip.distance_to(after_tip) < travelled * 1.2
			last = tip
		check(monotonic and bounded, "%d samples lie on the way between the two tick poses" % count)
		check(visual.weapon_trace_points()[1].global_position.distance_to(after_tip) < 0.001, "asking for %d samples does not disturb the pose of the tick" % count)
	check(before_guard.distance_to(visual.weapon_trace_points()[0].global_position) > 0.1, "the guard moved too")
	await _despawn(pair)
	return true


func test_blade_samples_follow_the_unit_when_it_moves() -> bool:
	# The unit itself moves during the tick: the samples must interpolate its transform too, not only
	# the blade, or a lunging unit sweeps its blade through the wrong place.
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	unit.set_combat_state(S.WINDUP, FakeUnit.AttackKind.LIGHT, 0)
	unit.state_progress = 1.0
	_ticks(unit, SETTLE)
	unit.set_combat_state(S.ACTIVE, FakeUnit.AttackKind.LIGHT, 0)
	unit.state_progress = 1.0 / 6.0
	unit.simulate_tick()
	unit.state_progress = 1.0 / 6.0 + 0.01 # the pose almost stays, the unit moves
	unit.position += Vector3(0.0, 0.0, -0.6)
	unit.simulate_tick()
	var samples: PackedVector3Array = visual.weapon_blade_samples(3)
	var tip_end: Vector3 = visual.weapon_trace_points()[1].global_position
	check_eq(samples.size(), 6, "three blades")
	if samples.size() == 6:
		var first_step: float = samples[1].distance_to(tip_end)
		var second_step: float = samples[3].distance_to(tip_end)
		var third_step: float = samples[5].distance_to(tip_end)
		check(first_step > second_step and second_step > third_step and third_step > 0.05, "the samples walk from the previous place of the unit to the current one (%.2f, %.2f, %.2f)" % [first_step, second_step, third_step])
	await _despawn(pair)
	return true


func test_every_attack_hits_a_mannequin_one_to_one_and_a_half_metres_away() -> bool:
	var total: int = 0
	var hits: int = 0
	var plain_hits: int = 0
	for attack: Array in [["light 1", 0, 0], ["light 2", 0, 1], ["light 3", 0, 2], ["heavy", 1, 0]]:
		for distance: float in [1.0, 1.25, 1.5]:
			var pair: Array = _spawn(Vector3.ZERO, 0.0, 1)
			var target: Array = _spawn(Vector3(0, 0, -distance), PI, 2)
			var unit: FakeUnit = pair[0]
			var rival: FakeUnit = target[0]
			unit.simulate_tick()
			rival.simulate_tick()
			unit.set_combat_state(S.WINDUP, attack[1], attack[2])
			unit.simulate_tick()
			rival.simulate_tick() # the target sees the swing and puts its zones up
			await _frames(2)
			var tick_target := func(_tick: int, _state: int) -> void: rival.simulate_tick()
			for use_samples: bool in [false, true]:
				var trace := BladeTrace.new(unit, pair[1])
				trace.use_samples = use_samples
				var zone: int = trace.swing(attack[1], attack[2], tick_target)
				if use_samples:
					total += 1
					hits += 1 if zone >= 0 else 0
					check(zone >= 0, "%s hits the mannequin at %.2f m with intermediate samples" % [attack[0], distance])
				else:
					plain_hits += 1 if zone >= 0 else 0
				if not use_samples:
					unit.set_combat_state(S.IDLE)
					unit.simulate_tick()
					await _frames(1)
			await _despawn(pair)
			await _despawn(target)
	check(plain_hits >= 10, "without samples at least 10 of 12 blows land (%d)" % plain_hits)
	print("  blade hits 1.0-1.5 m: %d/%d with samples, %d/%d without" % [hits, total, plain_hits, total])
	return true


# ------------------------------------------------------------------ block, dodge, stun

func test_shield_is_raised_while_blocking_and_shakes_on_impact() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	_ticks(unit, SETTLE * 3)
	var rest: Vector3 = visual.get_socket(&"shield_l").global_position
	var rest_hand: Vector3 = visual.get_socket(&"weapon_r").global_position
	unit.set_combat_state(S.BLOCKING)
	var raised: Array[float] = []
	for tick in 6:
		unit.state_progress = float(tick + 1) / 6.0
		unit.simulate_tick()
		raised.append(-visual.get_socket(&"shield_l").global_position.z)
	_ticks(unit, 6)
	var hold: Vector3 = visual.get_socket(&"shield_l").global_position
	check(hold.distance_to(rest) > 0.15, "the shield moves when the guard goes up (%.2f m)" % hold.distance_to(rest))
	check(raised[5] > raised[0] + 0.02, "the shield keeps rising over the raise ticks (%.3f -> %.3f)" % [raised[0], raised[5]])
	check(-hold.z > 0.15, "the raised shield is in front of the unit (%.2f m ahead)" % -hold.z)
	check(hold.y > 0.9 and hold.y < 1.8, "the raised shield is at chest height (%.2f m)" % hold.y)
	check(visual.get_socket(&"weapon_r").global_position.distance_to(rest_hand) < 0.8, "the sword arm does not fly off while blocking")
	var param: float = visual.get_animation_tree().get("parameters/Block/Raise/blend_amount")
	check(absf(param - 1.0) < 0.01, "the raise blend is fully up once raised (%.2f)" % param)
	# Impact: the shield jerks, then settles back where the guard is.
	unit.set_combat_state(S.BLOCK_IMPACT)
	unit.state_progress = 1.0 / 8.0
	unit.simulate_tick()
	var shaken: Vector3 = visual.get_socket(&"shield_l").global_position
	check(shaken.distance_to(hold) > 0.03, "the shield jerks on impact (%.3f m)" % shaken.distance_to(hold))
	check(unit.get_node("Visual/Pivot").position.length() > 0.005, "the body recoils on impact")
	var before_state: StringName = visual.current_state()
	unit.state_progress = 1.0
	_ticks(unit, 1)
	var settled: Vector3 = visual.get_socket(&"shield_l").global_position
	check(settled.distance_to(hold) < 0.02, "the shield is back at the end of the impact (%.3f m)" % settled.distance_to(hold))
	check_eq(visual.current_state(), before_state, "the pose stays on Block during the impact")
	# Back to blocking, then down.
	unit.set_combat_state(S.BLOCKING)
	unit.state_progress = 1.0
	_ticks(unit, 3)
	unit.set_combat_state(S.IDLE)
	_ticks(unit, 30)
	check(visual.get_socket(&"shield_l").global_position.distance_to(rest) < 0.12, "the shield goes back down with the guard")
	await _despawn(pair)
	return true


func test_dodge_and_stun_follow_state_progress() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	var library := load(LIBRARY_PATH) as AnimationLibrary
	var playback := visual.get_animation_tree().get("parameters/playback") as AnimationNodeStateMachinePlayback
	for case: Array in [[Vector2(0, 1), "dodge_fwd"], [Vector2(0, -1), "dodge_back"], [Vector2(1, 0), "dodge_side"]]:
		unit.set_combat_state(S.DODGING, FakeUnit.AttackKind.LIGHT, 0, case[0])
		var length: float = library.get_animation(case[1]).length
		var previous: float = -1.0
		for progress: float in [0.25, 0.5, 0.75, 1.0]:
			unit.state_progress = progress
			_ticks(unit, SETTLE)
			var position: float = playback.get_current_play_position()
			check(absf(position - length * minf(progress, 0.99)) < 0.04, "dodge %s at progress %.2f plays %.3f s (got %.3f)" % [case[0], progress, length * progress, position])
			check(position > previous, "dodge clip advances with the tick count")
			previous = position
		unit.set_combat_state(S.IDLE)
		_ticks(unit, 20)
	# Sideways dodge turns the pelvis towards the step, forward dodge does not.
	unit.set_combat_state(S.DODGING, FakeUnit.AttackKind.LIGHT, 0, Vector2(1, 0))
	unit.state_progress = 0.5
	_ticks(unit, 20)
	check(absf(visual._twist_value) > 0.5, "a side dodge twists the pelvis (%.2f rad)" % visual._twist_value)
	check(absf(visual.get_node("Pivot").rotation.z) > 0.05, "a side dodge leans the body (%.2f rad)" % visual.get_node("Pivot").rotation.z)
	unit.set_combat_state(S.IDLE)
	_ticks(unit, 40)
	check(absf(visual._twist_value) < 0.05 and visual.get_node("Pivot").rotation.length() < 0.02, "twist and lean are gone after the dodge")
	# Stunned: clip time follows the stagger duration.
	var stun_length: float = library.get_animation("stunned").length
	unit.set_combat_state(S.STAGGERED)
	unit.state_progress = 0.5
	_ticks(unit, SETTLE)
	check(absf(playback.get_current_play_position() - stun_length * 0.5) < 0.05, "stun at progress 0.5 plays %.3f s (got %.3f)" % [stun_length * 0.5, playback.get_current_play_position()])
	await _despawn(pair)
	return true


# ------------------------------------------------------------------ LOD, first person

func test_animation_lod_staggers_and_freezes() -> bool:
	var pair: Array = _spawn(Vector3.ZERO, 0.0, 3)
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	var animation_tree: AnimationTree = visual.get_animation_tree()
	_ticks(unit, 2)
	visual.set_animation_lod(1)
	unit.set_combat_state(S.STAGGERED)
	unit.state_progress = 0.5
	_ticks(unit, 12)
	check_eq(visual.current_state(), &"Stunned", "LOD 1 still follows the unit")
	# LOD 1 is evaluated one tick in `lod_manual_interval_ticks`, staggered by unit id.
	var interval: int = visual.tuning.lod_manual_interval_ticks
	var evaluated: int = 0
	for tick in interval * 4:
		var before: float = visual.get_skeleton().get_bone_pose_rotation(visual.get_skeleton().find_bone("RightUpperArm")).x
		unit.state_progress = fmod(unit.state_progress + 0.07, 1.0)
		unit.simulate_tick()
		var after: float = visual.get_skeleton().get_bone_pose_rotation(visual.get_skeleton().find_bone("RightUpperArm")).x
		if absf(after - before) > 0.00001:
			evaluated += 1
	check(evaluated <= 5 and evaluated >= 2, "LOD 1 moves the pose about one tick in %d (%d of %d)" % [interval, evaluated, interval * 4])
	visual.set_animation_lod(2)
	check(not animation_tree.active, "LOD 2 freezes the pose")
	visual.set_animation_lod(0)
	check(animation_tree.active, "LOD 0 reactivates the tree")
	await _despawn(pair)
	return true


func test_first_person_hides_only_the_head() -> bool:
	var pair: Array = _spawn()
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	var skeleton: Skeleton3D = visual.get_skeleton()
	_ticks(unit, SETTLE)
	var eye_before: Vector3 = visual.get_socket(&"head").global_position
	visual.set_first_person(true)
	_ticks(unit, SETTLE)
	var head: int = skeleton.find_bone("Head")
	check(skeleton.get_bone_pose_scale(head).x < 0.01, "the head is scaled away in first person")
	check(skeleton.get_bone_pose_scale(skeleton.find_bone("RightUpperArm")).x > 0.99, "the arms keep their size")
	var meshes: Array[Node] = skeleton.find_children("*", "MeshInstance3D", false, false)
	var all_visible: bool = true
	for mesh: Node in meshes:
		all_visible = all_visible and (mesh as MeshInstance3D).visible
	check(all_visible and not meshes.is_empty(), "the body mesh is still drawn (arms and torso stay in view)")
	check((visual.get_socket(&"weapon_r").get_child(0) as Node3D).visible, "the weapon stays visible")
	check((visual.get_socket(&"shield_l").get_child(0) as Node3D).visible, "the shield stays visible")
	check(visual.get_socket(&"head").global_position.distance_to(eye_before) < 0.02, "the eye socket does not move when the head is hidden")
	check(visual.get_socket(&"head").global_position.y > 1.3, "the eyes stay at head height")
	visual.set_first_person(false)
	_ticks(unit, 2)
	check(skeleton.get_bone_pose_scale(head).x > 0.99, "the head is back in third person")
	await _despawn(pair)
	return true


# ------------------------------------------------------------------ death and ragdoll

func test_death_hands_over_to_the_ragdoll_after_died() -> bool:
	var pair: Array = _spawn(Vector3(0, 0.02, 0))
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	_ticks(unit, 2)
	unit.set_combat_state(S.DEAD)
	_ticks(unit, 60)
	check(not visual.is_ragdoll_active(), "DEAD alone does not start the ragdoll (it waits for died)")
	unit.died.emit(FakeHitInfo.make(Vector3(0, 0, -1)))
	_ticks(unit, SETTLE)
	check_eq(visual.current_state(), &"Death", "death animation plays")
	check(not visual.is_ragdoll_active(), "ragdoll waits for the death delay")
	await _run(unit, int(visual.death_variant().ragdoll_at * 60.0) + 10)
	check(visual.is_ragdoll_active(), "ragdoll starts after the death delay")
	await _despawn(pair)
	return true


func test_fatal_blow_direction_survives_the_signal_order() -> bool:
	# The simulation emits combat_state_changed(DEAD), then hit_received(info), then died(info).
	for direction: Vector3 in [Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(-0.7, 0, 0.7)]:
		var pair: Array = _spawn(Vector3(0, 0.02, 0))
		var unit: FakeUnit = pair[0]
		var visual: UnitVisual = pair[1]
		_ticks(unit, 2)
		var info := FakeHitInfo.make(direction)
		unit.set_combat_state(S.DEAD)
		_ticks(unit, 1)
		unit.hit_received.emit(info)
		unit.died.emit(info)
		var push: Vector3 = visual._death_impulse
		var flat := Vector3(push.x, 0.0, push.z)
		check(flat.length() > visual.tuning.ragdoll_impulse * 0.5, "the fatal blow pushes the body (%.1f N·s)" % push.length())
		check(flat.normalized().dot(direction.normalized()) > 0.95, "the push follows the blow %s (%s)" % [direction, flat.normalized()])
		await _despawn(pair)
	# A blow from straight above still pushes horizontally, away from the attacker.
	var pair: Array = _spawn(Vector3(0, 0.02, 0))
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	var attacker := Node3D.new()
	_world.add_child(attacker)
	attacker.position = Vector3(0, 0, -1)
	unit.set_combat_state(S.DEAD)
	unit.died.emit(FakeHitInfo.make(Vector3(0, -1, 0), false, attacker))
	var push: Vector3 = visual._death_impulse
	check(Vector2(push.x, push.z).length() > push.length() * 0.5, "a vertical chop pushes mostly sideways (%s)" % push)
	check(push.z > 0.0, "away from the attacker, who stands at -Z (%s)" % push)
	attacker.queue_free()
	await _despawn(pair)
	# kill() without a blow: no push.
	var calm: Array = _spawn(Vector3(0, 0.02, 0))
	(calm[0] as FakeUnit).set_combat_state(S.DEAD)
	(calm[0] as FakeUnit).died.emit(null)
	check_eq((calm[1] as UnitVisual)._death_impulse, Vector3.ZERO, "died(null) gives no push")
	await _despawn(calm)
	return true


func test_death_cuts_the_zones_and_reset_visual_restores_the_unit() -> bool:
	var pair: Array = _spawn(Vector3(0, 0.02, 0))
	var rival: Array = _spawn(Vector3(0, 0, -2), PI, 2)
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	(rival[0] as FakeUnit).set_combat_state(S.WINDUP, FakeUnit.AttackKind.LIGHT, 0)
	_ticks(rival[0], 2)
	_ticks(unit, 3)
	check_eq((visual.hit_zones().nodes[0] as Area3D).collision_layer, 8, "zones are on next to a swing")
	unit.set_combat_state(S.DEAD)
	unit.died.emit(FakeHitInfo.make(Vector3(0, 0, 1)))
	_ticks(unit, 2)
	for area: Node3D in visual.hit_zones().nodes:
		check_eq((area as Area3D).collision_layer, 0, "zone %s is off on a corpse" % area.name)
	await _run(unit, int(visual.death_variant().ragdoll_at * 60.0) + 12)
	check(visual.is_ragdoll_active(), "ragdoll is running")
	check(UnitVisual._active_ragdolls.has(visual), "the ragdoll is registered")
	# The unit respawns: the simulation switches its zones on again, then calls reset_visual().
	unit.set_combat_state(S.IDLE)
	for area: Node3D in visual.hit_zones().nodes:
		area.call("set_active", true)
	visual.reset_visual()
	for area: Node3D in visual.hit_zones().nodes:
		check_eq((area as Area3D).collision_layer, 0, "the zones are back under the gating right after reset_visual")
	(rival[0] as FakeUnit).set_combat_state(S.IDLE)
	_ticks(rival[0], 2)
	_ticks(unit, visual.tuning.hit_zone_hold_ticks + 6)
	check(not visual.is_ragdoll_active() and not visual.is_dead(), "reset_visual ends the ragdoll and the death")
	check(not UnitVisual._active_ragdolls.has(visual), "the ragdoll is unregistered")
	check_eq(visual.ragdoll_bodies().size(), 0, "no physical bone is left")
	check(visual.get_animation_tree().active, "the tree runs again")
	check_eq(visual.current_state(), &"Locomotion", "back to the idle pose")
	var hips: Vector3 = visual.get_skeleton().global_transform * visual.get_skeleton().get_bone_global_pose(visual.get_skeleton().find_bone("Hips")).origin
	check(hips.y > 0.7, "the body is standing again (hips at %.2f m)" % hips.y)
	for area: Node3D in visual.hit_zones().nodes:
		check_eq((area as Area3D).collision_layer, 0, "the zones stay off after the respawn while nobody swings")
	# And it can die again.
	unit.set_combat_state(S.DEAD)
	unit.died.emit(FakeHitInfo.make(Vector3(0, 0, 1)))
	await _run(unit, int(visual.death_variant().ragdoll_at * 60.0) + 12)
	check(visual.is_ragdoll_active(), "a second death starts a second ragdoll")
	await _despawn(pair)
	await _despawn(rival)
	return true


func test_lod2_does_not_stop_the_death_countdown() -> bool:
	var pair: Array = _spawn(Vector3(0, 0.02, 0))
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	_ticks(unit, 2)
	visual.set_animation_lod(2)
	unit.set_combat_state(S.DEAD)
	unit.died.emit(FakeHitInfo.make(Vector3(0, 0, -1)))
	await _run(unit, int(visual.death_variant().ragdoll_at * 60.0) + 12)
	check(visual.is_ragdoll_active(), "a dying unit at LOD 2 still becomes a ragdoll")
	await _despawn(pair)
	return true


func test_ragdoll_settles_on_flat_ground_without_exploding() -> bool:
	var pair: Array = _spawn(Vector3(0, 0.0, 0))
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	unit.velocity = Vector3(0, 0, -3.0)
	await _run(unit, 20)
	visual.start_ragdoll(Vector3(0, 40, -120))
	check(visual.is_ragdoll_active(), "ragdoll is active")
	var bodies: Array[PhysicalBone3D] = visual.ragdoll_bodies()
	check_eq(bodies.size(), visual.ragdoll_profile.bodies.size(), "one physical bone per ragdoll body")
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
		for body: PhysicalBone3D in bodies:
			var p: Vector3 = body.global_position
			finite = finite and is_finite(p.x) and is_finite(p.y) and is_finite(p.z)
			highest = maxf(highest, p.y)
			farthest = maxf(farthest, Vector2(p.x, p.z).length())
			lowest = minf(lowest, p.y)
		var speed: float = visual.ragdoll_max_speed()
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
	# Freezing keeps the lying pose and frees the simulator.
	# While the bodies simulate, the bone poses still hold the clip: what the body looks like is the
	# bodies' transform (the offset of the body removed). The frozen pose must be that one.
	var skeleton: Skeleton3D = visual.get_skeleton()
	var hips_bone: int = skeleton.find_bone("Hips")
	var head_bone: int = skeleton.find_bone("Head")
	var hips_before: Vector3 = Vector3.ZERO
	var head_before: Vector3 = Vector3.ZERO
	for body: PhysicalBone3D in bodies:
		var bone_origin: Vector3 = (body.global_transform * body.body_offset.affine_inverse()).origin
		if body.bone_name == "Hips":
			hips_before = bone_origin
		elif body.bone_name == "Head":
			head_before = bone_origin
	check(skeleton.global_transform * skeleton.get_bone_global_pose(hips_bone).origin != hips_before, "(the bone pose is not the lying body while it simulates)")
	visual.freeze_ragdoll()
	await _frames(3)
	check(visual.is_corpse_settled(), "the frozen ragdoll is settled")
	check_eq(visual.ragdoll_bodies().size(), 0, "the simulator is freed once frozen")
	var hips_after: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(hips_bone).origin
	var head_after: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(head_bone).origin
	check(hips_before.distance_to(hips_after) < 0.05, "the frozen pelvis stays where the body lay (%.3f m off)" % hips_before.distance_to(hips_after))
	check(head_before.distance_to(head_after) < 0.08, "the frozen head stays where the body lay (%.3f m off)" % head_before.distance_to(head_after))
	check(hips_after.y < 0.4 and head_after.y < 0.4, "the frozen body is lying down, not standing up again (pelvis %.2f m, head %.2f m)" % [hips_after.y, head_after.y])
	var shield: Vector3 = visual.get_socket(&"shield_l").global_position
	check(shield.y < 0.5, "the shield, on the forearm, lies with the body (%.2f m)" % shield.y)
	await _despawn(pair)
	return true


func test_active_ragdolls_are_capped_and_the_rest_play_the_death_clip() -> bool:
	var pairs: Array = []
	for i in 22:
		pairs.append(_spawn(Vector3(i * 2.0, 0.0, 10.0), 0.0, i + 1))
	_ticks(pairs[0][0], 1)
	var cap: int = (pairs[0][1] as UnitVisual).tuning.max_active_ragdolls
	for pair: Array in pairs:
		var unit: FakeUnit = pair[0]
		unit.set_combat_state(S.DEAD)
		unit.died.emit(FakeHitInfo.make(Vector3(0, 0, -1)))
	for tick in int((pairs[0][1] as UnitVisual).death_variant().ragdoll_at * 60.0) + 8:
		for pair: Array in pairs:
			(pair[0] as FakeUnit).simulate_tick()
		await tree.physics_frame
	check_eq(UnitVisual._active_ragdolls.size(), cap, "at most %d active ragdolls" % cap)
	var over: UnitVisual = pairs[cap][1]
	check(not over.is_ragdoll_active(), "the 21st death is not a ragdoll")
	check_eq(over.current_state(), &"Death", "...it plays the death clip")
	# The clip plays out and the corpse stops being evaluated.
	var library := load(LIBRARY_PATH) as AnimationLibrary
	var clip_ticks: int = int((library.get_animation(over.death_variant().clip).length + over.tuning.death_clip_hold) * 60.0) + 12
	for tick in clip_ticks:
		(pairs[cap][0] as FakeUnit).simulate_tick()
	check(over.is_corpse_settled(), "after the clip the corpse is settled and costs nothing")
	check(not over.get_animation_tree().active, "...the tree is switched off")
	for pair: Array in pairs:
		await _despawn(pair)
	check_eq(UnitVisual._active_ragdolls.size(), 0, "registry is empty once the visuals are gone")
	return true


func test_a_resting_ragdoll_is_frozen_and_released() -> bool:
	var pair: Array = _spawn(Vector3(0, 0.0, 0))
	var unit: FakeUnit = pair[0]
	var visual: UnitVisual = pair[1]
	visual.tuning = visual.tuning.duplicate()
	visual.tuning.ragdoll_freeze_after = 0.5
	visual.start_ragdoll(Vector3.ZERO)
	await _run(unit, 420)
	check(visual.is_corpse_settled() and not visual.is_ragdoll_active(), "a ragdoll at rest freezes by itself")
	check_eq(UnitVisual._active_ragdolls.size(), 0, "...and leaves the active list")
	check_eq(visual.ragdoll_bodies().size(), 0, "...and its simulator is freed")
	await _despawn(pair)
	return true
