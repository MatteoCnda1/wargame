class_name StrafeTwistModifier
extends SkeletonModifier3D
## Turns the pelvis (and so the legs) towards the direction of travel while the torso keeps
## facing the look direction. The locomotion clips only walk forward: this is what makes
## sideways and diagonal movement read as strafing instead of a moonwalk.
## Works on the humanoid profile bones, in the skeleton's own frame (up = +Y).

## Pelvis yaw in radians about the skeleton's up axis. The glTF model faces +Z, so positive
## turns towards +X, which is the model's LEFT.
var twist: float = 0.0
## Share of the twist taken back over Spine, Chest and UpperChest (1.0 keeps the torso straight).
var spine_counter: float = 1.0

const SPINE_BONES: PackedStringArray = ["Spine", "Chest", "UpperChest"]

# Bone indices, looked up once (find_bone is a string search).
var _hips: int = -1
var _spine: PackedInt32Array = PackedInt32Array()
var _resolved_for: Skeleton3D


func _process_modification() -> void:
	if absf(twist) < 0.001:
		return
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null:
		return
	if _resolved_for != skeleton:
		_resolve(skeleton)
	if _hips < 0:
		return
	skeleton.set_bone_pose_rotation(_hips, Quaternion(Vector3.UP, twist) * skeleton.get_bone_pose_rotation(_hips))
	var counter := Quaternion(Vector3.UP, -twist * spine_counter / float(SPINE_BONES.size()))
	for bone: int in _spine:
		skeleton.set_bone_pose_rotation(bone, counter * skeleton.get_bone_pose_rotation(bone))


func _resolve(skeleton: Skeleton3D) -> void:
	_resolved_for = skeleton
	_hips = skeleton.find_bone("Hips")
	_spine = PackedInt32Array()
	for bone_name: String in SPINE_BONES:
		var bone: int = skeleton.find_bone(bone_name)
		if bone >= 0:
			_spine.append(bone)
