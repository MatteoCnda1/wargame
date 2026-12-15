extends SceneTree
## Bakes the blows of a weapon from the animation that is DRAWN at level 0 into a BladeBake resource (docs/TECH.md 5.10), so that the
## simulation never reads a skeleton, an AnimationTree or a level of detail to know where a blade is.
##   godot --headless --path . --script res://tools/bake_blades.gd -- [weapon.tres] [out.tres] [--check]
## Defaults: res://game/data/combat/arming_sword.tres -> res://game/data/combat/arming_sword_blades.tres.
## With `--check` nothing is written: the tool bakes again and compares with the file that is there (exit code 1 when they differ).
##
## How: a real mannequin unit (mannequin visual, level 0, sword and shield, nobody to hit) performs every blow of the weapon on a
## scripted controller. At the end of every tick of the three phases of the blow the tool reads the body (head, trunk, shoulders,
## hands, hips, feet) and the shield; during the active phase it also reads the sword at `SAMPLES_PER_TICK` instants of the tick
## (`UnitVisual.weapon_blade_frames`: the same sub-evaluation of the animation tree as the old trace). Everything is in the frame of
## the unit. Nothing random, nothing that depends on the machine: two bakes give the same file.

const WEAPON_PATH := "res://game/data/combat/arming_sword.tres"
const OUT_PATH := "res://game/data/combat/arming_sword_blades.tres"
const SAMPLES_PER_TICK: int = 6
## Ticks of the guard that are baked (the raise of the guard, then a tenue: the last entry is held, docs/TECH.md 5.11).
const GUARD_TICKS: int = 24

var _root: Node3D


## Presses attack once, then again in the combo window of each recovery until the blow `target` has started, and never again: the
## blow that is recorded has its whole recovery (a press for the next one would cut it short).
class BakeDriver extends UnitController:
	var target: int
	var window: int
	var _pressed: bool = false

	func _init(target_combo: int, combo_window: int) -> void:
		target = target_combo
		window = combo_window

	func produce(unit: Unit, tick: int) -> UnitCommand:
		var cmd := UnitCommand.new()
		cmd.tick = tick
		cmd.look_yaw = 0.0
		cmd.look_pitch = 0.0
		var combat := unit.combat
		if _pressed:
			cmd.attack_released = true # a tap: released the tick after, or it would turn into a heavy blow
			_pressed = false
		if tick == 5:
			cmd.attack_pressed = true
			_pressed = true
		elif combat.state == Unit.CombatState.RECOVERY and combat.combo_index < target:
			var duration := unit.equipment.weapon.recovery_ticks(Unit.AttackKind.LIGHT, combat.combo_index)
			if combat.state_ticks >= duration - window:
				cmd.attack_pressed = true
				_pressed = true
		return cmd


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var check := args.has("--check")
	var paths: PackedStringArray = []
	for arg: String in args:
		if not arg.begins_with("--"):
			paths.append(arg)
	var weapon_path: String = paths[0] if paths.size() > 0 else WEAPON_PATH
	var out_path: String = paths[1] if paths.size() > 1 else OUT_PATH
	_root = Node3D.new()
	root.add_child(_root)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100.0, 1.0, 100.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	_root.add_child(floor_body)
	await physics_frame
	await physics_frame
	var weapon := load(weapon_path) as WeaponData
	var bake := BladeBake.new()
	bake.grip_length = weapon.grip_length
	bake.blade_length = weapon.blade_length
	var blows: Array[BakedBlow] = []
	var combos := weapon.combo_count()
	for combo: int in combos:
		blows.append(await _record(weapon, Unit.AttackKind.LIGHT, combo))
	blows.append(await _record(weapon, Unit.AttackKind.HEAVY, 0))
	bake.blows = blows
	await _record_guard(weapon, bake)
	var worst := 0.0
	for blow: BakedBlow in blows:
		var problems := blow.problems()
		if not problems.is_empty():
			printerr("BAKE ERROR %s: %s" % [blow.clip, ", ".join(problems)])
			quit(1)
			return
		print("baked %-6s kind %d combo %d: windup %d, active %d, recovery %d ticks, %d samples (%d despiked), tip step max %.3f m" % [
			blow.clip, blow.kind, blow.combo, blow.windup_ticks, blow.active_ticks, blow.recovery_ticks, blow.sample_count(), blow.despiked, _max_tip_step(blow)])
		worst = maxf(worst, _max_tip_step(blow))
	print("largest step of the tip between two samples: %.3f m" % worst)
	print("guard: %d ticks, grip at the end %s, axis %s" % [bake.guard_grip.size(), bake.guard_grip[-1], bake.guard_axis[-1]])
	if check:
		var stored := load(out_path) as BladeBake
		var differences := compare(stored, bake)
		print("check against %s: %s" % [out_path, "identical" if differences.is_empty() else "DIFFERENT (%s)" % differences])
		quit(0 if differences.is_empty() else 1)
		return
	var error := ResourceSaver.save(bake, out_path)
	print("written %s (error %d)" % [out_path, error])
	quit(0 if error == OK else 1)


