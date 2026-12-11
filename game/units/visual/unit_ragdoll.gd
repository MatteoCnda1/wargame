class_name UnitRagdoll
extends RefCounted
## Builds the PhysicalBoneSimulator3D of a humanoid Skeleton3D (Godot humanoid profile bones).
##
## Bodies: pelvis, spine, thorax, head, upper arms, forearms, thighs, shins, feet (14 bodies).
## Every limb bone of the profile has its local +Y along the bone, so each capsule is simply
## offset by half the bone length along Y. Joints are 6DOF with explicit angular limits
## (knees and elbows are hinges that only bend the natural way).
##
## Collision: layer 5 `ragdoll`, mask 1 `world` (ragdolls do not push units or each other).

const LAYER_RAGDOLL: int = 1 << 4
const MASK_WORLD: int = 1 << 0

enum Joint { ROOT, BALL, HINGE }

## bone, child bone (gives the length), radius (m), mass (kg), joint kind, limits.
## BALL limits: Vector3(swing_x, twist_y, swing_z) in degrees, symmetric.
## HINGE limits: Vector2(min, max) degrees of natural flexion, and the model-space axis whose
## positive rotation is that flexion.
const BODIES: Array[Dictionary] = [
	{"bone": "Hips", "to": "Spine", "radius": 0.13, "mass": 10.0, "joint": Joint.ROOT, "box": Vector3(0.30, 0.22, 0.20)},
	{"bone": "Spine", "to": "Chest", "radius": 0.12, "mass": 8.0, "joint": Joint.BALL, "limits": Vector3(40, 30, 40)},
	{"bone": "Chest", "to": "Neck", "radius": 0.14, "mass": 14.0, "joint": Joint.BALL, "limits": Vector3(45, 35, 45), "box": Vector3(0.32, 0.32, 0.20)},
	{"bone": "Head", "to": "", "radius": 0.10, "mass": 5.0, "joint": Joint.BALL, "limits": Vector3(60, 75, 60), "length": 0.20, "sphere": true},
	{"bone": "LeftUpperArm", "to": "LeftLowerArm", "radius": 0.05, "mass": 2.2, "joint": Joint.BALL, "limits": Vector3(115, 80, 115)},
	{"bone": "RightUpperArm", "to": "RightLowerArm", "radius": 0.05, "mass": 2.2, "joint": Joint.BALL, "limits": Vector3(115, 80, 115)},
	{"bone": "LeftLowerArm", "to": "LeftHand", "radius": 0.04, "mass": 1.6, "joint": Joint.HINGE, "range": Vector2(-10, 150), "axis": Vector3.DOWN},
	{"bone": "RightLowerArm", "to": "RightHand", "radius": 0.04, "mass": 1.6, "joint": Joint.HINGE, "range": Vector2(-10, 150), "axis": Vector3.UP},
	{"bone": "LeftUpperLeg", "to": "LeftLowerLeg", "radius": 0.075, "mass": 8.0, "joint": Joint.BALL, "limits": Vector3(100, 60, 70)},
	{"bone": "RightUpperLeg", "to": "RightLowerLeg", "radius": 0.075, "mass": 8.0, "joint": Joint.BALL, "limits": Vector3(100, 60, 70)},
	{"bone": "LeftLowerLeg", "to": "LeftFoot", "radius": 0.055, "mass": 4.0, "joint": Joint.HINGE, "range": Vector2(-10, 150), "axis": Vector3.RIGHT},
	{"bone": "RightLowerLeg", "to": "RightFoot", "radius": 0.055, "mass": 4.0, "joint": Joint.HINGE, "range": Vector2(-10, 150), "axis": Vector3.RIGHT},
	{"bone": "LeftFoot", "to": "LeftToes", "radius": 0.045, "mass": 1.2, "joint": Joint.BALL, "limits": Vector3(45, 20, 25)},
	{"bone": "RightFoot", "to": "RightToes", "radius": 0.045, "mass": 1.2, "joint": Joint.BALL, "limits": Vector3(45, 20, 25)},
]

const LINEAR_DAMP: float = 0.05
const ANGULAR_DAMP: float = 3.0
const FRICTION: float = 0.9


static func total_mass() -> float:
	var sum: float = 0.0
	for body: Dictionary in BODIES:
		sum += float(body["mass"])
	return sum


