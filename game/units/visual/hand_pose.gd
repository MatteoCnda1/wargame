class_name HandPose
extends RefCounted
## The fingers of one hand of a mannequin: poses them from the curls of a `HandPoseProfile` and tells where the tips and the points
## that hold the arrow and the string are (forward kinematics of the finger bones from their rest pose, in the frame of the hand bone,
## so that the wrist can be placed from them before the arm is solved). Presentation only.

## The bones of the hand, in the order of the curls: thumb (metacarpal, proximal, distal), then index, middle, ring and little
## (proximal, intermediate, distal).
const BONES: PackedStringArray = ["ThumbMetacarpal", "ThumbProximal", "ThumbDistal", "IndexProximal", "IndexIntermediate", "IndexDistal",
		"MiddleProximal", "MiddleIntermediate", "MiddleDistal", "RingProximal", "RingIntermediate", "RingDistal",
		"LittleProximal", "LittleIntermediate", "LittleDistal"]
## Index in `BONES` of the first bone of each finger.
const THUMB: int = 0
const INDEX: int = 3
const MIDDLE: int = 6
const RING: int = 9
const LITTLE: int = 12
const FINGER_LENGTH_FALLBACK: float = 0.03

var _skeleton: Skeleton3D
var _ids: PackedInt32Array = PackedInt32Array()
var _rest: Array[Transform3D] = []
## Where the tip of each finger is in the frame of its distal bone.
var _tip_offset: Array[Vector3] = []
## key -> the rotations of the bones of a fixed pose (`apply_fixed`).
var _fixed: Dictionary = {}


func setup(skeleton: Skeleton3D, side: String) -> void:
	_skeleton = skeleton
	for bone_name: String in BONES:
		var bone: int = skeleton.find_bone(side + bone_name)
		_ids.append(bone)
		_rest.append(skeleton.get_bone_rest(bone) if bone >= 0 else Transform3D.IDENTITY)
	for finger: int in [THUMB, INDEX, MIDDLE, RING, LITTLE]:
		var distal: int = _ids[finger + 2]
		var children: PackedInt32Array = skeleton.get_bone_children(distal) if distal >= 0 else PackedInt32Array()
		_tip_offset.append(skeleton.get_bone_rest(children[0]).origin if children.size() > 0 else Vector3(0.0, FINGER_LENGTH_FALLBACK, 0.0))


@warning_ignore("integer_division")
func _finger_number(first: int) -> int:
	return first / 3


func is_ready() -> bool:
	return not _ids.is_empty() and not _ids.has(-1)


## The pose rotation of bone number `index` of `BONES` for `curl` (Euler degrees from its rest pose).
func _rotation(index: int, curl: Vector3) -> Quaternion:
	return _rest[index].basis.get_rotation_quaternion() * Quaternion.from_euler(curl * (PI / 180.0))


## The three bones of the finger starting at `first` (an index of `BONES`) in the frame of the hand bone, for `curls`: the transforms of
## the proximal, intermediate and distal bones.
func chain(first: int, curls: PackedVector3Array) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var t := Transform3D.IDENTITY
	for i: int in 3:
		t = t * Transform3D(Basis(_rotation(first + i, curls[first + i])), _rest[first + i].origin)
		out.append(t)
	return out


## The tip of the finger starting at `first`, in the frame of the hand bone.
func tip(first: int, curls: PackedVector3Array) -> Vector3:
	var bones: Array[Transform3D] = chain(first, curls)
	return bones[2] * _tip_offset[_finger_number(first)]


## Where the thumb and the index meet when they hold the nock of an arrow (middle of the two tips), in the frame of the hand bone.
func pinch_point(curls: PackedVector3Array) -> Vector3:
	return (tip(THUMB, curls) + tip(INDEX, curls)) * 0.5


## Where the string lies on the finger starting at `first` (index or middle): on the palm side of its distal bone, in the frame of the hand bone.
func contact(first: int, curls: PackedVector3Array, profile: HandPoseProfile) -> Vector3:
	var bones: Array[Transform3D] = chain(first, curls)
	return bones[2] * (_tip_offset[_finger_number(first)] * profile.hook_along + Vector3(0.0, 0.0, profile.hook_inside))


## Where the string lies in the hook, between the index and the middle finger (where the nock is), in the frame of the hand bone.
func hook_point(curls: PackedVector3Array, profile: HandPoseProfile) -> Vector3:
	return (contact(INDEX, curls, profile) + contact(MIDDLE, curls, profile)) * 0.5


## Puts the fingers in the pose `curls` by `weight` (1 = all the way, from the pose they have now: the grip of the sword hand).
func apply(curls: PackedVector3Array, weight: float) -> void:
	if not is_ready() or curls.size() != BONES.size():
		return
	for i: int in BONES.size():
		var wanted: Quaternion = _rotation(i, curls[i])
		_skeleton.set_bone_pose_rotation(_ids[i], wanted if weight >= 0.999 else _skeleton.get_bone_pose_rotation(_ids[i]).slerp(wanted, weight))


## `apply` for a pose that never changes (the grip of a sword or of a shield): the rotations of the bones are worked out once per `key`.
func apply_fixed(key: StringName, curls: PackedVector3Array) -> void:
	if not is_ready() or curls.size() != BONES.size():
		return
	if not _fixed.has(key):
		var wanted: Array[Quaternion] = []
		for i: int in BONES.size():
			wanted.append(_rotation(i, curls[i]))
		_fixed[key] = wanted
	var rotations: Array[Quaternion] = _fixed[key]
	for i: int in BONES.size():
		_skeleton.set_bone_pose_rotation(_ids[i], rotations[i])


## The tip of the finger starting at `first` in the world, from the pose the skeleton has now.
func tip_in_world(first: int) -> Vector3:
	var distal: Transform3D = _skeleton.global_transform * _skeleton.get_bone_global_pose(_ids[first + 2])
	return distal * _tip_offset[_finger_number(first)]
