class_name RangedView
extends Node3D
## What a bow or a crossbow looks like in the hands of a mannequin (greybox models and poses, provisional): the bow
## with its string drawn by the tension, the arrow on the string, the crossbow with its bolt and its winding, the
## quiver on the back, and the two arms put on them with ArmReach (the same two-bone solve as the first person view).
##
## Presentation only. The pose is composed from the state of UnitRanged (`tension`, `state`, `aim_offset`, the look
## angles of the unit), whatever the camera, in first and in third person alike: the same unit looks the same from
## every side. The simulation never reads anything of it: the point an arrow leaves from comes from the eye height of
## UnitStats (UnitRanged.muzzle_point), the blade or string points never come from a bone or from these nodes
## (docs/TECH.md 5.6). The models are made when a unit first takes a ranged weapon in the hands: a unit that never
## does pays one empty node.
##
## Model frame (bow and crossbow): x right, y up, the arrow flies towards -Z, the archer is at +Z.

const WOOD := Color(0.42, 0.27, 0.14)
const DARK_WOOD := Color(0.26, 0.17, 0.09)
const STRING := Color(0.86, 0.82, 0.7)
const STEEL := Color(0.62, 0.64, 0.68)
const LEATHER := Color(0.3, 0.2, 0.12)
const FLETCHING := Color(0.8, 0.8, 0.75)

## The bow, in the frame of the look direction (x right, y up, -z forward), relative to the eye. The string hand
## draws to the ANCHOR, under the chin, on the line of the arrow; the riser is `ARROW_SIDE` to the right of that
## line (a right handed archer shoots the arrow on the left side of the bow, as seen from behind), the bow hand grips the
## handle `GRIP_BELOW_REST` under the rest on which the arrow lies. Where the arrow leaves is in the .tres
## (`muzzle_offset`, the same line): the simulation never reads this.
const ANCHOR := Vector3(0.02, -0.11, -0.01)
const ARROW_SIDE := 0.03
const GRIP_BELOW_REST := 0.055
## The bow hand is a hammer grip: forearm pointing forward, thumb up along the handle, palm turned to the right, fingers
## curled round the handle (the hand bone frame in the frame of the bow: x -> down, y (the fingers) -> forward, z (the
## palm) -> right). The mannequin hand is modelled with the fingers up and a loose curl: the middle finger bones
## (knuckle, middle, tip) and the wrist enclose the hollow of the fist at `FIST_CENTRE` in the frame of the hand bone,
## and that point is what must sit on the handle, so the wrist ends up 9 cm behind the handle and 2 cm to its left.
const FIST_BASIS := Basis(Vector3(0.0, -1.0, 0.0), Vector3(0.0, 0.0, -1.0), Vector3(1.0, 0.0, 0.0))
const FIST_CENTRE := Vector3(0.0, 0.088, 0.024)
## The arm of the mannequin must reach the fist: it can be this share of its length (the collar helps with the rest).
const ARM_REACH_SHARE := 0.97
## The shortest draw the bow hand lets the string hand do (the archer aiming up or down cannot extend the arm as far).
const MIN_DRAW_LENGTH := 0.3
## The string hand holds the arrow by the nock between the thumb and the index while the arrow is taken from the bag and put on the string, then
## hooks the string with the index, the middle finger and the ring finger (the Mediterranean grip of the medieval archers) from the tension
## to the loose, then opens: the poses of the fingers are `HandPoseProfile`, the wrist is held straight on the forearm (`ArmReach.reach`,
## `grip`) and put where the point of the hand that holds (the nock between the fingertips, the string in the hook) meets the arrow or the string.
## The fingers close on the arrow from this share of the nocking: the hand is at the bag at 0.3.
const PINCH_FROM_PROGRESS := 0.2
## The most the hand turns in a tick (degrees): the elbow can swing the forearm much faster in the first ticks after the loose (60 degrees and more).
const HAND_TURN_PER_TICK := 30.0
## The time the hand takes to roll from the string to the arm hanging, and back (s).
const REST_ROLL_SECONDS := 0.2
enum FingerPose { RELAXED, PINCH, HOOK, OPEN }
## The elbow of the string arm at full draw is about level with the arrow, a little above its line, and in line with it.
const ELBOW_ABOVE_ARROW := 0.02
## The most the elbow turns round the line shoulder-hand in a tick (degrees): half a turn takes 30 ticks, about the third of a draw.
const ELBOW_TURN_PER_TICK := 6.0
## ... and at least this far behind the nock at full draw when the arm lets it (less before: the elbow in front of the nock folds
## the arm across the face, but asking for it while the hand is still forward would lift the elbow above the shoulder).
const ELBOW_BEHIND_NOCK := 0.28
const LIMB_HALF_LENGTH := 0.68
const BRACE := 0.17
const DRAW_LENGTH := 0.45
const ARROW_LENGTH := 0.8
## The arrow bag on the right hip (frame of the body: x right, y up, -z forward): its mouth, and the hand at rest.
const BAG_CENTRE := Vector3(0.24, 0.86, 0.05)
const BAG_MOUTH := Vector3(0.24, 1.04, 0.05)
const HAND_REST := Vector3(0.27, 0.9, -0.12)
## Where the spine is (z in the frame of the unit): what the quiver and the hand at rest turn about.
const SPINE_Z := 0.065
## The bow comes up to the aim once the string is this far drawn (the first third of the draw is made with the bow low).
const RAISE_FROM_TENSION := 0.3
## The hand that has let go of the string goes back and out this far (frame of the bow) in the first ticks of the loose.
const LOOSE_RECOIL := Vector3(0.12, -0.02, 0.1)
const LOOSE_RECOIL_TICKS := 8
## ... then the elbow goes from that bend to the one of the arm hanging in this many ticks.
const HINT_RETURN_TICKS := 30
## Where the hand lifts the arrow to before laying it on the rest, relative to the nock point (bow frame).
const NOCK_LIFT := Vector3(0.06, 0.14, 0.12)
const CROSSBOW_ANCHOR := Vector3(0.08, -0.27, -0.32)
const CROSSBOW_ANCHOR_AIMED := Vector3(0.05, -0.24, -0.3)

