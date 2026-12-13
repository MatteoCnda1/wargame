@tool
extends SceneTree
## Builds assets/animations/humanoid_v1.res: the V1 animation list on the Godot humanoid
## profile (tracks on %GeneralSkeleton:<ProfileBone>), from the retargeted Quaternius sources.
##
##   godot --headless --path . --script res://tools/build_animation_library.gd
##
## Needs the sources in assets/animations/source/ (tools/fetch_animation_assets.py, then import,
## tools/setup_mannequin_import.gd and import again: docs/ASSET_PIPELINE.md section 4).
##
## Clip kinds (see CLIPS):
##  - plain: one source clip, optionally sliced (from/to, seconds), reversed, looped;
##  - "attack": a melee swing composed in three phases, windup -> strike -> recovery. The strike
##    is the fast arc of a source clip, re-timed so the blade moves at an even speed (the
##    simulation samples the blade once per tick: a clip that whips the tip 2 m in one tick cannot
##    be hit-tested). The windup and recovery are pose-to-pose blends (smooth steps) from/to the
##    guard pose. The clip carries the markers `windup_end` and `active_end`: UnitVisual maps the
##    WINDUP / ACTIVE / RECOVERY combat states of the simulation onto these three parts, so the
##    weapon data (not the clip) decides how long each lasts.
##
##  - "designed": a melee swing authored as a path of the hand (the pommel of the sword) and of the blade
##    through a few keys, in the unit's frame (x right, y up, z forward, metres): the arm is solved
##    with a two-bone IK, the torso twists and leans, the hips lunge, the rest of the body is the
##    guard pose. The mocap arcs of the source clips go where the clip wants (blows 2 and 3 hit the
##    legs, the head was never reached); a designed arc goes where the blow is meant to land:
##    blow 1 right to left at the torso, blow 2 back-hand left to right at chest height, blow 3 and the
##    heavy blow from above down to the head and the shoulder. Same markers as "attack".
##
##  - "fk": a death composed from a few key poses of the whole body (tools/death_clips.gd): hips, spine,
##    head, and arms and legs placed by two-bone IK (hand and foot targets in the frame of the chest or
##    of the hips, or planted on the ground). Between two keys the pose is blended with an easing curve;
##    keys marked `ground` have the hips lowered until the lowest bone rests on the floor, so a body
##    that lies down lies ON the ground, whatever its attitude. A clip can be the mirror of another.
##
## Tracks are trimmed to what the game uses: no Root motion (the simulation moves the unit), no
## scale tracks (constant), no finger tracks (the hands hold a fixed grip, clip "hands_grip"),
## position only on the Hips. 150 units evaluate these clips every tick, so every track costs.

const OUT_PATH := "res://assets/animations/humanoid_v1.res"
const SOURCES: Dictionary = {
	"u1": "res://assets/animations/source/ual1.glb",
	"u2": "res://assets/animations/source/ual2.glb",
}
const MANNEQUIN := "res://assets/models/characters/mannequin/mannequin.glb"
const TUNING := "res://game/data/visual/unit_visual_tuning.tres"
const FINGER_WORDS: PackedStringArray = ["Thumb", "Index", "Middle", "Ring", "Little"]
## Position of the blade tip in the sword scene (TraceTip of greybox_sword.tscn).
## Blade tip in the weapon socket: WeaponData grip_length 0.2 + blade_length 0.9 from the pommel.
const TIP_LOCAL := Vector3(0.0, 1.1, 0.0)
const KEY_STEP_POSE: float = 1.0 / 30.0
const KEY_STEP_ARC: float = 1.0 / 60.0
const DeathClips = preload("res://tools/death_clips.gd")

