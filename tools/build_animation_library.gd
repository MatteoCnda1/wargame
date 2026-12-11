@tool
extends SceneTree
## Builds assets/animations/humanoid_v1.res: the V1 animation list on the Godot humanoid
## profile (tracks on %GeneralSkeleton:<ProfileBone>), from the retargeted Quaternius sources.
##
##   godot --headless --path . --script res://tools/build_animation_library.gd
##
## Each entry of CLIPS is either one source clip (optionally sliced with from/to, in seconds)
## or several clips played back to back ("parts"). Root motion is removed: the simulation
## moves the unit, the animation only poses the body. Every other source (Mixamo, the MPFB2
## soldier of phase 4) only needs a BoneMap and a new entry here.

const OUT_PATH := "res://assets/animations/humanoid_v1.res"
const SOURCES: Dictionary = {
	"u1": "res://assets/animations/source/ual1.glb",
	"u2": "res://assets/animations/source/ual2.glb",
}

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
	# --- Sword and shield
	"attack_light_1": {"parts": [["u2", "Sword_Regular_A"], ["u2", "Sword_Regular_A_Rec"]]},
	"attack_light_2": {"parts": [["u2", "Sword_Regular_B"], ["u2", "Sword_Regular_B_Rec"]]},
	"attack_light_3": {"src": "u2", "clip": "Sword_Regular_C"},
	"attack_heavy": {"src": "u1", "clip": "Sword_Attack"},
	"block_enter": {"src": "u2", "clip": "Sword_Block", "from": 0.0, "to": 0.40},
	"block_hold": {"src": "u2", "clip": "Idle_Shield", "loop": true},
	"block_impact": {"src": "u2", "clip": "Sword_Block", "from": 0.25, "to": 0.80},
	"dodge_roll": {"src": "u1", "clip": "Roll"},
	"shield_bash": {"src": "u2", "clip": "Shield_OneShot"},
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


func _init() -> void:
	var lib := AnimationLibrary.new()
	for out_name: String in CLIPS:
		var spec: Dictionary = CLIPS[out_name]
		var anim: Animation
		if spec.has("parts"):
			for part: Array in spec["parts"]:
				var piece: Animation = _clean(_source(part[0], part[1]))
				anim = piece if anim == null else _concat(anim, piece)
		else:
			anim = _clean(_source(spec["src"], spec["clip"]))
			if spec.has("from"):
				anim = _slice(anim, spec["from"], spec["to"])
		anim.loop_mode = Animation.LOOP_LINEAR if spec.get("loop", false) else Animation.LOOP_NONE
		lib.add_animation(out_name, anim)
		print("%-16s %5.2f s  %d tracks" % [out_name, anim.length, anim.get_track_count()])
	var err: Error = ResourceSaver.save(lib, OUT_PATH)
	print("saved ", OUT_PATH, " -> ", error_string(err))
	for scene: Node in _scenes.values():
		scene.free()
	quit(0 if err == OK else 1)


func _source(src: String, clip: String) -> Animation:
	if not _scenes.has(src):
		_scenes[src] = (load(SOURCES[src]) as PackedScene).instantiate()
	var player: AnimationPlayer = (_scenes[src] as Node).find_children("*", "AnimationPlayer", true, false)[0]
	assert(player.has_animation(clip), "missing clip %s in %s" % [clip, src])
	return player.get_animation(clip).duplicate()


## Drops the Root bone tracks (root motion) so the clip plays in place.
func _clean(anim: Animation) -> Animation:
	for i in range(anim.get_track_count() - 1, -1, -1):
		if str(anim.track_get_path(i)).ends_with(":Root"):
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


func _concat(a: Animation, b: Animation) -> Animation:
	var out: Animation = a.duplicate()
	out.length = a.length + b.length
	for i in out.get_track_count():
		var j: int = b.find_track(out.track_get_path(i), out.track_get_type(i))
		if j < 0:
			continue
		for k in b.track_get_key_count(j):
			out.track_insert_key(i, a.length + b.track_get_key_time(j, k), b.track_get_key_value(j, k))
	return out
