class_name UnitRagdoll
extends RefCounted
## Builds the PhysicalBoneSimulator3D of a humanoid Skeleton3D (Godot humanoid profile bones) from a
## RagdollProfile (game/data/visual/ragdoll_humanoid.tres): bodies, joints, masses, damping.
##
## Every limb bone of the profile has its local +Y along the bone, so each capsule is simply
## offset by half the bone length along Y. Joints are 6DOF with explicit angular limits
## (knees and elbows are hinges that only bend the natural way).
##
## Collision: layer 5 `ragdoll`, mask 1 `world` (ragdolls do not push units or each other).

const LAYER_RAGDOLL: int = 1 << 4
const MASK_WORLD: int = 1 << 0


## Creates the simulator with its bodies under `skeleton`. Nothing simulates until
## `physical_bones_start_simulation()` is called on the result.
static func build(skeleton: Skeleton3D, profile: RagdollProfile) -> PhysicalBoneSimulator3D:
	var simulator := PhysicalBoneSimulator3D.new()
	simulator.name = "Ragdoll"
	skeleton.add_child(simulator)
	for body: RagdollBodyData in profile.bodies:
		var bone: int = skeleton.find_bone(String(body.bone))
		if bone < 0:
			push_warning("UnitRagdoll: bone %s missing" % body.bone)
			continue
		var physical := PhysicalBone3D.new()
		physical.name = "PB_%s" % body.bone
		physical.bone_name = String(body.bone)
		var length: float = body_length(skeleton, bone, body)
		var shape := CollisionShape3D.new()
		if body.box != Vector3.ZERO:
			var box := BoxShape3D.new()
			box.size = body.box
			shape.shape = box
		elif body.sphere:
			var ball := SphereShape3D.new()
			ball.radius = body.radius
			shape.shape = ball
		else:
			var capsule := CapsuleShape3D.new()
			capsule.radius = body.radius
			capsule.height = maxf(length, 2.0 * capsule.radius + 0.01)
			shape.shape = capsule
		physical.add_child(shape)
		simulator.add_child(physical)
		shape.owner = null
		physical.body_offset = Transform3D(Basis.IDENTITY, Vector3(0.0, length * 0.5, 0.0))
		physical.joint_offset = Transform3D.IDENTITY
		physical.mass = body.mass
		physical.friction = profile.friction
		physical.bounce = 0.0
		physical.linear_damp = profile.linear_damp
		physical.angular_damp = profile.angular_damp
		physical.can_sleep = true
		physical.collision_layer = LAYER_RAGDOLL
		physical.collision_mask = MASK_WORLD
		_configure_joint(physical, skeleton, bone, body)
	return simulator


## Length of a body along its bone (to the child bone), or the table's own length.
static func body_length(skeleton: Skeleton3D, bone: int, body: RagdollBodyData) -> float:
	if body.to == &"":
		return body.length if body.length > 0.0 else 0.2
	var child: int = skeleton.find_bone(String(body.to))
	if child < 0:
		return 0.2
	var here: Vector3 = skeleton.get_bone_global_rest(bone).origin
	return here.distance_to(skeleton.get_bone_global_rest(child).origin)


static func _configure_joint(physical: PhysicalBone3D, skeleton: Skeleton3D, bone: int, body: RagdollBodyData) -> void:
	if body.joint == RagdollBodyData.Joint.ROOT:
		physical.joint_type = PhysicalBone3D.JOINT_TYPE_NONE
		return
	physical.joint_type = PhysicalBone3D.JOINT_TYPE_6DOF
	# Translations locked on every axis.
	for axis: String in ["x", "y", "z"]:
		physical.set("joint_constraints/%s/linear_limit_enabled" % axis, true)
		physical.set("joint_constraints/%s/linear_limit_upper" % axis, 0.0)
		physical.set("joint_constraints/%s/linear_limit_lower" % axis, 0.0)
	var limits: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	if body.joint == RagdollBodyData.Joint.BALL:
		var swing: Vector3 = body.limits
		limits[0] = Vector2(-swing.x, swing.x)
		limits[1] = Vector2(-swing.y, swing.y)
		limits[2] = Vector2(-swing.z, swing.z)
	else:
		# Hinge: find which bone-local axis carries the natural flexion axis.
		var basis: Basis = skeleton.get_bone_global_rest(bone).basis
		var local_axis: Vector3 = basis.inverse() * body.flexion_axis
		var index: int = local_axis.abs().max_axis_index()
		var flexion: Vector2 = body.flexion_range
		limits[index] = flexion if local_axis[index] > 0.0 else Vector2(-flexion.y, -flexion.x)
	var names: Array[String] = ["x", "y", "z"]
	for i in 3:
		var n: String = names[i]
		physical.set("joint_constraints/%s/angular_limit_enabled" % n, true)
		physical.set("joint_constraints/%s/angular_limit_lower" % n, deg_to_rad(limits[i].x))
		physical.set("joint_constraints/%s/angular_limit_upper" % n, deg_to_rad(limits[i].y))