const CLIPS: Dictionary = {
	# --- Locomotion
	"idle": {"src": "u1", "clip": "Idle", "loop": true},
	"idle_armed": {"src": "u1", "clip": "Sword_Idle", "loop": true},
	"walk": {"src": "u1", "clip": "Walk", "loop": true},
	"run": {"src": "u1", "clip": "Jog_Fwd", "loop": true},
	"sprint": {"src": "u1", "clip": "Sprint", "loop": true},
	"crouch_idle": {"src": "u1", "clip": "Crouch_Idle", "loop": true},
	"crouch_walk": {"src": "u1", "clip": "Crouch_Fwd", "loop": true},
	"jump_start": {"src": "u1", "clip": "Jump_Start", "from": 0.10, "to": 0.55},
	"jump_fall": {"src": "u1", "clip": "Jump", "loop": true},
	"jump_land": {"src": "u1", "clip": "Jump_Land"},
	# --- Sword swings, designed (see above). Per key: `hand` = pommel of the sword (unit frame),
	# `yaw` (+ = right) and `pitch` (+ = up) of the blade, `face` = which way the flat of the blade
	# looks (up: a slash, right: a chop), `twist` (torso yaw, + = right), `lean` (torso pitch, + = forward)
	# in degrees, `lunge` (hips forward, metres). Timing: `windup` / `recovery` in seconds of clip time
	# (only their proportions matter at run time: the weapon data sets the real durations).
	# tools/measure_hit_grid.gd prints which zone each blow crosses.
	"attack_light_1": {"designed": {"windup": 0.30, "recovery": 0.55, "keys": [
			{"hand": Vector3(0.45, 1.15, 0.20), "yaw": 75.0, "pitch": 5.0, "face": "up", "twist": 35.0, "lean": 0.0, "lunge": 0.0},
			{"hand": Vector3(0.15, 1.10, 0.55), "yaw": 0.0, "pitch": -3.0, "face": "up", "twist": 0.0, "lean": 8.0, "lunge": 0.22},
			{"hand": Vector3(-0.30, 1.10, 0.35), "yaw": -75.0, "pitch": 5.0, "face": "up", "twist": -35.0, "lean": 8.0, "lunge": 0.25}]}},
	"attack_light_2": {"designed": {"windup": 0.30, "recovery": 0.55, "keys": [
			{"hand": Vector3(-0.30, 1.35, 0.35), "yaw": -75.0, "pitch": 8.0, "face": "up", "twist": -35.0, "lean": 0.0, "lunge": 0.0},
			{"hand": Vector3(0.10, 1.35, 0.55), "yaw": 0.0, "pitch": 0.0, "face": "up", "twist": 0.0, "lean": 8.0, "lunge": 0.22},
			{"hand": Vector3(0.45, 1.35, 0.20), "yaw": 75.0, "pitch": 8.0, "face": "up", "twist": 35.0, "lean": 8.0, "lunge": 0.25}]}},
	"attack_light_3": {"designed": {"windup": 0.40, "recovery": 0.70, "keys": [
			{"hand": Vector3(0.08, 1.90, 0.05), "yaw": 0.0, "pitch": 60.0, "face": "right", "twist": 0.0, "lean": -8.0, "lunge": 0.0},
			{"hand": Vector3(0.08, 1.70, 0.45), "yaw": 0.0, "pitch": 0.0, "face": "right", "twist": 0.0, "lean": 8.0, "lunge": 0.12},
			{"hand": Vector3(0.08, 1.45, 0.60), "yaw": 0.0, "pitch": -30.0, "face": "right", "twist": 0.0, "lean": 20.0, "lunge": 0.25}]}},
	# The heavy attack starts from the raised pose of the first light attack (the simulation
	# starts every swing as a light one and upgrades it to heavy while the button is held).
	"attack_heavy": {"designed": {"windup": 0.50, "recovery": 0.70, "pose_from": "attack_light_1", "keys": [
			{"hand": Vector3(0.15, 2.05, -0.10), "yaw": 0.0, "pitch": 75.0, "face": "right", "twist": 0.0, "lean": -15.0, "lunge": 0.0},
			{"hand": Vector3(0.08, 1.75, 0.40), "yaw": 0.0, "pitch": 5.0, "face": "right", "twist": 0.0, "lean": 10.0, "lunge": 0.2},
			{"hand": Vector3(0.08, 1.40, 0.65), "yaw": 0.0, "pitch": -40.0, "face": "right", "twist": 0.0, "lean": 25.0, "lunge": 0.35}]}},
	"block_hold": {"src": "u2", "clip": "Idle_Shield", "loop": true},
	"shield_bash": {"src": "u2", "clip": "Shield_OneShot"},
	# --- Dodge: a quick step (the GDD asks for a step aside or back, not a roll).
	"dodge_fwd": {"src": "u1", "clip": "Sprint", "from": 0.0, "to": 0.36},
	"dodge_back": {"src": "u1", "clip": "Jog_Fwd", "from": 0.0, "to": 0.36, "reverse": true},
	"dodge_side": {"src": "u1", "clip": "Jog_Fwd", "from": 0.0, "to": 0.36},
	# --- Reactions
	"hit_front": {"src": "u1", "clip": "Hit_Chest"},
	"hit_head": {"src": "u1", "clip": "Hit_Head"},
	"hit_back": {"src": "u2", "clip": "Hit_Knockback", "from": 0.0, "to": 0.22},
	"stunned": {"src": "u2", "clip": "Idle_Shield_Break"},
	# --- Misc (outside phase 2 scope, kept for later: loot, orders, chest)
	"pickup": {"src": "u1", "clip": "PickUp_Table"},
	"interact": {"src": "u1", "clip": "Interact"},
	"chest_open": {"src": "u2", "clip": "Chest_Open"},
	"order_call": {"src": "u2", "clip": "Idle_Rail_Call"},
}

var _scenes: Dictionary = {}
var _skeleton: Skeleton3D
var _model: Node
var _grip: Transform3D = Transform3D.IDENTITY
var _hand_bone: int = -1


func _init() -> void:
	await _setup_fk()
	var lib := AnimationLibrary.new()
	var all_clips: Dictionary = CLIPS.duplicate()
	all_clips.merge(DeathClips.CLIPS)
	for out_name: String in all_clips:
		var spec: Dictionary = all_clips[out_name]
		var anim: Animation
		if spec.has("fk"):
			anim = _build_fk(out_name, spec["fk"])
		elif spec.has("designed"):
			anim = _build_designed(out_name, spec["designed"])
		elif spec.has("attack"):
			anim = _build_attack(spec["attack"])
		else:
			anim = _clean(_source(spec["src"], spec["clip"]))
			if spec.has("from"):
				anim = _slice(anim, spec["from"], spec["to"])
			if spec.get("reverse", false):
				anim = _reverse(anim)
			anim.loop_mode = Animation.LOOP_LINEAR if spec.get("loop", false) else Animation.LOOP_NONE
		lib.add_animation(out_name, anim)
		var markers: String = ""
		for marker: StringName in anim.get_marker_names():
			markers += " %s=%.3f" % [marker, anim.get_marker_time(marker)]
		print("%-16s %5.2f s  %3d tracks%s" % [out_name, anim.length, anim.get_track_count(), markers])
	lib.add_animation("hands_grip", _build_grip())
	var err: Error = ResourceSaver.save(lib, OUT_PATH)
	print("saved ", OUT_PATH, " -> ", error_string(err))
	for scene: Node in _scenes.values():
		scene.free()
	_model.free()
	quit(0 if err == OK else 1)


# ------------------------------------------------------------------ sources and cleaning

func _source(src: String, clip: String) -> Animation:
	if not _scenes.has(src):
		_scenes[src] = (load(SOURCES[src]) as PackedScene).instantiate()
	var player: AnimationPlayer = (_scenes[src] as Node).find_children("*", "AnimationPlayer", true, false)[0]
	assert(player.has_animation(clip), "missing clip %s in %s" % [clip, src])
	return player.get_animation(clip).duplicate()