## What differs between two bakes ("" when they are identical): the arrays, to a tenth of a millimetre.
static func compare(a: BladeBake, b: BladeBake) -> String:
	if a == null or b == null:
		return "missing"
	if a.blows.size() != b.blows.size():
		return "%d blows against %d" % [a.blows.size(), b.blows.size()]
	if absf(a.grip_length - b.grip_length) > 0.00001 or absf(a.blade_length - b.blade_length) > 0.00001:
		return "weapon geometry"
	for field: String in ["guard_grip", "guard_axis", "guard_edge"]:
		var left: PackedVector3Array = a.get(field)
		var right: PackedVector3Array = b.get(field)
		if left.size() != right.size():
			return "%s size" % field
		for k: int in left.size():
			if left[k].distance_to(right[k]) > 0.0001:
				return "%s[%d]" % [field, k]
	for i: int in a.blows.size():
		var x := a.blows[i]
		var y := b.blows[i]
		if x.kind != y.kind or x.combo != y.combo or x.windup_ticks != y.windup_ticks or x.active_ticks != y.active_ticks \
				or x.recovery_ticks != y.recovery_ticks or x.samples_per_tick != y.samples_per_tick:
			return "blow %d header" % i
		for field: String in ["grip", "axis", "edge", "guard", "tip", "windup_pose", "active_pose", "recovery_pose"]:
			var left: PackedVector3Array = x.get(field)
			var right: PackedVector3Array = y.get(field)
			if left.size() != right.size():
				return "blow %d %s size" % [i, field]
			for k: int in left.size():
				if left[k].distance_to(right[k]) > 0.0001:
					return "blow %d %s[%d]" % [i, field, k]
	return ""


static func _max_tip_step(blow: BakedBlow) -> float:
	var worst := 0.0
	for i: int in range(1, blow.tip.size()):
		worst = maxf(worst, blow.tip[i].distance_to(blow.tip[i - 1]))
	return worst


