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
	# --- Sword swings. Arc = [from, to] seconds of the source clip where the blade crosses the
	# front of the unit; `pose_from` = where the windup starts; `windup`/`recovery` in seconds of
	# clip time (only their proportions matter at run time).
	"attack_light_1": {"attack": {"src": "u2", "clip": "Sword_Regular_Combo", "arc": [1.117, 1.30],
			"windup": 0.30, "recovery": 0.55, "uniform": 0.85}},
	"attack_light_2": {"attack": {"src": "u2", "clip": "Sword_Regular_B", "arc": [0.233, 0.30],
			"windup": 0.30, "recovery": 0.55, "uniform": 0.85}},
	"attack_light_3": {"attack": {"src": "u2", "clip": "Sword_Regular_Combo", "arc": [1.52, 1.64],
			"windup": 0.40, "recovery": 0.70, "uniform": 0.85}},
	# The heavy attack starts from the raised pose of the first light attack (the simulation
	# starts every swing as a light one and upgrades it to heavy while the button is held).
	"attack_heavy": {"attack": {"src": "u1", "clip": "Sword_Attack", "arc": [0.367, 0.50],
			"pose_from": {"src": "u2", "clip": "Sword_Regular_Combo", "time": 1.117},
			"windup": 0.50, "recovery": 0.70, "uniform": 0.85}},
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
	"death": {"src": "u1", "clip": "Death01"},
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
	for out_name: String in CLIPS:
		var spec: Dictionary = CLIPS[out_name]
		var anim: Animation
		if spec.has("attack"):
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