var _visual: UnitVisual
var _skeleton: Skeleton3D
var _unit: Unit
var _built: bool = false
## The bend of the string arm of the last tick while the string is drawn (world direction across the line shoulder-hand), or zero.
var _elbow_pole: Vector3 = Vector3.ZERO
## 0..1: how far the collar of the string arm has gone to its low swing (`BodyTurnProfile.string_collar_*`).
var _string_collar: float = 0.0
## 1 = the bow is up on the line of the aim, 0 = carried low (nocking, bow down): see `RangedWeaponData.nock_drop`.
var _raised: float = 1.0
## The angle the trunk is turned by now (radians, as for `UnitVisual.turn_body`).
var _turn_angle: float = 0.0
## 1 while the unit lives, then 0 over `BodyTurnProfile.death_return_seconds` after its death (the trunk goes back along the death clip).
var _death_fade: float = 1.0
var _weight: float = 0.0
var _draw_blend: float = 0.0
var _reload_pose: float = 0.0
var _bow: Node3D
var _crossbow: Node3D
var _quiver: Node3D
var _right_hand: Vector3 = Vector3.ZERO
var _right_hand_known: bool = false
## The fingers of the string hand: the curls they have now (`HandPoseProfile`, one per bone of `HandPose.BONES`), how far they are in the pinch and
## in the hook, the point of the hand that holds (frame of the hand bone; `_right_hand` is where that point is wanted) and the hand itself.
var _hand: HandPose
var _fingers: PackedVector3Array = PackedVector3Array()
var _pinch_weight: float = 0.0
var _hook_weight: float = 0.0
var _grip_local: Vector3 = Vector3.ZERO
## The basis the hand bone ended with at the last pose (world): where the solve of the next starts from (the hand changes little in a tick).
var _hand_basis: Basis = Basis.IDENTITY
var _hand_basis_known: bool = false
## The bend of the string arm at the last tick the string was held (frame of the bow): the elbow keeps it while the hand flies back after the loose.
var _string_hint: Vector3 = Vector3(0.6, -0.2, 0.4)
## 0..1: how far the hand has gone from the roll of the string (the index side up) to the roll of the arm hanging (the index side to the front).
var _rest_roll: float = 1.0
var _hand_profile: HandPoseProfile = preload("res://game/data/visual/hand_pose_profile.tres")
var _arm_length: float = 0.0
## The draw length of the last pose of the bow (tests, renders): DRAW_LENGTH, or less when the arm cannot reach.
var draw_length: float = DRAW_LENGTH
## World shapes of the bow and arrow as last posed (tests: no hand through them): limb segments, arrow [tail, head].
var shapes: Dictionary = {}
var _limbs: Array[MeshInstance3D] = []
var _string_parts: Array[MeshInstance3D] = []
var _arrow: Node3D
var _arrow_shaft: MeshInstance3D
var _stock: MeshInstance3D
var _prod: MeshInstance3D
var _bolt: Node3D
var _bolt_shaft: MeshInstance3D
var _bolt_string: Array[MeshInstance3D] = []
var _materials: Dictionary = {}
var _melee_shown: bool = true
var _posed_data: RangedWeaponData
var _turn_profile: BodyTurnProfile = preload("res://game/data/visual/body_turn_profile.tres")


func setup(visual: UnitVisual, skeleton: Skeleton3D) -> void:
	_visual = visual
	_skeleton = skeleton
	_hand = HandPose.new()
	_hand.setup(skeleton, "Right")
	_fingers = _hand_profile.relaxed.duplicate()
	top_level = true
	name = "RangedView"


func bind(unit: Unit) -> void:
	_unit = unit
	_posed_data = null
	_string_collar = 0.0
	_raised = 1.0
	_weight = 0.0
	_draw_blend = 0.0
	_reload_pose = 0.0


