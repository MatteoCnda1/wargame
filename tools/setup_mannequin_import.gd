@tool
extends SceneTree
## Writes the BoneMaps (rig -> Godot humanoid profile) and the glTF import options
## that retarget the Quaternius sources onto SkeletonProfileHumanoid.
##
## Run once after copying the sources (see docs/ASSET_PIPELINE.md §4), then import:
##   godot --headless --path . --script res://tools/setup_mannequin_import.gd
##   godot --headless --path . --import
## Any other source (Mixamo, the MPFB2 soldier of phase 4) only needs its own BoneMap
## and the same options, and its animations will play on the same skeleton.

const MANNEQUIN_DIR := "res://assets/models/characters/mannequin/"
const SOLDIER_DIR := "res://assets/models/characters/mpfb/"
const ANIM_DIR := "res://assets/animations/"

# profile bone -> source bone, for the 3-bone-per-finger humanoid profile.
const FINGERS: Dictionary = {
	"Thumb": ["Metacarpal", "Proximal", "Distal"],
	"Index": ["Proximal", "Intermediate", "Distal"],
	"Middle": ["Proximal", "Intermediate", "Distal"],
	"Ring": ["Proximal", "Intermediate", "Distal"],
	"Little": ["Proximal", "Intermediate", "Distal"],
}


func _init() -> void:
	# UAL2 / mannequin rig (Unreal-like names).
	var ual2: Dictionary = {
		"Root": "root", "Hips": "pelvis", "Spine": "spine_01", "Chest": "spine_02", "UpperChest": "spine_03",
		"Neck": "neck_01", "Head": "Head",
	}
	for side: String in ["Left", "Right"]:
		var s: String = "l" if side == "Left" else "r"
		ual2[side + "Shoulder"] = "clavicle_" + s
		ual2[side + "UpperArm"] = "upperarm_" + s
		ual2[side + "LowerArm"] = "lowerarm_" + s
		ual2[side + "Hand"] = "hand_" + s
		ual2[side + "UpperLeg"] = "thigh_" + s
		ual2[side + "LowerLeg"] = "calf_" + s
		ual2[side + "Foot"] = "foot_" + s
		ual2[side + "Toes"] = "ball_" + s
		var src_fingers: Dictionary = {"Thumb": "thumb", "Index": "index", "Middle": "middle", "Ring": "ring", "Little": "pinky"}
		for finger: String in FINGERS:
			var parts: Array = FINGERS[finger]
			for i in parts.size():
				ual2["%s%s%s" % [side, finger, parts[i]]] = "%s_%02d_%s" % [src_fingers[finger], i + 1, s]
	# UAL1 rig (Rigify DEF- names).
	var ual1: Dictionary = {
		"Root": "root", "Hips": "DEF-hips", "Spine": "DEF-spine.001", "Chest": "DEF-spine.002", "UpperChest": "DEF-spine.003",
		"Neck": "DEF-neck", "Head": "DEF-head",
	}
	for side: String in ["Left", "Right"]:
		var s: String = "L" if side == "Left" else "R"
		ual1[side + "Shoulder"] = "DEF-shoulder." + s
		ual1[side + "UpperArm"] = "DEF-upper_arm." + s
		ual1[side + "LowerArm"] = "DEF-forearm." + s
		ual1[side + "Hand"] = "DEF-hand." + s
		ual1[side + "UpperLeg"] = "DEF-thigh." + s
		ual1[side + "LowerLeg"] = "DEF-shin." + s
		ual1[side + "Foot"] = "DEF-foot." + s
		ual1[side + "Toes"] = "DEF-toe." + s
		var src_fingers1: Dictionary = {"Thumb": "thumb", "Index": "f_index", "Middle": "f_middle", "Ring": "f_ring", "Little": "f_pinky"}
		for finger: String in FINGERS:
			var parts1: Array = FINGERS[finger]
			for i in parts1.size():
				ual1["%s%s%s" % [side, finger, parts1[i]]] = "DEF-%s.%02d.%s" % [src_fingers1[finger], i + 1, s]
	_write("res://assets/animations/bone_map_ual2.tres", ual2)
	_write("res://assets/animations/bone_map_ual1.tres", ual1)
	# MPFB2 `game_engine` rig (tools/blender/mpfb_soldier.py): the same Unreal-like names as UAL2, two differ (the root and the head).
	var mpfb: Dictionary = ual2.duplicate()
	mpfb["Root"] = "Root"
	mpfb["Head"] = "head"
	_write("res://assets/animations/bone_map_mpfb.tres", mpfb)
	# (path of the glTF, skeleton node path, bone map, import animations)
	_write_import("res://assets/animations/source/ual1.glb", "Rig/Skeleton3D", "res://assets/animations/bone_map_ual1.tres", true)
	_write_import("res://assets/animations/source/ual2.glb", "Armature/Skeleton3D", "res://assets/animations/bone_map_ual2.tres", true)
	_write_import(MANNEQUIN_DIR + "mannequin.glb", "Armature/Skeleton3D", "res://assets/animations/bone_map_ual2.tres", false)
	# The soldier: the levels of detail are made in Blender (the engine's own would be a second set, `generate_lods` off), no normal map on it
	# (the skins are albedo only), no animation (they come from the library).
	_write_import(SOLDIER_DIR + "soldier_body.glb", "MpfbSkeleton/Skeleton3D", "res://assets/animations/bone_map_mpfb.tres", false,
			{"meshes/generate_lods": false, "meshes/ensure_tangents": false})
	# The skins (eleven 2048 x 2048) and the atlas of the face: VRAM compressed with mipmaps. Uncompressed and without mipmaps they weigh 138 MB of video memory and
	# shimmer at the distance of levels 1 and 2 (lot `mpfb2-body`, review of 18/12/2026).
	var dir := DirAccess.open(SOLDIER_DIR + "skins")
	if dir != null:
		for file: String in dir.get_files():
			if file.ends_with(".jpg"):
				_write_texture_import(SOLDIER_DIR + "skins/" + file)
	_write_texture_import(SOLDIER_DIR + "face_atlas.png")
	quit()