static func _is_finger(bone: String) -> bool:
	for word: String in FINGER_WORDS:
		if bone.contains(word):
			return true
	return false


## Keeps what the game plays: rotations of the body bones and the Hips position.
func _clean(anim: Animation) -> Animation:
	for i in range(anim.get_track_count() - 1, -1, -1):
		var path: String = str(anim.track_get_path(i))
		var bone: String = path.get_slice(":", 1)
		var type: int = anim.track_get_type(i)
		var drop: bool = bone == "Root" or type == Animation.TYPE_SCALE_3D or _is_finger(bone)
		drop = drop or (type == Animation.TYPE_POSITION_3D and bone != "Hips")
		if drop:
			anim.remove_track(i)
	return anim


func _sample(anim: Animation, track: int, time: float) -> Variant:
	match anim.track_get_type(track):
		Animation.TYPE_POSITION_3D: return anim.position_track_interpolate(track, time)
		Animation.TYPE_ROTATION_3D: return anim.rotation_track_interpolate(track, time)
		_: return anim.scale_track_interpolate(track, time)


func _slice(anim: Animation, t0: float, t1: float) -> Animation:
	var out := Animation.new()
	out.length = t1 - t0
	for i in anim.get_track_count():
		var type: int = anim.track_get_type(i)
		var t: int = out.add_track(type)
		out.track_set_path(t, anim.track_get_path(i))
		out.track_set_interpolation_type(t, anim.track_get_interpolation_type(i))
		out.track_insert_key(t, 0.0, _sample(anim, i, t0))
		for k in anim.track_get_key_count(i):
			var kt: float = anim.track_get_key_time(i, k)
			if kt > t0 + 0.001 and kt < t1 - 0.001:
				out.track_insert_key(t, kt - t0, anim.track_get_key_value(i, k))
		out.track_insert_key(t, t1 - t0, _sample(anim, i, t1))
	return out


func _reverse(anim: Animation) -> Animation:
	var out := Animation.new()
	out.length = anim.length
	for i in anim.get_track_count():
		var t: int = out.add_track(anim.track_get_type(i))
		out.track_set_path(t, anim.track_get_path(i))
		out.track_set_interpolation_type(t, anim.track_get_interpolation_type(i))
		for k in range(anim.track_get_key_count(i) - 1, -1, -1):
			out.track_insert_key(t, anim.length - anim.track_get_key_time(i, k), anim.track_get_key_value(i, k))
	return out


## Fixed finger poses: the right hand grips the sword (Sword_Idle), the left holds the shield.
func _build_grip() -> Animation:
	var out := Animation.new()
	out.length = 0.01
	for pair: Array in [["u1", "Sword_Idle", "Right"], ["u2", "Idle_Shield", "Left"]]:
		var src: Animation = _source(pair[0], pair[1])
		for i in src.get_track_count():
			var bone: String = str(src.track_get_path(i)).get_slice(":", 1)
			if not (_is_finger(bone) and bone.begins_with(pair[2])) or src.track_get_type(i) != Animation.TYPE_ROTATION_3D:
				continue
			var t: int = out.add_track(Animation.TYPE_ROTATION_3D)
			out.track_set_path(t, src.track_get_path(i))
			out.track_insert_key(t, 0.0, src.rotation_track_interpolate(i, 0.0))
	return out


# ------------------------------------------------------------------ attacks

func _setup_fk() -> void:
	_model = (load(MANNEQUIN) as PackedScene).instantiate()
	root.add_child(_model)
	await process_frame # the skeleton only updates its poses once it is inside a processed tree
	_skeleton = _model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	_hand_bone = _skeleton.find_bone("RightHand")
	var tuning: Resource = load(TUNING)
	var offset: Vector3 = tuning.get("weapon_offset")
	var rotation_degrees: Vector3 = tuning.get("weapon_rotation_degrees")
	_grip = Transform3D(Basis.from_euler(rotation_degrees * PI / 180.0), offset)


## Blade tip in model space for the pose of `anim` at `time`.
func _tip(anim: Animation, time: float) -> Vector3:
	_skeleton.reset_bone_poses()
	for i in anim.get_track_count():
		var bone: int = _skeleton.find_bone(str(anim.track_get_path(i)).get_slice(":", 1))
		if bone < 0:
			continue
		match anim.track_get_type(i):
			Animation.TYPE_ROTATION_3D: _skeleton.set_bone_pose_rotation(bone, anim.rotation_track_interpolate(i, time))
			Animation.TYPE_POSITION_3D: _skeleton.set_bone_pose_position(bone, anim.position_track_interpolate(i, time))
	_skeleton.force_update_all_bone_transforms()
	return _skeleton.get_bone_global_pose(_hand_bone) * _grip * TIP_LOCAL


func _smooth(u: float) -> float:
	return u * u * (3.0 - 2.0 * u)


## Value of track `i` of the cleaned `anim` blended between two poses.
func _lerp_value(a: Variant, b: Variant, u: float) -> Variant:
	if a is Quaternion:
		return (a as Quaternion).slerp(b as Quaternion, u)
	return (a as Vector3).lerp(b as Vector3, u)


## Pose of a source clip as {track path+type: value}, sampled at `time`.
func _pose_of(anim: Animation, time: float) -> Dictionary:
	var pose: Dictionary = {}
	for i in anim.get_track_count():
		pose[[str(anim.track_get_path(i)), anim.track_get_type(i)]] = _sample(anim, i, time)
	return pose