func unbind() -> void:
	_unit = null


func is_posing() -> bool:
	return _weight > 0.001


## Whether the arms are in the hands of the ranged pose (the first person sword and shield pose stands aside).
func wants_arms() -> bool:
	return _unit != null and (_unit.equipment.is_ranged_active() or _weight > 0.001) and not _unit.is_dead


func on_died() -> void:
	visible = false
	_weight = 0.0


## Poses the arms and places the models for this tick. Call after the animation has been evaluated.
func update(delta: float) -> void:
	if _unit == null or not is_instance_valid(_unit):
		return
	var data := _unit.equipment.active_ranged()
	var alive := not _unit.is_dead
	_follow_stance(alive, delta)
	var want := 1.0 if (data != null and alive) else 0.0
	_weight = move_toward(_weight, want, delta / 0.18)
	var slot := _unit.equipment.slot
	var melee := slot == Unit.WeaponSlot.SWORD
	if melee != _melee_shown:
		_melee_shown = melee
		_visual.set_melee_gear_visible(melee)
	if data == null and _weight <= 0.001:
		_hand_basis_known = false
		_visual.pole_memory.clear()
		_raised = 1.0
		_string_collar = 0.0
		if _built:
			visible = false
		return
	if not _built:
		_build()
	visible = alive
	var show_bow := slot == Unit.WeaponSlot.BOW
	var show_crossbow := slot == Unit.WeaponSlot.CROSSBOW
	_bow.visible = show_bow
	_crossbow.visible = show_crossbow
	_quiver.visible = (show_bow or show_crossbow) and alive
	_place_quiver()
	if data != null:
		_posed_data = data
	else:
		data = _posed_data # the weapon was put away: the arms leave the pose it had
	if _weight <= 0.001 or not alive or data == null:
		return
	var ranged := _unit.ranged
	_visual.clearance_push = data.hand_push_limit
	var yaw := _unit.look_yaw + ranged.aim_offset.x
	var pitch := ranged.weapon_pitch(data) + ranged.aim_offset.y
	var basis := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	var eye := ranged.eye_point()
	# The bow is carried low while the arrow is taken and nocked, and comes up to the aim when the draw starts.
	if data.is_crossbow():
		_raised = 1.0
	else:
		var up := ranged.state != UnitRanged.State.NOCKING and (ranged.nocked or ranged.is_aiming) \
				and (ranged.state != UnitRanged.State.DRAWING or ranged.tension >= RAISE_FROM_TENSION)
		_raised = move_toward(_raised, 1.0 if up else 0.0, delta / data.raise_seconds)
		var low := smoothstep(0.0, 1.0, 1.0 - _raised)
		if low > 0.0:
			var low_basis := Basis.from_euler(Vector3(deg_to_rad(data.nock_pitch_degrees), yaw, 0.0))
			basis = Basis(Quaternion(basis).slerp(Quaternion(low_basis), low))
			eye += Vector3(0.0, -data.nock_drop * low, 0.0) + Basis.from_euler(Vector3(0.0, yaw, 0.0)) * Vector3(0.0, 0.0, data.nock_back * low)
	var lean := clampf(ranged.weapon_pitch(data) * data.aim_lean_per_pitch, -deg_to_rad(data.aim_lean_max_degrees), deg_to_rad(data.aim_lean_max_degrees)) * smoothstep(0.0, 1.0, _raised)
	_visual.lean_torso(Basis.from_euler(Vector3(0.0, yaw, 0.0)).x, lean * _weight)
	var left_hand: Vector3
	var right_hand: Vector3
	var left_basis := basis
	var right_basis := basis
	var right_grip: Array = []
	var right_hint := Vector3(0.7, 0.1, 0.5)
	var left_hint := Vector3(-0.5, -0.8, 0.2)
	if data != null and data.is_crossbow():
		var reloading := ranged.state == UnitRanged.State.RELOADING or ranged.state == UnitRanged.State.EMPTY
		_reload_pose = move_toward(_reload_pose, 1.0 if reloading else 0.0, delta / 0.25)
		var anchor_local := CROSSBOW_ANCHOR_AIMED if ranged.is_aiming else CROSSBOW_ANCHOR
		var tilt := Basis(Vector3.RIGHT, deg_to_rad(-58.0) * _reload_pose)
		var frame := basis * tilt
		var anchor := eye + basis * (anchor_local + Vector3(0.0, -0.1, 0.12) * _reload_pose)
		if ranged.state == UnitRanged.State.LOOSING:
			anchor += basis * Vector3(0.0, 0.01, 0.04) * exp(-float(ranged.ticks_since_loose) / 5.0)
		_crossbow.global_transform = Transform3D(frame, anchor)
		left_hand = anchor + frame * Vector3(-0.02, -0.04, -0.34)
		right_hand = anchor + frame * Vector3(0.0, -0.07, 0.14)
		if ranged.state == UnitRanged.State.RELOADING:
			right_hand += frame * Vector3(0.0, 0.05 * sin(ranged.reload_progress() * TAU * 9.0), 0.02 * cos(ranged.reload_progress() * TAU * 9.0))
		left_basis = frame
		right_basis = frame
		_pose_crossbow(ranged)
	else:
		var drawing := ranged.state == UnitRanged.State.DRAWING or ranged.state == UnitRanged.State.HELD
		var tension := ranged.tension if drawing else 0.0
		var kick := exp(-float(ranged.ticks_since_loose) / 6.0)
		# The bow: its centre (the rest) is placed so that the nock, at full draw, is at the anchor on the face.
		# When the arm cannot reach the handle (aiming high or low, the torso leans only a little) it is the bow that
		# comes back to the hand: the draw gets shorter, the nock still reaches the anchor at full tension.
		left_basis = basis * FIST_BASIS
		var fist_to_wrist: Vector3 = -(left_basis * FIST_CENTRE) + basis * Vector3(0.0, -GRIP_BELOW_REST, 0.0)
		draw_length = _reachable_draw_length(eye, basis, fist_to_wrist)
		var origin_local := ANCHOR + Vector3(ARROW_SIDE, 0.0, -(BRACE + draw_length))
		var origin := eye + basis * (origin_local + Vector3(0.0, 0.0, 0.03 * kick))
		_bow.global_transform = Transform3D(basis, origin)
		var nock_distance := BRACE + draw_length * tension
		var nock := origin + basis * Vector3(-ARROW_SIDE, 0.0, nock_distance)
		# The bow hand closes on the handle under the arrow rest: its fist (not its wrist) is on the handle.
		left_hand = origin + fist_to_wrist
		var body := _unit.global_transform
		var arrow_tail := nock
		var arrow_dir := -basis.z
		var string_hand := nock
		var wanted_right: Vector3
		var finger_pose := FingerPose.RELAXED
		var frozen_grip := false
		var string_drawn := false
		var have_arrow := ranged.nocked
		if ranged.state == UnitRanged.State.NOCKING:
			var p := ranged.nock_progress()
			var bag_mouth: Vector3 = _turned(body, BAG_MOUTH, _turn_profile.quiver_share)
			var rest_hand: Vector3 = _turned(body, HAND_REST, _turn_profile.rest_hand_share)
			var lift: Vector3 = nock + basis * NOCK_LIFT
			have_arrow = p > 0.3
			if p < 0.3:
				wanted_right = rest_hand.lerp(bag_mouth, smoothstep(0.0, 1.0, p / 0.3))
				arrow_tail = wanted_right
				arrow_dir = (body.basis * Vector3(0.0, 1.0, -0.15)).normalized()
			elif p < 0.62:
				var u := smoothstep(0.0, 1.0, (p - 0.3) / 0.32)
				wanted_right = bag_mouth.lerp(lift, u)
				arrow_tail = wanted_right
				var carried: Vector3 = (body.basis * Vector3(0.0, 1.0, -0.15)).normalized()
				arrow_dir = carried.slerp(-basis.z, u).normalized()
			else:
				var u := smoothstep(0.0, 1.0, (p - 0.62) / 0.38)
				wanted_right = lift.lerp(string_hand, u)
				arrow_tail = lift.lerp(nock, u)
				arrow_dir = -basis.z
			right_hint = Vector3(0.5, -0.3 + 0.3 * smoothstep(0.0, 1.0, p), 0.3)
			finger_pose = FingerPose.PINCH if p >= PINCH_FROM_PROGRESS else FingerPose.RELAXED
		elif ranged.nocked:
			wanted_right = string_hand
			string_drawn = true
			finger_pose = FingerPose.HOOK
		elif ranged.state == UnitRanged.State.LOOSING and ranged.ticks_since_loose < LOOSE_RECOIL_TICKS:
			# The string is let go: the hand goes back along the line of the arrow and out to the right (it does not cut across the
			# face and the chest on its way down to the hip).
			var full_hand: Vector3 = origin + basis * Vector3(-ARROW_SIDE, 0.0, BRACE + draw_length)
			wanted_right = full_hand + basis * LOOSE_RECOIL
			right_hint = _string_hint # the elbow stays where it was while the hand flies back (the forearm would swing 60 degrees in a tick)
			finger_pose = FingerPose.OPEN
			frozen_grip = true # the hand goes back with the point it held the string by: the wrist does not jump
		else:
			wanted_right = _turned(body, HAND_REST, _turn_profile.rest_hand_share)
			right_hint = Vector3(0.6, -0.5, 0.2)
			if ranged.ticks_since_loose < LOOSE_RECOIL_TICKS + HINT_RETURN_TICKS:
				right_hint = _string_hint.lerp(right_hint, smoothstep(0.0, 1.0, float(ranged.ticks_since_loose - LOOSE_RECOIL_TICKS) / float(HINT_RETURN_TICKS)))
			if ranged.ticks_since_loose < _hand_profile.open_ticks:
				finger_pose = FingerPose.OPEN
		# The hand follows the wanted place at a high rate (the changes of state are smooth, the nocking is exact).
		_advance_fingers(finger_pose, delta)
		var wanted_grip: Vector3 = _grip_local if frozen_grip else _pinch_weight * _hand.pinch_point(_fingers) + _hook_weight * _hand.hook_point(_fingers, _hand_profile)
		if not _right_hand_known or _weight < 0.5:
			_right_hand = wanted_right
			_grip_local = wanted_grip
			_right_hand_known = true
		else:
			# The hand follows the wanted place at a high rate; once it is hooked on the string it is the string.
			var follow: float = 1.0 if (string_drawn and _hook_weight > 0.9) else 1.0 - exp(-delta * 30.0)
			_right_hand = _right_hand.lerp(wanted_right, follow)
			_grip_local = _grip_local.lerp(wanted_grip, follow)
		if ranged.state == UnitRanged.State.NOCKING:
			arrow_tail = _right_hand # the arrow is held by the nock: it goes where the hand holds it
		# The hand is held straight on the forearm, its index side along the string (the bow frame's vertical: the palm then faces left, to the
		# face, the neck, the thigh) and, once the arm hangs again, towards the front: the wrist is where that puts the point that holds at
		# `_right_hand` (the first guess of the solve, which settles it: `ArmReach.reach`).
		_rest_roll = lerpf(_rest_roll, 1.0 if finger_pose == FingerPose.RELAXED or (finger_pose == FingerPose.OPEN and not frozen_grip) else 0.0, 1.0 - exp(-delta / REST_ROLL_SECONDS))
		var across: Vector3 = (basis * Vector3.UP).lerp(body.basis * Vector3.FORWARD, _rest_roll).normalized()
		var along_forearm: Vector3 = -basis.z if (_pinch_weight + _hook_weight) > 0.5 else (body.basis * Vector3(0.1, -1.0, -0.3)).normalized()
		right_basis = _hand_basis if _hand_basis_known else ArmReach.straight_hand(along_forearm, across, basis)
		right_hand = _right_hand - right_basis * _grip_local
		right_grip = [_grip_local, _right_hand, across]
		if _hand_basis_known:
			right_grip.append_array([_hand_basis, deg_to_rad(HAND_TURN_PER_TICK) * delta * 60.0])
		# The collar of the string arm stays low from the bag to the string (side on, the high swing of the default would carry the
		# shoulder across the chest).
		var low_collar: bool = string_drawn or (data.stance_turn_degrees > 0.0 and ranged.state == UnitRanged.State.NOCKING)
		_string_collar = move_toward(_string_collar, 1.0 if low_collar else 0.0, delta / _turn_profile.collar_blend_seconds)
		if string_drawn:
			right_hint = _string_elbow_hint(basis, nock, right_hand, tension)
			_string_hint = right_hint
		else:
			_elbow_pole = Vector3.ZERO
		_pose_bow(tension, nock_distance, have_arrow, arrow_tail, arrow_dir)
	var to_model := _skeleton.global_transform.affine_inverse()
	var weight := _weight
	_visual.pose_arm("Left", left_hand, left_basis, -1.0, basis, weight, to_model, left_hint)
	_visual.pose_arm("Right", right_hand, right_basis, 1.0, basis, weight, to_model, right_hint, _right_collar(), true, right_grip)
	if not data.is_crossbow() and _hand != null:
		_visual.pose_fingers(_hand, _fingers, weight)
	if not right_grip.is_empty():
		_hand_basis = _skeleton.global_transform.basis * _skeleton.get_bone_global_pose(_skeleton.find_bone("RightHand")).basis
		_hand_basis_known = weight >= 0.5
	else:
		_hand_basis_known = false


