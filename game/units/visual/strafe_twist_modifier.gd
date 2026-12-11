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


func _process_modification() -> void:
	if absf(twist) < 0.001:
		return
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null:
		return
	var hips: int = skeleton.find_bone("Hips")
	if hips < 0:
		return
	var yaw := Quaternion(Vector3.UP, twist)
	skeleton.set_bone_pose_rotation(hips, yaw * skeleton.get_bone_pose_rotation(hips))
	var share: float = -twist * spine_counter / float(SPINE_BONES.size())
	var counter := Quaternion(Vector3.UP, share)
	for bone_name: String in SPINE_BONES:
		var bone: int = skeleton.find_bone(bone_name)
		if bone >= 0:
			skeleton.set_bone_pose_rotation(bone, counter * skeleton.get_bone_pose_rotation(bone))