func _build_attack(spec: Dictionary) -> Animation:
	var arc_anim: Animation = _clean(_source(spec["src"], spec["clip"]))
	var a0: float = spec["arc"][0]
	var a1: float = spec["arc"][1]
	var windup: float = spec["windup"]
	var recovery: float = spec["recovery"]
	var duration: float = a1 - a0
	# Poses: the guard (idle) at both ends, the cocked pose at the arc start.
	var idle_anim: Animation = _clean(_source("u1", "Sword_Idle"))
	var idle_pose: Dictionary = _pose_of(idle_anim, 0.0)
	var start_pose: Dictionary = idle_pose
	if spec.has("pose_from"):
		var p: Dictionary = spec["pose_from"]
		start_pose = _pose_of(_clean(_source(p["src"], p["clip"])), float(p["time"]))
	# Even blade speed: map the clip time of the arc by the length travelled by the tip.
	var warp: Array[float] = _arc_warp(arc_anim, a0, a1, float(spec.get("uniform", 0.85)))
	var out := Animation.new()
	out.length = windup + duration + recovery
	out.loop_mode = Animation.LOOP_NONE
	for i in arc_anim.get_track_count():
		var path: NodePath = arc_anim.track_get_path(i)
		var type: int = arc_anim.track_get_type(i)
		var key: Array = [str(path), type]
		var t: int = out.add_track(type)
		out.track_set_path(t, path)
		out.track_set_interpolation_type(t, Animation.INTERPOLATION_LINEAR)
		var arc_start: Variant = _sample(arc_anim, i, a0)
		var arc_end: Variant = _sample(arc_anim, i, a1)
		var cocked: Variant = arc_start
		var from_value: Variant = start_pose.get(key, cocked)
		var guard_value: Variant = idle_pose.get(key, arc_end)
		# windup: start pose -> cocked pose (smooth step)
		var steps: int = maxi(2, int(ceil(windup / KEY_STEP_POSE)))
		for s in steps + 1:
			var u: float = float(s) / float(steps)
			out.track_insert_key(t, u * windup, _lerp_value(from_value, cocked, _smooth(u)))
		# strike: the arc itself, at an even blade speed
		var frames: int = maxi(2, int(ceil(duration / KEY_STEP_ARC)))
		for f in range(1, frames + 1):
			var u: float = float(f) / float(frames)
			out.track_insert_key(t, windup + u * duration, _sample(arc_anim, i, warp_time(warp, a0, a1, u)))
		# recovery: arc end -> guard pose
		var rsteps: int = maxi(2, int(ceil(recovery / KEY_STEP_POSE)))
		for s in range(1, rsteps + 1):
			var u: float = float(s) / float(rsteps)
			out.track_insert_key(t, windup + duration + u * recovery, _lerp_value(arc_end, guard_value, _smooth(u)))
	out.add_marker(&"windup_end", windup)
	out.add_marker(&"active_end", windup + duration)
	return out


# ------------------------------------------------------------------ designed swings

const STRIKE_FRAMES: int = 24
const COLLAR_SHARE: float = 0.6
const COLLAR_MAX_DEGREES: float = 35.0
const SPINE_CHAIN: PackedStringArray = ["Spine", "Chest", "UpperChest"]
var _designed_poses: Dictionary = {}


func _build_designed(clip_name: String, spec: Dictionary) -> Animation:
	var idle_anim: Animation = _clean(_source("u1", "Sword_Idle"))
	var idle_pose: Dictionary = _pose_of(idle_anim, 0.0)
	var keys: Array = spec["keys"]
	# Strike frames 0..STRIKE_FRAMES: the pose of the skeleton, as {[track path, type]: value}.
	var frames: Array[Dictionary] = []
	for f in range(0, STRIKE_FRAMES + 1):
		frames.append(_design_pose(idle_anim, keys, float(f) / float(STRIKE_FRAMES), f == 0 or f == STRIKE_FRAMES))
	var start_pose: Dictionary = idle_pose
	if spec.has("pose_from"):
		start_pose = _designed_poses[spec["pose_from"]]
	_designed_poses[clip_name] = frames[0]
	var windup: float = spec["windup"]
	var recovery: float = spec["recovery"]
	# Even blade speed over the strike: 6 ticks of the simulation, 1/60 s each.
	var duration: float = float(STRIKE_FRAMES) / 60.0
	var out := Animation.new()
	out.length = windup + duration + recovery
	out.loop_mode = Animation.LOOP_NONE
	for i in idle_anim.get_track_count():
		var type: int = idle_anim.track_get_type(i)
		var key: Array = [str(idle_anim.track_get_path(i)), type]
		var t: int = out.add_track(type)
		out.track_set_path(t, idle_anim.track_get_path(i))
		out.track_set_interpolation_type(t, Animation.INTERPOLATION_LINEAR)
		var cocked: Variant = frames[0][key]
		var arc_end: Variant = frames[STRIKE_FRAMES][key]
		var from_value: Variant = start_pose.get(key, cocked)
		var guard_value: Variant = idle_pose[key]
		var steps: int = maxi(2, int(ceil(windup / KEY_STEP_POSE)))
		for s in steps + 1:
			var u: float = float(s) / float(steps)
			out.track_insert_key(t, u * windup, _lerp_value(from_value, cocked, _smooth(u)))
		for f in range(1, STRIKE_FRAMES + 1):
			out.track_insert_key(t, windup + float(f) / 60.0, frames[f][key])
		var rsteps: int = maxi(2, int(ceil(recovery / KEY_STEP_POSE)))
		for s in range(1, rsteps + 1):
			var u: float = float(s) / float(rsteps)
			out.track_insert_key(t, windup + duration + u * recovery, _lerp_value(arc_end, guard_value, _smooth(u)))
	out.add_marker(&"windup_end", windup)
	out.add_marker(&"active_end", windup + duration)
	var tip_a: Vector3 = _designed_tip(idle_anim, keys, 0.0)
	var tip_b: Vector3 = _designed_tip(idle_anim, keys, 1.0)
	print("   designed: tip %s -> %s, reach errors %s" % [tip_a, tip_b, _reach_errors])
	_reach_errors.clear()
	return out


var _reach_errors: PackedStringArray = PackedStringArray()