## The fingers go to the pose of `pose` (the curls of `_hand_profile`) with the time of that pose.
func _advance_fingers(pose: FingerPose, delta: float) -> void:
	var curls: PackedVector3Array
	var seconds: float
	match pose:
		FingerPose.PINCH:
			curls = _hand_profile.pinch
			seconds = _hand_profile.pinch_seconds
		FingerPose.HOOK:
			curls = _hand_profile.hook
			seconds = _hand_profile.hook_seconds
		FingerPose.OPEN:
			curls = _hand_profile.open
			seconds = _hand_profile.open_seconds
		_:
			curls = _hand_profile.relaxed
			seconds = _hand_profile.relax_seconds
	var follow: float = 1.0 - exp(-delta / seconds) if _weight >= 0.5 else 1.0
	for i: int in _fingers.size():
		_fingers[i] = _fingers[i].lerp(curls[i], follow)
	_pinch_weight = lerpf(_pinch_weight, 1.0 if pose == FingerPose.PINCH else 0.0, follow)
	_hook_weight = lerpf(_hook_weight, 1.0 if pose == FingerPose.HOOK else 0.0, follow)


## The direction the solver bends the string arm towards (frame of the bow; always across the line shoulder-hand). With
## the string back it is the bend that puts the elbow where an archer has it, level with the arrow (`ELBOW_ABOVE_ARROW`
## over its line) and in line with it seen from above, as far behind as the arm allows: the elbow can be anywhere on the circle
## round the line shoulder-hand, and the point of that circle nearest to the line of the arrow is taken. It is mixed with the
## natural bend (the elbow out and down) by the tension: the elbow goes back with the hand, no sudden change.
func _string_elbow_hint(basis: Basis, nock: Vector3, hand: Vector3, tension: float) -> Vector3:
	var natural := Vector3(0.6, -0.4, 0.2)
	var upper: int = _skeleton.find_bone("RightUpperArm")
	var lower: int = _skeleton.find_bone("RightLowerArm")
	var wrist: int = _skeleton.find_bone("RightHand")
	if upper < 0 or lower < 0 or wrist < 0:
		return natural
	var to_world: Transform3D = _skeleton.global_transform
	var shoulder: Vector3 = _visual.shoulder_after_reach("Right", hand, _right_collar())
	var elbow: Vector3 = to_world * _skeleton.get_bone_global_pose(lower).origin
	var l1: float = shoulder.distance_to(elbow)
	var l2: float = elbow.distance_to(to_world * _skeleton.get_bone_global_pose(wrist).origin)
	var axis: Vector3 = hand - shoulder
	var distance: float = clampf(axis.length(), 0.05, l1 + l2 - 0.002)
	if axis.length() < 0.001:
		return natural
	axis = axis.normalized()
	var along: float = (l1 * l1 - l2 * l2 + distance * distance) / (2.0 * distance)
	var radius: float = sqrt(maxf(l1 * l1 - along * along, 0.0))
	var across: Vector3 = axis.cross(Vector3.UP)
	across = across.normalized() if across.length() > 0.1 else axis.cross(Vector3.RIGHT).normalized()
	var across2: Vector3 = axis.cross(across)
	var line_up: Vector3 = basis * Vector3.UP
	var line_right: Vector3 = basis * Vector3.RIGHT
	var line_back: Vector3 = basis * Vector3.BACK
	var natural_pole: Vector3 = basis * natural
	natural_pole = natural_pole - axis * natural_pole.dot(axis)
	natural_pole = natural_pole.normalized() if natural_pole.length() > 0.001 else across
	var share: float = smoothstep(0.0, 1.0, tension)
	# The bend of the last tick is followed (only the points of the circle within `ELBOW_TURN_PER_TICK` of it are looked at):
	# two points of the circle can be about as good, and the elbow must turn round the shoulder, not jump from one to the other.
	var previous: Vector3 = _elbow_pole - axis * _elbow_pole.dot(axis)
	var follow: bool = previous.length() > 0.001
	if follow:
		previous = previous.normalized()
	var best: Vector3 = natural_pole
	var best_cost: float = INF
	for step: int in 72:
		var angle: float = TAU * float(step) / 72.0
		var pole: Vector3 = across * cos(angle) + across2 * sin(angle)
		if follow and pole.dot(previous) < cos(deg_to_rad(ELBOW_TURN_PER_TICK)):
			continue
		var spot: Vector3 = shoulder + axis * along + pole * radius - nock
		var behind: float = spot.dot(line_back)
		var wanted_cost: float = spot.dot(line_right) * spot.dot(line_right) + pow(spot.dot(line_up) - ELBOW_ABOVE_ARROW, 2.0) \
				+ 4.0 * pow(maxf(0.0, ELBOW_BEHIND_NOCK * tension - behind), 2.0)
		# Mixed with the natural bend on the circle itself (not by turning one bend into the other: the way between them may
		# go over the shoulder): the elbow moves from where it hangs to where it is wanted along the nearest points.
		var natural_cost: float = (pole - natural_pole).length_squared() * radius * radius
		var cost: float = share * wanted_cost + (1.0 - share) * natural_cost
		if cost < best_cost:
			best_cost = cost
			best = pole
	_elbow_pole = best
	return basis.inverse() * best


