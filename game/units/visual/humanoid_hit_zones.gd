class_name HumanoidHitZones
extends RefCounted
## The damage zones of one mannequin: a handful of `Hitbox` areas on collision layer 4, riding on
## the bones of the humanoid skeleton (shapes and bones: UnitVisualTuning.hit_zones).
##
## The simulation's weapon traces (docs/TECH.md §5.1) look for nodes of the class `Hitbox` under
## the unit (`Hitboxes.collect()`), set their `unit`, and read their `zone`. When the project has
## no such class yet, StandaloneHitbox (same members) is used.
##
## Moving a physics area every tick is the costly part of a crowd, so the zones are only
## switched on and kept up to date while someone close is winding up or swinging a weapon
## (UnitVisual decides). Switched off, a zone is on no collision layer.

const LAYER_HITBOXES: int = 8
const STANDALONE: Script = preload("res://game/units/visual/standalone_hitbox.gd")

static var _hitbox_script: Script

var nodes: Array[Node3D] = []
var active: bool = false

var _skeleton: Skeleton3D
var _bones: PackedInt32Array = PackedInt32Array()
var _zone_by_bone: Dictionary = {}


## Global class `Hitbox` of the simulation if the project has it, else the stand-in.
static func hitbox_script() -> Script:
	if _hitbox_script == null:
		_hitbox_script = STANDALONE
		for entry: Dictionary in ProjectSettings.get_global_class_list():
			if entry["class"] == &"Hitbox":
				_hitbox_script = load(entry["path"]) as Script
				break
	return _hitbox_script


## Bone name -> zone (Unit.Zone value) for a zone table.
static func zone_by_bone(zones: Array[HitZoneData]) -> Dictionary:
	var table: Dictionary = {}
	for data: HitZoneData in zones:
		table[String(data.bone)] = data.zone
	return table


## Builds the zones under `skeleton`. `unit` is stored on every zone (the simulation overwrites it).
func build(skeleton: Skeleton3D, zones: Array[HitZoneData], unit: Object = null) -> void:
	_skeleton = skeleton
	for data: HitZoneData in zones:
		var bone: int = skeleton.find_bone(String(data.bone))
		if bone < 0:
			push_warning("HumanoidHitZones: bone %s missing" % data.bone)
			continue
		var area: Area3D = hitbox_script().new()
		area.name = "HZ_%s" % data.bone
		area.set(&"zone", data.zone)
		area.set(&"unit", unit)
		area.set_meta(&"bone", data.bone)
		area.collision_layer = 0 # off until a threat is close
		var collision := CollisionShape3D.new()
		match data.shape:
			HitZoneData.Shape.SPHERE:
				var ball := SphereShape3D.new()
				ball.radius = data.radius
				collision.shape = ball
				collision.position = data.center
			HitZoneData.Shape.CAPSULE:
				var capsule := CapsuleShape3D.new()
				capsule.radius = data.radius
				capsule.height = maxf(data.length, 2.0 * data.radius + 0.01)
				collision.shape = capsule
				collision.position = Vector3(0.0, capsule.height * 0.5, 0.0)
			_:
				var box := BoxShape3D.new()
				box.size = data.size
				collision.shape = box
				collision.position = data.center
		area.add_child(collision)
		skeleton.add_child(area)
		nodes.append(area)
		_bones.append(bone)
		_zone_by_bone[String(data.bone)] = data.zone
	update()


func zone_table() -> Dictionary:
	return _zone_by_bone.duplicate()


## Puts every zone on its bone (call once per tick while `active`).
func update() -> void:
	for i: int in nodes.size():
		var pose: Transform3D = _skeleton.get_bone_global_pose(_bones[i])
		# Physics shapes cannot be scaled (and the first person head is scaled down on purpose).
		nodes[i].transform = Transform3D(pose.basis.orthonormalized(), pose.origin)


func set_active(on: bool, force: bool = false) -> void:
	if on == active and not force:
		return
	active = on
	for node: Node3D in nodes:
		if node.has_method(&"set_active"):
			node.call(&"set_active", on)
		else:
			(node as CollisionObject3D).collision_layer = LAYER_HITBOXES if on else 0
	if on:
		update()


## Pushes the new transforms to the physics server now (the engine does it at the end of the frame).
func flush() -> void:
	for node: Node3D in nodes:
		node.force_update_transform()