func _designed_tip(idle_anim: Animation, keys: Array, u: float) -> Vector3:
	_design_pose(idle_anim, keys, u, false)
	var p: Vector3 = _skeleton.get_bone_global_pose(_hand_bone) * _grip * TIP_LOCAL
	return Vector3(snappedf(-p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01))


## Interpolated key at `u` (0..1) over the list of keys: {hand, yaw, pitch, twist, lean, lunge, face}.
func _design_key(keys: Array, u: float) -> Dictionary:
	var scaled: float = clampf(u, 0.0, 1.0) * float(keys.size() - 1)
	var index: int = mini(int(floor(scaled)), keys.size() - 2)
	var w: float = scaled - float(index)
	var a: Dictionary = keys[index]
	var b: Dictionary = keys[index + 1]
	return {
		"hand": (a["hand"] as Vector3).lerp(b["hand"] as Vector3, w),
		"yaw": lerpf(a["yaw"], b["yaw"], w), "pitch": lerpf(a["pitch"], b["pitch"], w),
		"twist": lerpf(a["twist"], b["twist"], w), "lean": lerpf(a["lean"], b["lean"], w),
		"lunge": lerpf(a["lunge"], b["lunge"], w),
		"face": a["face"] if w < 0.5 else b["face"],
	}


## Poses the skeleton for the key at `u` (guard pose + torso + hips + the arm solved to the hand
## target) and returns every track value as {[track path, type]: value}.
func _design_pose(idle_anim: Animation, keys: Array, u: float, record: bool) -> Dictionary:
	var k: Dictionary = _design_key(keys, u)
	_pose_skeleton(idle_anim, 0.0)
	var hips: int = _skeleton.find_bone("Hips")
	_skeleton.set_bone_pose_position(hips, _skeleton.get_bone_pose_position(hips) + Vector3(0.0, 0.0, float(k["lunge"])))
	# Torso: the twist (about the model's vertical, + = to the right = -X) and the lean (forward = +Z)
	# are shared by the spine bones, each turning about its own origin.
	var share: float = 1.0 / float(SPINE_CHAIN.size())
	for bone_name: String in SPINE_CHAIN:
		var bone: int = _skeleton.find_bone(bone_name)
		var turn := Basis(Vector3.UP, -deg_to_rad(float(k["twist"])) * share) * Basis(Vector3.RIGHT, deg_to_rad(float(k["lean"])) * share)
		var parent: int = _skeleton.get_bone_parent(bone)
		var parent_basis: Basis = _skeleton.get_bone_global_pose(parent).basis
		var global_basis: Basis = _skeleton.get_bone_global_pose(bone).basis
		_skeleton.set_bone_pose_rotation(bone, (parent_basis.inverse() * turn * global_basis).orthonormalized().get_rotation_quaternion())
	# Hand: orientation from the blade direction and the flat, position from the pommel.
	var yaw: float = deg_to_rad(float(k["yaw"]))
	var pitch: float = deg_to_rad(float(k["pitch"]))
	var blade_unit := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) # right, up, forward
	var flat_unit: Vector3 = Vector3.UP if k["face"] == "up" else Vector3.RIGHT
	var blade: Vector3 = _unit_to_model(blade_unit).normalized()
	var flat: Vector3 = _unit_to_model(flat_unit)
	flat = (flat - blade * flat.dot(blade)).normalized()
	var socket_basis := Basis(blade.cross(flat), blade, flat) # X = Y x Z: a right-handed frame, blade along +Y
	var hand_basis: Basis = socket_basis * _grip.basis.inverse()
	var pommel: Vector3 = _unit_to_model(k["hand"] as Vector3)
	var wrist: Vector3 = pommel - hand_basis * _grip.origin
	_reach(wrist, hand_basis)
	var pose: Dictionary = {}
	for i in idle_anim.get_track_count():
		var bone_index: int = _skeleton.find_bone(str(idle_anim.track_get_path(i)).get_slice(":", 1))
		if idle_anim.track_get_type(i) == Animation.TYPE_ROTATION_3D:
			pose[[str(idle_anim.track_get_path(i)), Animation.TYPE_ROTATION_3D]] = _skeleton.get_bone_pose_rotation(bone_index)
		else:
			pose[[str(idle_anim.track_get_path(i)), idle_anim.track_get_type(i)]] = _skeleton.get_bone_pose_position(bone_index)
	return pose


## Unit frame (x right, y up, z forward) to model space (the model faces +Z and its right is -X).
static func _unit_to_model(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, v.z)


func _pose_skeleton(anim: Animation, time: float) -> void:
	_skeleton.reset_bone_poses()
	for i in anim.get_track_count():
		var bone: int = _skeleton.find_bone(str(anim.track_get_path(i)).get_slice(":", 1))
		if bone < 0:
			continue
		match anim.track_get_type(i):
			Animation.TYPE_ROTATION_3D: _skeleton.set_bone_pose_rotation(bone, anim.rotation_track_interpolate(i, time))
			Animation.TYPE_POSITION_3D: _skeleton.set_bone_pose_position(bone, anim.position_track_interpolate(i, time))
	_skeleton.force_update_all_bone_transforms()