## The swing of the collar of the string arm (share, maximum degrees): the default of the arm solve while the hand is not at the
## string, the low swing of the profile with the string drawn.
func _right_collar() -> Vector2:
	var view: FirstPersonView = _visual.first_person_view
	return Vector2(lerpf(view.collar_share, _turn_profile.string_collar_share, _string_collar),
			lerpf(view.collar_max_degrees, _turn_profile.string_collar_max_degrees, _string_collar))


## Turns the trunk to the angle the SIMULATION gives it (`UnitRanged.stance_angle`, `stance_offset`; the shield on the back, its solid
## and the hit volumes follow the same angle). Presentation only: it reads, it decides nothing. The pose of the unit is evaluated
## once per tick, with the rest of the skeleton, so the angle is the one of the tick.
func _follow_stance(alive: bool, delta: float) -> void:
	# A dead unit is not ticked any more: `stance_angle` is the one of the moment of the death, and it is let back along the clip.
	_death_fade = 1.0 if alive else move_toward(_death_fade, 0.0, delta / _turn_profile.death_return_seconds)
	var angle: float = _unit.ranged.stance_angle() * _death_fade
	_turn_angle = angle
	var offset: Vector3 = _unit.ranged.stance_offset() * _death_fade
	_visual.turn_body(_turn_profile, angle, Basis.from_euler(Vector3(0.0, _unit.look_yaw, 0.0)) * offset)