func _record(weapon: WeaponData, kind: int, combo: int) -> BakedBlow:
	var script: UnitController
	if kind == Unit.AttackKind.HEAVY:
		script = ScriptedController.new().look(0, 0.0, 0.0).attack(5, weapon.heavy_hold_threshold_ticks + weapon.heavy_windup_ticks + 2)
	else:
		script = BakeDriver.new(combo, weapon.combo_window_ticks)
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	var unit := UnitSpawner.spawn(_root, Vector3.ZERO, 0.0, 1, 0, script, 0, false, stats)
	var visual := unit.visual as UnitVisual
	var blow := BakedBlow.new()
	blow.kind = kind
	blow.combo = combo
	blow.samples_per_tick = SAMPLES_PER_TICK
	blow.windup_ticks = weapon.windup_ticks(kind, combo)
	blow.active_ticks = weapon.active_ticks(kind, combo)
	blow.recovery_ticks = weapon.recovery_ticks(kind, combo)
	blow.clip = String(visual.get("_sample_state"))
	var windup := _blank(blow.windup_ticks)
	var active := _blank(blow.active_ticks)
	var recovery := _blank(blow.recovery_ticks)
	var windup_end_frame := Transform3D.IDENTITY
	var have_windup_end := false
	var frames: Array[Transform3D] = []
	var done := false
	for step: int in 400:
		unit.simulate_tick()
		CombatResolver.end_tick()
		var matches := unit.attack_kind == kind and unit.combo_index == combo
		var state := unit.combat_state
		if state == Unit.CombatState.DEAD:
			break
		if not matches:
			if not frames.is_empty():
				done = true
				break
			continue
		var index: int = unit.combat.state_ticks
		if state == Unit.CombatState.WINDUP:
			if index < blow.windup_ticks:
				_store(windup, index, unit)
			windup_end_frame = _sword_frame(visual)
			have_windup_end = true
			if blow.clip == "":
				blow.clip = String(visual.get("_sample_state"))
		elif state == Unit.CombatState.ACTIVE and index < blow.active_ticks:
			if index == 0:
				frames.append(windup_end_frame if have_windup_end else _sword_frame(visual))
			for sub: Transform3D in visual.weapon_blade_frames(SAMPLES_PER_TICK - 1):
				frames.append(_in_unit(unit, sub))
			frames.append(_sword_frame(visual))
			_store(active, index, unit)
			blow.clip = String(visual.get("_sample_state"))
		elif state == Unit.CombatState.RECOVERY and index < blow.recovery_ticks:
			_store(recovery, index, unit)
	if not done and unit.combat_state == Unit.CombatState.RECOVERY:
		done = true
	blow.windup_pose = windup
	blow.active_pose = active
	blow.recovery_pose = recovery
	var trace: Array[Node3D] = visual.weapon_trace_points()
	var guard_local := trace[0].position
	var tip_local := trace[1].position
	blow.despiked = _despike(frames, guard_local, tip_local)
	for frame: Transform3D in frames:
		var guard := frame * guard_local
		var tip := frame * tip_local
		var axis := (tip - guard).normalized()
		var across := frame.basis.x.normalized()
		across = (across - axis * across.dot(axis)).normalized()
		blow.guard.append(guard)
		blow.tip.append(tip)
		blow.axis.append(axis)
		blow.edge.append(across)
		blow.grip.append(guard - axis * weapon.grip_length)
		blow.edge_near.append(guard + across * 0.025)
		blow.edge_far.append(tip + across * 0.025)
	unit.free()
	CombatResolver.reset()
	await physics_frame
	return blow


## The weapon in guard: a real mannequin holds the block (sword and shield, nobody to hit) and the tool reads the sword at the end of every
## tick, as it does for a blow. The pose is the one the animation `Block` draws; the simulation puts the blade where it says.
func _record_guard(weapon: WeaponData, bake: BladeBake) -> void:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	var unit := UnitSpawner.spawn(_root, Vector3.ZERO, 0.0, 1, 0, ScriptedController.new().look(0, 0.0, 0.0).block(0, true), 0, false, stats)
	var visual := unit.visual as UnitVisual
	var trace: Array[Node3D] = visual.weapon_trace_points()
	var guard_local := trace[0].position
	var tip_local := trace[1].position
	var grips := PackedVector3Array()
	var axes := PackedVector3Array()
	var edges := PackedVector3Array()
	for step: int in GUARD_TICKS + 6:
		unit.simulate_tick()
		CombatResolver.end_tick()
		if unit.combat_state != Unit.CombatState.BLOCKING:
			continue
		var frame := _sword_frame(visual)
		var guard := frame * guard_local
		var tip := frame * tip_local
		var axis := (tip - guard).normalized()
		var across := frame.basis.x.normalized()
		across = (across - axis * across.dot(axis)).normalized()
		if grips.size() < GUARD_TICKS:
			grips.append(guard - axis * weapon.grip_length)
			axes.append(axis)
			edges.append(across)
	unit.free()
	CombatResolver.reset()
	await physics_frame
	bake.guard_grip = grips
	bake.guard_axis = axes
	bake.guard_edge = edges


## A sub-step (never the end of a tick, which is the pose drawn) the animation tree evaluates badly (the clip Attack1 jumps by 10 to 25 cm at one instant, at one sub-step of one tick
## and not at its neighbours, only at 6 sub-steps per tick) is replaced by the middle of its two neighbours. A sample is a spike when
## the tip leaves that middle by more than `SPIKE` metres. Returns how many were replaced, so that the bake reports it.
const SPIKE: float = 0.04