func _write(path: String, mapping: Dictionary) -> void:
	var bone_map := BoneMap.new()
	bone_map.profile = SkeletonProfileHumanoid.new()
	for profile_bone: String in mapping:
		bone_map.set_skeleton_bone_name(profile_bone, mapping[profile_bone])
	var err: Error = ResourceSaver.save(bone_map, path)
	print("bone map ", path, " -> ", error_string(err))


func _write_import(glb: String, skeleton_path: String, bone_map_path: String, with_animations: bool, extra: Dictionary = {}) -> void:
	var cfg := ConfigFile.new()
	var import_path: String = glb + ".import"
	if cfg.load(import_path) != OK:
		push_error("run `godot --headless --import` once first: %s missing" % import_path)
		return
	var bone_map: BoneMap = load(bone_map_path)
	cfg.set_value("params", "animation/import", with_animations)
	cfg.set_value("params", "animation/fps", 30)
	cfg.set_value("params", "animation/remove_immutable_tracks", false)
	cfg.set_value("params", "_subresources", {
		"nodes": {
			"PATH:" + skeleton_path: {
				"retarget/bone_map": bone_map,
				"retarget/rest_fixer/fix_silhouette/enable": false,
			},
		},
	})
	for key: String in extra:
		cfg.set_value("params", key, extra[key])
	cfg.save(import_path)
	print("import options ", import_path)


## VRAM compression (BPTC on the desktop) and mipmaps for an albedo texture.
func _write_texture_import(texture: String) -> void:
	var cfg := ConfigFile.new()
	var import_path: String = texture + ".import"
	if cfg.load(import_path) != OK:
		push_error("run `godot --headless --import` once first: %s missing" % import_path)
		return
	cfg.set_value("params", "compress/mode", 2)
	cfg.set_value("params", "compress/high_quality", true)
	cfg.set_value("params", "mipmaps/generate", true)
	cfg.save(import_path)
	print("texture import ", import_path)