## The longest draw (up to DRAW_LENGTH) for which the wrist, a fixed `wrist_from_origin` away from the bow centre, stays
## within reach of the shoulder of the bow arm: the centre slides along the line of the arrow.
func _reachable_draw_length(eye: Vector3, basis: Basis, wrist_from_origin: Vector3) -> float:
	var upper: int = _skeleton.find_bone("LeftUpperArm")
	var lower: int = _skeleton.find_bone("LeftLowerArm")
	var hand: int = _skeleton.find_bone("LeftHand")
	if upper < 0 or lower < 0 or hand < 0:
		return DRAW_LENGTH
	if _arm_length <= 0.0:
		var rest_upper: Vector3 = _skeleton.get_bone_global_rest(upper).origin
		_arm_length = rest_upper.distance_to(_skeleton.get_bone_global_rest(lower).origin) + _skeleton.get_bone_global_rest(lower).origin.distance_to(_skeleton.get_bone_global_rest(hand).origin)
		_arm_length *= _skeleton.global_transform.basis.get_scale().x
	var shoulder: Vector3 = _skeleton.global_transform * _skeleton.get_bone_global_pose(upper).origin
	# The wrist at a draw of 0, then moving towards the target by the draw.
	var start: Vector3 = eye + basis * (ANCHOR + Vector3(ARROW_SIDE, 0.0, -BRACE)) + wrist_from_origin - shoulder
	var along: Vector3 = -basis.z
	var reach: float = _arm_length * ARM_REACH_SHARE
	var b: float = along.dot(start)
	var discriminant: float = b * b - start.length_squared() + reach * reach
	var longest: float = -b + sqrt(maxf(discriminant, 0.0))
	return clampf(longest, MIN_DRAW_LENGTH, DRAW_LENGTH)