func _despike(frames: Array[Transform3D], guard_local: Vector3, tip_local: Vector3) -> int:
	var replaced := 0
	for i: int in range(1, frames.size() - 1):
		if i % SAMPLES_PER_TICK == 0:
			continue # the end of a tick is the pose that is drawn: an anchor, never a glitch
		var middle := frames[i - 1].interpolate_with(frames[i + 1], 0.5)
		var gap := ((frames[i] * tip_local) - (middle * tip_local)).length()
		var gap_guard := ((frames[i] * guard_local) - (middle * guard_local)).length()
		if maxf(gap, gap_guard) > SPIKE:
			frames[i] = middle
			replaced += 1
	return replaced


func _in_unit(unit: Unit, world: Transform3D) -> Transform3D:
	return unit.global_transform.affine_inverse() * world


## The weapon node in the frame of the unit.
func _sword_frame(visual: UnitVisual) -> Transform3D:
	var sword := visual.get("_sword") as Node3D
	return _in_unit(visual.get_parent() as Unit, sword.global_transform)


func _blank(ticks: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(ticks * BakedBlow.POSE_POINTS)
	return out


## Writes the landmarks of the body and the shield at the end of this tick into `into`, tick `index`.
func _store(into: PackedVector3Array, index: int, unit: Unit) -> void:
	var base := index * BakedBlow.POSE_POINTS
	var points := body_landmarks(unit)
	for k: int in BakedBlow.POSE_POINTS:
		into[base + k] = points[k]


## The 13 landmarks of `BakedBlow.Pose` as the skeleton and the shield node show them now, in the frame of the unit: the same
## references as tools/measure_hit_volumes.gd (head centre = the head bone 12 cm up, trunk bottom = the hips 11 cm up).
static func body_landmarks(unit: Unit) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(BakedBlow.POSE_POINTS)
	var visual := unit.visual as UnitVisual
	var skeleton := visual.get_skeleton()
	var to_unit := unit.global_transform.affine_inverse()
	var bone := func(name: String, offset: Vector3) -> Vector3:
		var pose: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(name))
		return to_unit * (pose * offset)
	out[BakedBlow.Pose.HEAD] = bone.call("Head", Vector3(0.0, 0.12, 0.0))
	out[BakedBlow.Pose.TRUNK_BOTTOM] = bone.call("Hips", Vector3(0.0, 0.11, 0.0))
	out[BakedBlow.Pose.TRUNK_TOP] = bone.call("UpperChest", Vector3.ZERO)
	out[BakedBlow.Pose.SHOULDER_L] = bone.call("LeftUpperArm", Vector3.ZERO)
	out[BakedBlow.Pose.SHOULDER_R] = bone.call("RightUpperArm", Vector3.ZERO)
	out[BakedBlow.Pose.HAND_L] = bone.call("LeftHand", Vector3.ZERO)
	out[BakedBlow.Pose.HAND_R] = bone.call("RightHand", Vector3.ZERO)
	out[BakedBlow.Pose.HIP_L] = bone.call("LeftUpperLeg", Vector3.ZERO)
	out[BakedBlow.Pose.HIP_R] = bone.call("RightUpperLeg", Vector3.ZERO)
	out[BakedBlow.Pose.FOOT_L] = bone.call("LeftFoot", Vector3.ZERO)
	out[BakedBlow.Pose.FOOT_R] = bone.call("RightFoot", Vector3.ZERO)
	var node := visual.get("_shield_node") as Node3D
	if node != null:
		var local: Transform3D = to_unit * node.global_transform
		# The solid shield works with z forward positive (UnitSolid): the unit looks towards -z.
		var centre := Vector3(local.origin.x, local.origin.y, -local.origin.z)
		var normal: Vector3 = local.basis * Vector3(0.0, 0.0, 1.0)
		var shown := Vector3(normal.x, normal.y, -normal.z)
		out[BakedBlow.Pose.SHIELD_POSITION] = centre
		out[BakedBlow.Pose.SHIELD_ANGLES] = Vector3(rad_to_deg(atan2(-shown.x, shown.z)), rad_to_deg(asin(clampf(shown.y, -1.0, 1.0))), 0.0)
	return out
