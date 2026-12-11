class_name UnitHitboxes
extends RefCounted
## Hit zones of a humanoid skeleton (Godot humanoid profile bone names).
##
## `zone_by_bone()` is the contract table (docs/TECH.md §5.1, `hitbox_bones()`).
## `create()` builds the real shapes: one Area3D per main bone on collision layer 4
## `hitboxes`, parented to a BoneAttachment3D so it follows the animation (and the ragdoll).
## Weapon traces only look at layer 4; the Area3D carries `hit_zone` and `unit_id` meta.

const ZONE_HEAD: StringName = &"HEAD"
const ZONE_TORSO: StringName = &"TORSO"
const ZONE_ARMS: StringName = &"ARMS"
const ZONE_LEGS: StringName = &"LEGS"
const ZONES: Array[StringName] = [ZONE_HEAD, ZONE_TORSO, ZONE_ARMS, ZONE_LEGS]

const LAYER_HITBOXES: int = 1 << 3
## Hitboxes are a little fatter than the ragdoll shapes, so grazing hits count.
const MARGIN: float = 0.02

const ZONE_BY_BONE: Dictionary = {
	"Hips": ZONE_TORSO, "Spine": ZONE_TORSO, "Chest": ZONE_TORSO, "UpperChest": ZONE_TORSO,
	"Neck": ZONE_HEAD, "Head": ZONE_HEAD,
	"LeftShoulder": ZONE_ARMS, "LeftUpperArm": ZONE_ARMS, "LeftLowerArm": ZONE_ARMS, "LeftHand": ZONE_ARMS,
	"RightShoulder": ZONE_ARMS, "RightUpperArm": ZONE_ARMS, "RightLowerArm": ZONE_ARMS, "RightHand": ZONE_ARMS,
	"LeftUpperLeg": ZONE_LEGS, "LeftLowerLeg": ZONE_LEGS, "LeftFoot": ZONE_LEGS,
	"RightUpperLeg": ZONE_LEGS, "RightLowerLeg": ZONE_LEGS, "RightFoot": ZONE_LEGS,
}

## Bones that get a shape: the ragdoll bodies plus the hands, which are part of ARMS.
const EXTRA_BODIES: Array[Dictionary] = [
	{"bone": "LeftHand", "to": "", "radius": 0.05, "length": 0.16},
	{"bone": "RightHand", "to": "", "radius": 0.05, "length": 0.16},
]


static func zone_by_bone() -> Dictionary:
	return ZONE_BY_BONE.duplicate()


## Creates the hitboxes under `skeleton` and returns them. Call once per unit.
static func create(skeleton: Skeleton3D, unit_id: int = -1) -> Array[Area3D]:
	var areas: Array[Area3D] = []
	var bodies: Array[Dictionary] = UnitRagdoll.BODIES.duplicate()
	bodies.append_array(EXTRA_BODIES)
	for body: Dictionary in bodies:
		var bone: int = skeleton.find_bone(body["bone"])
		if bone < 0:
			continue
		var attachment := BoneAttachment3D.new()
		attachment.name = "HB_%s" % body["bone"]
		attachment.bone_name = body["bone"]
		skeleton.add_child(attachment)
		var length: float = UnitRagdoll.body_length(skeleton, bone, body)
		var area := Area3D.new()
		area.name = "Hitbox"
		area.collision_layer = LAYER_HITBOXES
		area.collision_mask = 0
		area.monitoring = false
		area.monitorable = true
		area.set_meta(&"hit_zone", ZONE_BY_BONE[body["bone"]])
		area.set_meta(&"bone", body["bone"])
		area.set_meta(&"unit_id", unit_id)
		var shape := CollisionShape3D.new()
		var radius: float = float(body["radius"]) + MARGIN
		if body.has("box"):
			var box := BoxShape3D.new()
			box.size = (body["box"] as Vector3) + Vector3.ONE * MARGIN * 2.0
			shape.shape = box
		elif body.get("sphere", false):
			var ball := SphereShape3D.new()
			ball.radius = radius
			shape.shape = ball
		else:
			var capsule := CapsuleShape3D.new()
			capsule.radius = radius
			capsule.height = maxf(length + MARGIN * 2.0, 2.0 * radius + 0.01)
			shape.shape = capsule
		shape.position = Vector3(0.0, length * 0.5, 0.0)
		area.add_child(shape)
		attachment.add_child(area)
		areas.append(area)
	return areas
