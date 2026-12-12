@tool
extends SceneTree
## Lists the fast sword arcs ("strikes") of the source clips: the windows where the blade tip moves
## faster than 4 m/s, with the tip in the unit's frame (right, up, forward) at both ends. Used to choose
## the arcs of tools/build_animation_library.gd.
##   godot --headless --path . --script res://tools/find_strikes.gd

const MANNEQUIN := "res://assets/models/characters/mannequin/mannequin.glb"
const SOURCES: Dictionary = {"u1": "res://assets/animations/source/ual1.glb", "u2": "res://assets/animations/source/ual2.glb"}
const CLIPS: Array = [["u1", "Sword_Attack"], ["u2", "Sword_Regular_A"], ["u2", "Sword_Regular_B"], ["u2", "Sword_Regular_C"],
		["u2", "Sword_Regular_Combo"], ["u2", "Melee_Hook"], ["u1", "Punch_Cross"], ["u2", "TreeChopping"]]
const TIP_LOCAL := Vector3(0.0, 1.1, 0.0)
const STEP: float = 0.01
const MIN_SPEED: float = 4.0


func _init() -> void:
	var model: Node = (load(MANNEQUIN) as PackedScene).instantiate()
	root.add_child(model)
	await process_frame
	var skeleton := model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var tuning: Resource = load("res://game/data/visual/unit_visual_tuning.tres")
	var grip := Transform3D(Basis.from_euler((tuning.get("weapon_rotation_degrees") as Vector3) * PI / 180.0), tuning.get("weapon_offset"))
	var hand: int = skeleton.find_bone("RightHand")
	for entry: Array in CLIPS:
		var scene: Node = (load(SOURCES[entry[0]]) as PackedScene).instantiate()
		var player: AnimationPlayer = scene.find_children("*", "AnimationPlayer", true, false)[0]
		var anim: Animation = player.get_animation(entry[1])
		var times: Array[float] = []
		var tips: Array[Vector3] = []
		var t: float = 0.0
		while t <= anim.length + 0.0001:
			skeleton.reset_bone_poses()
			for i: int in anim.get_track_count():
				var bone: int = skeleton.find_bone(str(anim.track_get_path(i)).get_slice(":", 1))
				if bone < 0 or str(anim.track_get_path(i)).contains("Root"):
					continue
				var type: int = anim.track_get_type(i)
				if type == Animation.TYPE_ROTATION_3D:
					skeleton.set_bone_pose_rotation(bone, anim.rotation_track_interpolate(i, t))
				elif type == Animation.TYPE_POSITION_3D and bone == skeleton.find_bone("Hips"):
					skeleton.set_bone_pose_position(bone, anim.position_track_interpolate(i, t))
			skeleton.force_update_all_bone_transforms()
			var tip: Vector3 = skeleton.get_bone_global_pose(hand) * grip * TIP_LOCAL
			times.append(t)
			tips.append(Vector3(-tip.x, tip.y, tip.z)) # right, up, forward
			t += STEP
		var start: int = -1
		print("== %s %s (%.2f s)" % [entry[0], entry[1], anim.length])
		for i: int in range(1, tips.size() + 1):
			var fast: bool = i < tips.size() and tips[i].distance_to(tips[i - 1]) / STEP > MIN_SPEED
			if fast and start < 0:
				start = i - 1
			elif not fast and start >= 0:
				var a: Vector3 = tips[start]
				var b: Vector3 = tips[i - 1]
				var peak: float = 0.0
				for j: int in range(start + 1, i):
					peak = maxf(peak, tips[j].distance_to(tips[j - 1]) / STEP)
				if i - 1 - start >= 3:
					print("  %.2f-%.2f  from r%+.2f u%.2f f%+.2f  to r%+.2f u%.2f f%+.2f   len %.2f m  peak %.1f m/s" % [times[start], times[i - 1], a.x, a.y, a.z, b.x, b.y, b.z, a.distance_to(b), peak])
				start = -1
	model.free()
	quit(0)