## Puts the wrist of the posed skeleton at `target` (model space) with the hand at `hand_basis`:
## two-bone solve of the arm, the elbow staying on the side it was. A target out of reach is
## clamped (and noted in _reach_errors).
func _reach(target: Vector3, hand_basis: Basis) -> void:
	var upper: int = _skeleton.find_bone("RightUpperArm")
	var lower: int = _skeleton.find_bone("RightLowerArm")
	var hand: int = _hand_bone
	# The collar bone gives the shoulder part of the way (at most 35 degrees): the blade reaches farther.
	var collar: int = _skeleton.find_bone("RightShoulder")
	var collar_pose: Transform3D = _skeleton.get_bone_global_pose(collar)
	var to_arm: Vector3 = _skeleton.get_bone_global_pose(upper).origin - collar_pose.origin
	var to_aim: Vector3 = target - collar_pose.origin
	var share: Quaternion = Quaternion.IDENTITY.slerp(_swing(to_arm.normalized(), to_aim.normalized()), COLLAR_SHARE)
	var angle: float = share.get_angle()
	if angle > deg_to_rad(COLLAR_MAX_DEGREES):
		share = Quaternion.IDENTITY.slerp(share, deg_to_rad(COLLAR_MAX_DEGREES) / angle)
	var collar_parent: Basis = _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(collar)).basis
	_skeleton.set_bone_pose_rotation(collar, (collar_parent.inverse() * Basis(share) * collar_pose.basis).orthonormalized().get_rotation_quaternion())
	_skeleton.force_update_all_bone_transforms()
	var shoulder: Transform3D = _skeleton.get_bone_global_pose(upper)
	var elbow_pose: Transform3D = _skeleton.get_bone_global_pose(lower)
	var wrist_pose: Transform3D = _skeleton.get_bone_global_pose(hand)
	var s: Vector3 = shoulder.origin
	var e: Vector3 = elbow_pose.origin
	var w: Vector3 = wrist_pose.origin
	var l1: float = s.distance_to(e)
	var l2: float = e.distance_to(w)
	var to_target: Vector3 = target - s
	var max_reach: float = l1 + l2 - 0.002
	if to_target.length() > max_reach:
		_reach_errors.append("%.2f>%.2f" % [to_target.length(), max_reach])
	var d: float = clampf(to_target.length(), 0.05, max_reach)
	var direction: Vector3 = to_target.normalized()
	var a: float = (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h: float = sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pole: Vector3 = (e - s) - direction * (e - s).dot(direction)
	pole = pole.normalized() if pole.length() > 0.0001 else Vector3.DOWN
	var new_elbow: Vector3 = s + direction * a + pole * h
	var new_wrist: Vector3 = s + direction * d
	var swing_upper := Basis(_swing((e - s).normalized(), (new_elbow - s).normalized()))
	var upper_basis: Basis = swing_upper * shoulder.basis
	var swing_lower := Basis(_swing((swing_upper * (w - e)).normalized(), (new_wrist - new_elbow).normalized()))
	var lower_basis: Basis = swing_lower * (swing_upper * elbow_pose.basis)
	var parent_basis: Basis = _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(upper)).basis
	_skeleton.set_bone_pose_rotation(upper, (parent_basis.inverse() * upper_basis).orthonormalized().get_rotation_quaternion())
	_skeleton.set_bone_pose_rotation(lower, (upper_basis.inverse() * lower_basis).orthonormalized().get_rotation_quaternion())
	_skeleton.set_bone_pose_rotation(hand, (lower_basis.inverse() * hand_basis).orthonormalized().get_rotation_quaternion())
	_skeleton.force_update_all_bone_transforms()


static func _swing(from: Vector3, to: Vector3) -> Quaternion:
	if from.dot(to) > 0.99999:
		return Quaternion.IDENTITY
	if from.dot(to) < -0.99999:
		return Quaternion(from.cross(Vector3.UP).normalized() if absf(from.y) < 0.9 else Vector3.RIGHT, PI)
	return Quaternion(from, to)


## Table [clip time] sampled finely, as the cumulative share of the tip's travelled length mixed
## with the share of time (`uniform` = 1: constant tip speed, 0: the clip's own timing).
func _arc_warp(anim: Animation, a0: float, a1: float, uniform: float) -> Array[float]:
	var count: int = maxi(16, int(ceil((a1 - a0) * 480.0)))
	var length: Array[float] = [0.0]
	var previous: Vector3 = _tip(anim, a0)
	for j in range(1, count + 1):
		var tip: Vector3 = _tip(anim, a0 + (a1 - a0) * float(j) / float(count))
		length.append(length[-1] + tip.distance_to(previous))
		previous = tip
	var total: float = maxf(length[-1], 0.0001)
	var table: Array[float] = []
	for j in count + 1:
		var share: float = length[j] / total
		var time_share: float = float(j) / float(count)
		table.append(lerpf(time_share, share, uniform))
	print("   arc [%.3f, %.3f]: tip travels %.2f m (%.2f m per 1/60 s tick when the strike lasts 6 ticks)" % [a0, a1, total, total / 6.0])
	return table


## Clip time at which the warped progress `u` (0..1) is reached.
func warp_time(table: Array[float], a0: float, a1: float, u: float) -> float:
	var count: int = table.size() - 1
	for j in range(1, count + 1):
		if table[j] >= u:
			var span: float = maxf(table[j] - table[j - 1], 0.000001)
			var f: float = (u - table[j - 1]) / span
			return a0 + (a1 - a0) * (float(j - 1) + f) / float(count)
	return a1


# ------------------------------------------------------------------ deaths (FK keys and IK limbs)

const FK_STEP: float = 1.0 / 30.0
## How the spine and the neck share a bend (Spine, Chest, UpperChest) and (Neck, Head).
const SPINE_SHARE: Array[float] = [0.3, 0.4, 0.3]
const NECK_SHARE: Array[float] = [0.4, 0.6]
## How far above the floor the origin of a bone must stay for the body to rest on the ground (m).
const GROUND_CLEARANCE: Dictionary = {
	"Hips": 0.12, "Spine": 0.10, "Chest": 0.12, "UpperChest": 0.12, "Neck": 0.06, "Head": 0.10,
	"LeftShoulder": 0.06, "RightShoulder": 0.06,
	"LeftUpperArm": 0.05, "RightUpperArm": 0.05, "LeftLowerArm": 0.05, "RightLowerArm": 0.05,
	"LeftHand": 0.04, "RightHand": 0.04,
	"LeftUpperLeg": 0.08, "RightUpperLeg": 0.08, "LeftLowerLeg": 0.06, "RightLowerLeg": 0.06,
	"LeftFoot": 0.06, "RightFoot": 0.06, "LeftToes": 0.03, "RightToes": 0.03,
}
var _idle_basis: Dictionary = {} # bone index -> global basis of the guard pose
var _idle_origin: Dictionary = {}
var _idle_local: Dictionary = {} # bone index -> local rotation of the guard pose
var _fk_results: Dictionary = {} # clip name -> {keys, poses} (for mirrors)