# --- Models ------------------------------------------------------------------------------------------------

func _material(colour: Color) -> StandardMaterial3D:
	var key := colour.to_html()
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = colour
		material.roughness = 0.85
		_materials[key] = material
	return _materials[key]


func _box(parent: Node3D, colour: Color, size: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(colour)
	mesh_instance.mesh = mesh
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh_instance)
	return mesh_instance


func _build() -> void:
	_built = true
	ProjectileView.of(get_tree()) # the arrows this unit looses are drawn by the shared view
	_bow = Node3D.new()
	_bow.name = "Bow"
	_bow.top_level = true
	add_child(_bow)
	for i: int in 4:
		_limbs.append(_box(_bow, WOOD))
	_limbs[0].mesh.set("material", _material(DARK_WOOD))
	for i: int in 2:
		_string_parts.append(_box(_bow, STRING))
	_arrow = Node3D.new()
	_arrow.name = "Arrow"
	_bow.add_child(_arrow)
	_arrow.top_level = true
	_arrow_shaft = _box(_arrow, WOOD)
	var head := _box(_arrow, STEEL, Vector3(0.022, 0.022, 0.07))
	head.position = Vector3(0.0, 0.0, -0.4)
	var fletch := _box(_arrow, FLETCHING, Vector3(0.05, 0.005, 0.1))
	fletch.position = Vector3(0.0, 0.0, 0.33)
	_crossbow = Node3D.new()
	_crossbow.name = "Crossbow"
	_crossbow.top_level = true
	add_child(_crossbow)
	_stock = _box(_crossbow, DARK_WOOD, Vector3(0.06, 0.08, 0.78))
	_stock.position = Vector3(0.0, -0.02, -0.05)
	_prod = _box(_crossbow, STEEL, Vector3(0.62, 0.03, 0.045))
	_prod.position = Vector3(0.0, 0.03, -0.4)
	_bolt = Node3D.new()
	_bolt.name = "Bolt"
	_crossbow.add_child(_bolt)
	_bolt_shaft = _box(_bolt, WOOD, Vector3(0.016, 0.016, 0.42))
	var bolt_head := _box(_bolt, STEEL, Vector3(0.026, 0.026, 0.06))
	bolt_head.position = Vector3(0.0, 0.0, -0.22)
	_bolt.position = Vector3(0.0, 0.05, -0.2)
	for i: int in 2:
		_bolt_string.append(_box(_crossbow, STRING))
	_quiver = Node3D.new()
	_quiver.name = "Quiver"
	_quiver.top_level = true
	add_child(_quiver)
	# An arrow bag on the hip (a leather bag with the arrows standing out of its mouth), not a quiver on the back.
	var tube := _box(_quiver, LEATHER, Vector3(0.2, 0.3, 0.13))
	tube.position = Vector3.ZERO
	for i: int in 5:
		var shaft := _box(_quiver, FLETCHING, Vector3(0.018, 0.2, 0.018))
		shaft.position = Vector3(-0.06 + 0.03 * i, 0.22, 0.01 * float(i % 2))
	_bow.visible = false
	_crossbow.visible = false
	_quiver.visible = false


