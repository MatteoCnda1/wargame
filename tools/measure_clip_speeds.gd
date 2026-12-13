@tool
extends SceneTree
## Measures the ground speed each locomotion clip of assets/animations/humanoid_v1.res covers at 1x,
## on the stance phase of the feet: while a foot is on the ground it moves backwards in the model's
## space at exactly the speed of the body. The result goes into `*_clip_speed` of
## game/data/visual/unit_visual_tuning.tres (a unit moving at that speed shows no foot slide).
##
##   godot --headless --path . --script res://tools/measure_clip_speeds.gd

const MANNEQUIN := "res://assets/models/characters/mannequin/mannequin.glb"
const LIBRARY := "res://assets/animations/humanoid_v1.res"
const CLIPS: PackedStringArray = ["walk", "run", "sprint", "crouch_walk"]
## A foot counts as planted when it is within this height (m) of its lowest point of the cycle.
const STANCE_HEIGHT: float = 0.07


func _init() -> void:
	var model: Node = (load(MANNEQUIN) as PackedScene).instantiate()
	root.add_child(model)
	await process_frame
	var skeleton := model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var library := load(LIBRARY) as AnimationLibrary
	for clip_name: String in CLIPS:
		var anim: Animation = library.get_animation(clip_name)
		var line: String = "%-12s length %.2f s ->" % [clip_name, anim.length]
		for threshold: float in [0.03, 0.05, 0.08]:
			# Backward speed of the planted feet, per frame, both feet together: the median is the ground speed.
			var velocities: Array[float] = []
			for foot_name: String in ["LeftFoot", "RightFoot"]:
				var foot: int = skeleton.find_bone(foot_name)
				var samples: Array[Vector3] = []
				var steps: int = int(round(anim.length * 60.0))
				for i: int in steps + 1:
					_pose(skeleton, anim, minf(float(i) / 60.0, anim.length))
					samples.append(skeleton.get_bone_global_pose(foot).origin)
				var low: float = INF
				for p: Vector3 in samples:
					low = minf(low, p.y)
				for i: int in range(1, samples.size()):
					if samples[i].y < low + threshold and samples[i - 1].y < low + threshold:
						# The model faces +Z: the body goes forward while the planted foot goes to -Z.
						velocities.append(-(samples[i].z - samples[i - 1].z) * 60.0)
			velocities.sort()
			var median: float = velocities[velocities.size() / 2] if not velocities.is_empty() else 0.0
			# Mode of the velocities (bins of 0.5 m/s): the speed shared by the most planted frames.
			var bins: Dictionary = {}
			for v: float in velocities:
				var key: int = int(round(v / 0.5))
				bins[key] = int(bins.get(key, 0)) + 1
			var best_key: int = 0
			var best_n: int = -1
			for key: int in bins:
				if int(bins[key]) > best_n:
					best_n = int(bins[key])
					best_key = key
			line += "  [h<%.2f: %d frames, median %.2f, mode %.1f (%d)]" % [threshold, velocities.size(), median, float(best_key) * 0.5, best_n]
		print(line)
	model.free()
	quit(0)


func _pose(skeleton: Skeleton3D, anim: Animation, time: float) -> void:
	skeleton.reset_bone_poses()
	for i: int in anim.get_track_count():
		var bone: int = skeleton.find_bone(str(anim.track_get_path(i)).get_slice(":", 1))
		if bone < 0:
			continue
		match anim.track_get_type(i):
			Animation.TYPE_ROTATION_3D: skeleton.set_bone_pose_rotation(bone, anim.rotation_track_interpolate(i, time))
			Animation.TYPE_POSITION_3D: skeleton.set_bone_pose_position(bone, anim.position_track_interpolate(i, time))
	skeleton.force_update_all_bone_transforms()