func _build_fk(clip_name: String, spec: Dictionary) -> Animation:
	var idle_anim: Animation = _clean(_source("u1", "Sword_Idle"))
	_remember_idle(idle_anim)
	var keys: Array = spec.get("keys", [])
	if spec.has("mirror_of"):
		keys = DeathClips.mirrored_keys(DeathClips.CLIPS[spec["mirror_of"]]["fk"]["keys"])
	var poses: Array[Dictionary] = []
	for key: Dictionary in keys:
		poses.append(_fk_solved(idle_anim, key))
	var length: float = float(keys[-1]["t"])
	var out := Animation.new()
	out.length = length
	out.loop_mode = Animation.LOOP_NONE
	for i in idle_anim.get_track_count():
		var type: int = idle_anim.track_get_type(i)
		var id: Array = [str(idle_anim.track_get_path(i)), type]
		var t: int = out.add_track(type)
		out.track_set_path(t, idle_anim.track_get_path(i))
		out.track_set_interpolation_type(t, Animation.INTERPOLATION_LINEAR)
		var steps: int = int(ceil(length / FK_STEP))
		for s in steps + 1:
			var time: float = minf(float(s) * FK_STEP, length)
			out.track_insert_key(t, time, _fk_sample(keys, poses, id, time))
	_fk_results[clip_name] = {"keys": keys, "poses": poses}
	print("   fk: %d keys, %.2f s" % [keys.size(), length])
	return out


func _remember_idle(idle_anim: Animation) -> void:
	if not _idle_basis.is_empty():
		return
	_pose_skeleton(idle_anim, 0.0)
	for bone in _skeleton.get_bone_count():
		_idle_basis[bone] = _skeleton.get_bone_global_pose(bone).basis
		_idle_origin[bone] = _skeleton.get_bone_global_pose(bone).origin
		_idle_local[bone] = _skeleton.get_bone_pose_rotation(bone)


## Value of a track at `time`, blended between the two key poses around it.
func _fk_sample(keys: Array, poses: Array[Dictionary], id: Array, time: float) -> Variant:
	var index: int = 0
	while index < keys.size() - 2 and time >= float(keys[index + 1]["t"]):
		index += 1
	var a: float = float(keys[index]["t"])
	var b: float = float(keys[index + 1]["t"])
	var u: float = clampf((time - a) / maxf(b - a, 0.0001), 0.0, 1.0)
	u = _ease(u, String(keys[index + 1].get("ease", "smooth")))
	return _lerp_value(poses[index][id], poses[index + 1][id], u)


static func _ease(u: float, kind: String) -> float:
	match kind:
		"in": return u * u
		"out": return 1.0 - (1.0 - u) * (1.0 - u)
		"linear": return u
	return u * u * (3.0 - 2.0 * u)


## The Euler key (pitch, yaw, roll in degrees: + = top forward, turn right, top to the right) as a
## rotation in model space (the model faces +Z, its right is -X).
static func _delta_model(e: Vector3) -> Basis:
	var pitch := Basis(Vector3.RIGHT, deg_to_rad(e.x))
	var yaw := Basis(Vector3.UP, -deg_to_rad(e.y))
	var roll := Basis(Vector3.BACK, deg_to_rad(e.z))
	return yaw * pitch * roll


## Turns the bone by `delta` (model axes of the guard pose): a rotation carried by its parent, so the
## deltas of a chain add up the way a body bends.
func _apply_delta(bone: int, delta: Basis) -> void:
	var parent: int = _skeleton.get_bone_parent(bone)
	var p: Basis = _idle_basis[parent] if parent >= 0 else Basis.IDENTITY
	var local := Basis(_idle_local[bone] as Quaternion)
	_skeleton.set_bone_pose_rotation(bone, ((p.inverse() * delta * p) * local).get_rotation_quaternion())


func _fk_solved(idle_anim: Animation, key: Dictionary) -> Dictionary:
	var extra: float = 0.0
	var pose: Dictionary = _fk_pose(idle_anim, key, extra)
	if key.get("ground", false):
		extra = -_lowest_clearance()
		pose = _fk_pose(idle_anim, key, extra)
		var after: float = _lowest_clearance()
		if absf(after) > 0.02:
			# The legs of a planted pose follow the hips: one more pass settles the rest.
			extra -= after
			pose = _fk_pose(idle_anim, key, extra)
	return pose


func _lowest_clearance() -> float:
	var lowest: float = 99.0
	for bone_name: String in GROUND_CLEARANCE:
		var bone: int = _skeleton.find_bone(bone_name)
		lowest = minf(lowest, _skeleton.get_bone_global_pose(bone).origin.y - float(GROUND_CLEARANCE[bone_name]))
	return lowest