func _place_quiver() -> void:
	if not _quiver.visible:
		return
	var body := _unit.global_transform
	var tilt := Basis(Vector3.FORWARD, deg_to_rad(-8.0))
	_quiver.global_transform = Transform3D(body.basis, body * _turned_local(BAG_CENTRE, _turn_profile.quiver_share)) \
			* Transform3D(Basis(Vector3.UP, -_turn_angle * _turn_profile.quiver_share) * tilt, Vector3.ZERO)


## `point` (frame of the unit) turned with the body: about the vertical through the spine by `share` of the angle of the trunk,
## in the frame of the unit.
func _turned_local(point: Vector3, share: float) -> Vector3:
	var pivot := Vector3(0.0, point.y, SPINE_Z)
	return pivot + Basis(Vector3.UP, -_turn_angle * share) * (point - pivot)


## `_turned_local` in the world.
func _turned(body: Transform3D, point: Vector3, share: float) -> Vector3:
	return body * _turned_local(point, share)


## Puts a box mesh of unit size between two points (it is `thickness` wide).
func _segment(part: MeshInstance3D, from: Vector3, to: Vector3, thickness: float) -> void:
	var length := from.distance_to(to)
	if length < 0.0001:
		part.visible = false
		return
	part.visible = true
	var direction := (to - from) / length
	var up := Vector3.UP if absf(direction.y) < 0.98 else Vector3.RIGHT
	var basis := Basis.looking_at(direction, up) * Basis.from_scale(Vector3(thickness, thickness, length))
	part.transform = Transform3D(basis, (from + to) * 0.5)


func _pose_bow(tension: float, nock_distance: float, have_arrow: bool, arrow_tail: Vector3, arrow_dir: Vector3) -> void:
	# The bow frame is the node's own: limbs along y, the archer at +z.
	var tip_z := BRACE + 0.12 * tension
	var mid_z := 0.03 + 0.05 * tension
	var top := Vector3(0.0, LIMB_HALF_LENGTH, tip_z)
	var bottom := Vector3(0.0, -LIMB_HALF_LENGTH, tip_z)
	var top_mid := Vector3(0.0, LIMB_HALF_LENGTH * 0.5, mid_z)
	var bottom_mid := Vector3(0.0, -LIMB_HALF_LENGTH * 0.5, mid_z)
	var origin := Vector3.ZERO
	_segment(_limbs[0], origin, top_mid, 0.045)
	_segment(_limbs[1], top_mid, top, 0.03)
	_segment(_limbs[2], origin, bottom_mid, 0.045)
	_segment(_limbs[3], bottom_mid, bottom, 0.03)
	var nock := Vector3(-ARROW_SIDE, 0.0, nock_distance)
	_segment(_string_parts[0], top, nock, 0.008)
	_segment(_string_parts[1], nock, bottom, 0.008)
	var bow_transform := _bow.global_transform
	_arrow.visible = have_arrow and _unit.ranged.ammo_left() > 0
	shapes = {"limbs": [[bow_transform * origin, bow_transform * top_mid], [bow_transform * top_mid, bow_transform * top],
			[bow_transform * origin, bow_transform * bottom_mid], [bow_transform * bottom_mid, bow_transform * bottom]],
			"string": [[bow_transform * top, bow_transform * nock], [bow_transform * nock, bow_transform * bottom]], "arrow": []}
	if _arrow.visible:
		var head := arrow_tail + arrow_dir * ARROW_LENGTH
		var up := Vector3.UP if absf(arrow_dir.y) < 0.98 else Vector3.RIGHT
		_arrow.global_transform = Transform3D(Basis.looking_at(arrow_dir, up), arrow_tail + arrow_dir * (ARROW_LENGTH * 0.5))
		_arrow_shaft.mesh.set("size", Vector3(0.012, 0.012, ARROW_LENGTH))
		shapes["arrow"] = [arrow_tail, head]


func _pose_crossbow(ranged: UnitRanged) -> void:
	var loaded := ranged.loaded
	var rest_z := -0.4
	var cocked_z := 0.0 if loaded else rest_z
	if ranged.state == UnitRanged.State.RELOADING:
		cocked_z = lerpf(rest_z, 0.0, ranged.reload_progress())
	var left := Vector3(-0.31, 0.03, rest_z)
	var right := Vector3(0.31, 0.03, rest_z)
	var nock := Vector3(0.0, 0.05, cocked_z)
	_segment(_bolt_string[0], left, nock, 0.008)
	_segment(_bolt_string[1], nock, right, 0.008)
	_bolt.visible = loaded
