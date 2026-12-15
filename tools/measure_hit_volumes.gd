extends SceneTree
## Measures the hit volumes of the simulation (HitVolumes) against the skeleton on screen at animation level 0, on the key poses
## (rest, guard, a blow, a parry, crouched, a bow drawn). Prints, per pose, for every landmark: where the volume has it, where the
## skeleton has it (both in the frame of the unit, x right, y up, z forward is -z) and the distance between them in centimetres.
##   godot --headless --path . --script res://tools/measure_hit_volumes.gd -- [pose ...]
## The landmarks: head centre, the shoulders (a of the arm capsules) and the hands (b), the hips and the feet (the legs), the bottom
## and the top of the trunk. The reference of each volume end is a bone of the skeleton, offset where the hit zones of the skeleton
## (unit_visual_tuning.tres) sit, so a deviation reads as "the volume is this far from where the arm, the head, the trunk is drawn".

const POSES: PackedStringArray = ["rest", "guard", "blow_windup", "blow_active", "parry", "crouch", "bow_full", "bow_nocked", "crossbow"]

var _root: Node3D
var _only: PackedStringArray = PackedStringArray()
var _summary: Dictionary = {}


func _initialize() -> void:
	_only = OS.get_cmdline_user_args()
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
	for pose: String in POSES:
		if _only.is_empty() or _only.has(pose):
			await _measure(pose)
	print("== worst deviation per landmark over all poses (cm)")
	for key: String in _summary:
		print("  %-22s %5.1f" % [key, _summary[key]])
	quit()


func _unit(script: ScriptedController, slot: int = Unit.WeaponSlot.SWORD, id: int = 1, at: Vector3 = Vector3.ZERO, yaw: float = 0.0) -> Unit:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	var unit := UnitSpawner.spawn(_root, at, yaw, id, 0, script, 0, false, stats)
	if slot != Unit.WeaponSlot.SWORD:
		unit.equipment.slot = slot
		unit.ranged.reset()
		unit.ranged.set_nocked(true)
		unit.solid.reset()
	return unit


func _tick(units: Array[Unit], count: int) -> void:
	for i: int in count:
		for unit: Unit in units:
			unit.simulate_tick()
		CombatResolver.end_tick()
		for unit: Unit in units:
			unit.hitboxes.flush_transforms()


func _measure(pose: String) -> void:
	var units: Array[Unit] = []
	var unit: Unit
	var other: Unit = null
	match pose:
		"rest":
			unit = _unit(ScriptedController.new().look(0, 0.0, 0.0))
			units = [unit]
			_tick(units, 60)
		"guard":
			unit = _unit(ScriptedController.new().look(0, 0.0, 0.0).block(5, true))
			units = [unit]
			_tick(units, 40)
		"blow_windup", "blow_active":
			unit = _unit(ScriptedController.new().look(0, 0.0, 0.0).attack(5))
			units = [unit]
			_tick(units, 5 + 10 + (3 if pose == "blow_active" else 0))
		"parry":
			# The parrying unit is the second one; the first swings at it from close.
			unit = _unit(ScriptedController.new().look(0, 0.0, 0.0).block(2, true), Unit.WeaponSlot.SWORD, 1, Vector3(0, 0, 0), 0.0)
			other = _unit(ScriptedController.new().look(0, PI, 0.0).attack(20), Unit.WeaponSlot.SWORD, 2, Vector3(0, 0, -0.9), PI)
			units = [unit, other]
			for i: int in 120:
				_tick(units, 1)
				if unit.combat_state == Unit.CombatState.BLOCK_IMPACT:
					break
		"crouch":
			unit = _unit(ScriptedController.new().look(0, 0.0, 0.0).crouch(5, true))
			units = [unit]
			_tick(units, 60)
		"bow_full":
			unit = _unit(ScriptedController.new().look(0, 0.0, 0.0).attack(5, 400), Unit.WeaponSlot.BOW)
			units = [unit]
			_tick(units, 90)
		"bow_nocked":
			unit = _unit(ScriptedController.new().look(0, 0.0, 0.0), Unit.WeaponSlot.BOW)
			units = [unit]
			_tick(units, 60)
		"crossbow":
			unit = _unit(ScriptedController.new().look(0, 0.0, 0.0), Unit.WeaponSlot.CROSSBOW)
			units = [unit]
			_tick(units, 60)
	print("== pose %s: state %s, progress %.2f, tension %.2f, stance_turn %.2f" % [pose, Unit.CombatState.keys()[unit.combat_state], unit.state_progress, unit.ranged.tension, unit.ranged.stance_turn])
	_compare(unit, pose)
	_compare_shield(unit, pose)
	for node: Unit in units:
		node.free()
	CombatResolver.reset()
	await physics_frame


## Bone origin (unit frame) plus an offset in the bone frame.
func _bone_point(unit: Unit, bone_name: String, offset: Vector3 = Vector3.ZERO) -> Vector3:
	var skeleton := (unit.visual as UnitVisual).get_skeleton()
	var pose: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone_name))
	return unit.global_transform.affine_inverse() * (pose * offset)