## Creates the simulator with its bodies under `skeleton`. Nothing simulates until
## `physical_bones_start_simulation()` is called on the result.
static func build(skeleton: Skeleton3D) -> PhysicalBoneSimulator3D:
	var simulator := PhysicalBoneSimulator3D.new()
	simulator.name = "Ragdoll"
	skeleton.add_child(simulator)
	for body: Dictionary in BODIES:
		var bone: int = skeleton.find_bone(body["bone"])
		if bone < 0:
			push_warning("UnitRagdoll: bone %s missing" % body["bone"])
			continue
		var physical := PhysicalBone3D.new()
		physical.name = "PB_%s" % body["bone"]
		physical.bone_name = body["bone"]
		var length: float = body_length(skeleton, bone, body)
		var shape := CollisionShape3D.new()
		if body.has("box"):
			var box := BoxShape3D.new()
			box.size = body["box"]
			shape.shape = box
		elif body.get("sphere", false):
			var ball := SphereShape3D.new()
			ball.radius = float(body["radius"])
			shape.shape = ball
		else:
			var capsule := CapsuleShape3D.new()
			capsule.radius = float(body["radius"])
			capsule.height = maxf(length, 2.0 * capsule.radius + 0.01)
			shape.shape = capsule
		physical.add_child(shape)
		simulator.add_child(physical)
		shape.owner = null
		physical.body_offset = Transform3D(Basis.IDENTITY, Vector3(0.0, length * 0.5, 0.0))
		physical.joint_offset = Transform3D.IDENTITY
		physical.mass = float(body["mass"])
		physical.friction = FRICTION
		physical.bounce = 0.0
		physical.linear_damp = LINEAR_DAMP
		physical.angular_damp = ANGULAR_DAMP
		physical.can_sleep = true
		physical.collision_layer = LAYER_RAGDOLL
		physical.collision_mask = MASK_WORLD
		_configure_joint(physical, skeleton, bone, body)
	return simulator


## Length of a body along its bone (to the child bone), or the table's own length.
static func body_length(skeleton: Skeleton3D, bone: int, body: Dictionary) -> float:
	if body.has("length"):
		return float(body["length"])
	var child: int = skeleton.find_bone(body["to"])
	if child < 0:
		return 0.2
	var here: Vector3 = skeleton.get_bone_global_rest(bone).origin
	return here.distance_to(skeleton.get_bone_global_rest(child).origin)


static func _configure_joint(physical: PhysicalBone3D, skeleton: Skeleton3D, bone: int, body: Dictionary) -> void:
	var kind: int = body["joint"]
	if kind == Joint.ROOT:
		physical.joint_type = PhysicalBone3D.JOINT_TYPE_NONE
		return
	physical.joint_type = PhysicalBone3D.JOINT_TYPE_6DOF
	# Translations locked on every axis.
	for axis: String in ["x", "y", "z"]:
		physical.set("joint_constraints/%s/linear_limit_enabled" % axis, true)
		physical.set("joint_constraints/%s/linear_limit_upper" % axis, 0.0)
		physical.set("joint_constraints/%s/linear_limit_lower" % axis, 0.0)
	var limits: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	if kind == Joint.BALL:
		var swing: Vector3 = body["limits"]
		limits[0] = Vector2(-swing.x, swing.x)
		limits[1] = Vector2(-swing.y, swing.y)
		limits[2] = Vector2(-swing.z, swing.z)
	else:
		# Hinge: find which bone-local axis carries the natural flexion axis.
		var basis: Basis = skeleton.get_bone_global_rest(bone).basis
		var local_axis: Vector3 = basis.inverse() * (body["axis"] as Vector3)
		var index: int = local_axis.abs().max_axis_index()
		var range: Vector2 = body["range"]
		limits[index] = range if local_axis[index] > 0.0 else Vector2(-range.y, -range.x)
	var names: Array[String] = ["x", "y", "z"]
	for i in 3:
		var n: String = names[i]
		physical.set("joint_constraints/%s/angular_limit_enabled" % n, true)
		physical.set("joint_constraints/%s/angular_limit_lower" % n, deg_to_rad(limits[i].x))
		physical.set("joint_constraints/%s/angular_limit_upper" % n, deg_to_rad(limits[i].y))
