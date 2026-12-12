@tool
extends SceneTree
## Prints the blade tip of a clip of assets/animations/humanoid_v1.res (or of a source clip) in the
## unit's frame (x right, y up, z forward, metres) every 1/20 s: used to choose the arcs of the sword blows.
##   godot --headless --path . --script res://tools/dump_attack_arcs.gd -- <clip> [src]
## Without `src`, `clip` is a clip of the built library; with `src` (u1 or u2) it is a clip of that glb.

const MANNEQUIN := "res://assets/models/characters/mannequin/mannequin.glb"
const SOURCES: Dictionary = {"u1": "res://assets/animations/source/ual1.glb", "u2": "res://assets/animations/source/ual2.glb"}
const TIP_LOCAL := Vector3(0.0, 1.1, 0.0)


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var model: Node = (load(MANNEQUIN) as PackedScene).instantiate()
	root.add_child(model)
	await process_frame
	var skeleton := model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var tuning: Resource = load("res://game/data/visual/unit_visual_tuning.tres")
	var grip := Transform3D(Basis.from_euler((tuning.get("weapon_rotation_degrees") as Vector3) * PI / 180.0), tuning.get("weapon_offset"))
	var hand: int = skeleton.find_bone("RightHand")
	var anim: Animation
	var scene: Node
	if args.size() > 1:
		scene = (load(SOURCES[args[1]]) as PackedScene).instantiate()
		var player: AnimationPlayer = scene.find_children("*", "AnimationPlayer", true, false)[0]
		anim = player.get_animation(args[0])
	else:
		anim = (load("res://assets/animations/humanoid_v1.res") as AnimationLibrary).get_animation(args[0])
	print("clip %s: %.3f s" % [args[0], anim.length])
	var t: float = 0.0
	var end_time: float = anim.length
	var step: float = 0.05
	if anim.has_marker(&"windup_end"):
		# Library attack: only the strike, every tick (1/60 s).
		t = anim.get_marker_time(&"windup_end")
		end_time = anim.get_marker_time(&"active_end")
		step = 1.0 / 60.0
	while t <= end_time + 0.0001:
		skeleton.reset_bone_poses()
		for i: int in anim.get_track_count():
			var bone: int = skeleton.find_bone(str(anim.track_get_path(i)).get_slice(":", 1))
			if bone < 0:
				continue
			match anim.track_get_type(i):
				Animation.TYPE_ROTATION_3D: skeleton.set_bone_pose_rotation(bone, anim.rotation_track_interpolate(i, t))
				Animation.TYPE_POSITION_3D: skeleton.set_bone_pose_position(bone, anim.position_track_interpolate(i, t))
		skeleton.force_update_all_bone_transforms()
		var tip: Vector3 = skeleton.get_bone_global_pose(hand) * grip * TIP_LOCAL
		# The model faces +Z (forward = +z) and its right is -x.
		var guard_point: Vector3 = skeleton.get_bone_global_pose(hand) * grip * Vector3(0.0, 0.2, 0.0)
		print("t=%.3f  tip right %+.2f up %.2f fwd %+.2f   guard right %+.2f up %.2f fwd %+.2f" % [t, -tip.x, tip.y, tip.z, -guard_point.x, guard_point.y, guard_point.z])
		t += step
	model.free()
	quit(0)