## Poses the skeleton from the guard pose and the key, returns every track value.
func _fk_pose(idle_anim: Animation, key: Dictionary, hips_up: float) -> Dictionary:
	_pose_skeleton(idle_anim, 0.0)
	var hips: int = _skeleton.find_bone("Hips")
	var idle_hips: Vector3 = _skeleton.get_bone_pose_position(hips)
	var shift: Vector3 = _unit_to_model(key.get("hips", Vector3.ZERO) as Vector3)
	shift.y += hips_up
	_skeleton.set_bone_pose_position(hips, idle_hips + shift)
	var hips_turn: Basis = _delta_model(key.get("hips_rot", Vector3.ZERO) as Vector3)
	_apply_delta(hips, hips_turn)
	_bend_chain(["Spine", "Chest", "UpperChest"], SPINE_SHARE, key.get("spine", Vector3.ZERO) as Vector3)
	_bend_chain(["Neck", "Head"], NECK_SHARE, key.get("head", Vector3.ZERO) as Vector3)
	_skeleton.force_update_all_bone_transforms()
	var chest_turn: Basis = _skeleton.get_bone_global_pose(_skeleton.find_bone("UpperChest")).basis * (_idle_basis[_skeleton.find_bone("UpperChest")] as Basis).inverse()
	for side: String in ["Right", "Left"]:
		var side_sign: float = 1.0 if side == "Right" else -1.0
		var arm: Variant = key.get("arm_r" if side == "Right" else "arm_l", "guard")
		_place_limb(side + "UpperArm", side + "LowerArm", side + "Hand", DeathClips.limb(arm, true), chest_turn, hips_turn, side_sign)
		var leg: Variant = key.get("leg_r" if side == "Right" else "leg_l", "stand")
		_place_limb(side + "UpperLeg", side + "LowerLeg", side + "Foot", DeathClips.limb(leg, false), chest_turn, hips_turn, side_sign)
	_skeleton.force_update_all_bone_transforms()
	var pose: Dictionary = {}
	for i in idle_anim.get_track_count():
		var bone: int = _skeleton.find_bone(str(idle_anim.track_get_path(i)).get_slice(":", 1))
		var type: int = idle_anim.track_get_type(i)
		pose[[str(idle_anim.track_get_path(i)), type]] = _skeleton.get_bone_pose_rotation(bone) if type == Animation.TYPE_ROTATION_3D else _skeleton.get_bone_pose_position(bone)
	return pose


func _bend_chain(names: Array, shares: Array[float], bend: Vector3) -> void:
	for i in names.size():
		_apply_delta(_skeleton.find_bone(names[i]), _delta_model(bend * shares[i]))


## Places one limb from a spec {kind, target, hint, frame}: "guard" and "stand" leave the guard pose
## (carried by the body); "chest" / "hips" targets are offsets from the root of the limb in the frame
## of that part of the body (unit axes, as if standing upright); "unit" targets are absolute (feet on
## the ground).
func _place_limb(upper_name: String, lower_name: String, end_name: String, spec: Dictionary, chest_turn: Basis, hips_turn: Basis, side_sign: float) -> void:
	if spec.is_empty():
		return
	var upper: int = _skeleton.find_bone(upper_name)
	var lower: int = _skeleton.find_bone(lower_name)
	var end: int = _skeleton.find_bone(end_name)
	var frame: String = String(spec.get("frame", "chest"))
	# The authored side is the right one; the left limb is the mirror image.
	var target: Vector3 = spec["target"] as Vector3
	var hint: Vector3 = spec.get("hint", Vector3.ZERO) as Vector3
	target.x *= side_sign
	hint.x *= side_sign
	var root: Vector3 = _skeleton.get_bone_global_pose(upper).origin
	var world_target: Vector3
	var world_hint: Vector3
	if frame == "unit":
		var idle_end: Vector3 = _idle_origin[end]
		# Absolute offsets from the idle position of that foot (x right, y up, z forward).
		world_target = idle_end + _unit_to_model(target)
		world_hint = _unit_to_model(hint)
	else:
		var turn: Basis = chest_turn if frame == "chest" else hips_turn
		world_target = root + turn * _unit_to_model(target)
		world_hint = turn * _unit_to_model(hint)
	_two_bone(upper, lower, end, world_target, world_hint)


## Two-bone solve towards `target` (model space), the joint bending towards `hint`; the end bone keeps
## its local rotation.
func _two_bone(upper: int, lower: int, end: int, target: Vector3, hint: Vector3) -> void:
	_skeleton.force_update_all_bone_transforms()
	var shoulder: Transform3D = _skeleton.get_bone_global_pose(upper)
	var elbow_pose: Transform3D = _skeleton.get_bone_global_pose(lower)
	var wrist_pose: Transform3D = _skeleton.get_bone_global_pose(end)
	var s: Vector3 = shoulder.origin
	var e: Vector3 = elbow_pose.origin
	var w: Vector3 = wrist_pose.origin
	var l1: float = s.distance_to(e)
	var l2: float = e.distance_to(w)
	var to_target: Vector3 = target - s
	var max_reach: float = l1 + l2 - 0.002
	var d: float = clampf(to_target.length(), 0.05, max_reach)
	var direction: Vector3 = to_target.normalized()
	var a: float = (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h: float = sqrt(maxf(l1 * l1 - a * a, 0.0))
	var wanted: Vector3 = hint if hint.length() > 0.001 else (e - s)
	var pole: Vector3 = wanted - direction * wanted.dot(direction)
	if pole.length() < 0.0001:
		pole = (e - s) - direction * (e - s).dot(direction)
	pole = pole.normalized() if pole.length() > 0.0001 else Vector3.DOWN
	var new_elbow: Vector3 = s + direction * a + pole * h
	var new_wrist: Vector3 = s + direction * d
	var swing_upper := Basis(_swing((e - s).normalized(), (new_elbow - s).normalized()))
	var upper_basis: Basis = swing_upper * shoulder.basis
	var swing_lower := Basis(_swing((swing_upper * (w - e)).normalized(), (new_wrist - new_elbow).normalized()))
	var lower_basis: Basis = swing_lower * (swing_upper * elbow_pose.basis)
	var parent_basis: Basis = _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(upper)).basis
	_skeleton.set_bone_pose_rotation(upper, (parent_basis.inverse() * upper_basis).orthonormalized().get_rotation_quaternion())
	_skeleton.set_bone_pose_rotation(lower, (upper_basis.inverse() * lower_basis).orthonormalized().get_rotation_quaternion())
	_skeleton.force_update_all_bone_transforms()