func _compare(unit: Unit, pose: String) -> void:
	var volumes: Array = HitVolumes.volumes_of(unit).duplicate(true)
	# volumes: head, torso, then for each side (-1 = x negative = the unit's LEFT in Godot's frame: x right) arm, leg.
	var rows: Array = []
	# Which side of the skeleton is x-negative? The unit's own left (the model's "Left*" bones are on x negative of the unit).
	var head: Array = volumes[0]
	rows.append(["head centre", head[1], _bone_point(unit, "Head", Vector3(0.0, 0.12, 0.0))])
	var torso: Array = volumes[1]
	rows.append(["trunk bottom", torso[1], _bone_point(unit, "Hips", Vector3(0.0, 0.11, 0.0))])
	rows.append(["trunk top", torso[2], _bone_point(unit, "UpperChest", Vector3(0.0, 0.0, 0.0))])
	var arms: Array = [volumes[2], volumes[4]]
	var legs: Array = [volumes[3], volumes[5]]
	for k: int in 2:
		var side: String = "Left" if k == 0 else "Right"
		rows.append(["%s shoulder" % side, arms[k][1], _bone_point(unit, "%sUpperArm" % side)])
		rows.append(["%s hand" % side, arms[k][2], _bone_point(unit, "%sHand" % side)])
		rows.append(["%s hip" % side, legs[k][1], _bone_point(unit, "%sUpperLeg" % side)])
		rows.append(["%s foot" % side, legs[k][2], _bone_point(unit, "%sFoot" % side)])
	# The yaw of the line between the shoulders (positive turns the left shoulder forward), volumes against skeleton, and the yaw
	# of the chest bone (the way the chest faces).
	var vl: Vector3 = arms[0][1]
	var vr: Vector3 = arms[1][1]
	var sl: Vector3 = _bone_point(unit, "LeftUpperArm")
	var sr: Vector3 = _bone_point(unit, "RightUpperArm")
	var skeleton := (unit.visual as UnitVisual).get_skeleton()
	var chest_basis: Basis = unit.global_transform.basis.inverse() * (skeleton.global_transform.basis * skeleton.get_bone_global_pose(skeleton.find_bone("Chest")).basis)
	var chest_right: Vector3 = chest_basis * Vector3(1.0, 0.0, 0.0)
	print("  shoulder line yaw: volumes %.1f deg, skeleton %.1f deg (upper arms); chest bone x axis yaw %.1f deg; shoulder spacing volumes %.3f m, skeleton %.3f m" % [
		rad_to_deg(atan2(-(vl.z - vr.z), -(vl.x - vr.x))), rad_to_deg(atan2(-(sl.z - sr.z), -(sl.x - sr.x))), rad_to_deg(atan2(chest_right.z, chest_right.x)), vl.distance_to(vr), sl.distance_to(sr)])
	for row: Array in rows:
		var volume_point: Vector3 = row[1]
		var bone_point: Vector3 = row[2]
		var cm: float = volume_point.distance_to(bone_point) * 100.0
		var key := "%s" % row[0]
		_summary[key] = maxf(_summary.get(key, 0.0), cm)
		print("  %-16s volume (%+.2f %.2f %+.2f)  skeleton (%+.2f %.2f %+.2f)  d=%5.1f cm  (dx %+5.1f dy %+5.1f dz %+5.1f)" % [row[0],
			volume_point.x, volume_point.y, volume_point.z, bone_point.x, bone_point.y, bone_point.z, cm,
			(volume_point.x - bone_point.x) * 100.0, (volume_point.y - bone_point.y) * 100.0, (volume_point.z - bone_point.z) * 100.0])


## The solid shield of the simulation (UnitSolid) against the shield node on screen, in absolute position (frame of the unit, z
## forward positive here): the distance between the centres, and the angle between the two face normals.
func _compare_shield(unit: Unit, pose: String) -> void:
	var node := (unit.visual as UnitVisual).get("_shield_node") as Node3D
	if node == null or not unit.solid.has_shield:
		return
	var local: Transform3D = unit.global_transform.affine_inverse() * node.global_transform
	var shown_centre := Vector3(local.origin.x, local.origin.y, -local.origin.z)
	var normal: Vector3 = local.basis * Vector3(0.0, 0.0, 1.0)
	var shown_normal := Vector3(normal.x, normal.y, -normal.z)
	var solid := unit.solid
	var yaw := deg_to_rad(solid.yaw_degrees)
	var pitch := deg_to_rad(solid.pitch_degrees)
	var solid_normal := Vector3(-sin(yaw), 0.0, cos(yaw)) * cos(pitch) + Vector3.UP * sin(pitch)
	var cm: float = solid.position.distance_to(shown_centre) * 100.0
	var degrees: float = rad_to_deg(solid_normal.angle_to(shown_normal))
	_summary["shield centre"] = maxf(_summary.get("shield centre", 0.0), cm)
	print("  shield: solid (%+.2f %.2f %+.2f) yaw %+.0f pitch %+.0f | shown (%+.2f %.2f %+.2f) normal yaw %+.0f pitch %+.0f | centre d=%.1f cm, normal %.1f deg (%s)" % [
		solid.position.x, solid.position.y, solid.position.z, solid.yaw_degrees, solid.pitch_degrees, shown_centre.x, shown_centre.y, shown_centre.z,
		rad_to_deg(atan2(-shown_normal.x, shown_normal.z)), rad_to_deg(asin(clampf(shown_normal.y, -1.0, 1.0))), cm, degrees, pose])
