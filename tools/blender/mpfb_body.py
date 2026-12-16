"""Builds an adult male body with MPFB2 (the MakeHuman plugin for Blender) and exports it as a glTF binary.

    blender5 -b --factory-startup --python-exit-code 1 --python tools/blender/mpfb_body.py -- --out <dir>/mpfb_body_male.glb \
        [--height 1.75] [--age 30] [--muscle 0.55] [--weight 0.45] [--skin young_caucasian_male]  [--eyes low-poly] \
        [--no-face-parts] [--rig game_engine] [--blend <file.blend>] [--report <file.json>]

Needs Blender 5.x with the MPFB extension (bl_ext.user_default.mpfb, 2.0.x) and the CC0 pack "makehuman_system_assets" in the
extension's user data (docs/ASSET_PIPELINE.md 3.4). Nothing is random: the same arguments give the same body.

The body is built once and the shape is final before anything is fitted on it: the macro sliders (gender, age, muscle, weight,
proportions, height, race) are set, the height slider is solved so that the body is `--height` metres tall (the feet on the
floor, the helper geometry hidden), then the skin, the eyes and the face parts are fitted. The rig is the MPFB "game_engine"
skeleton (53 bones, Unreal-like names: pelvis, spine_01..03, neck_01, head, clavicle_l, upperarm_l, lowerarm_l, hand_l,
thigh_l, calf_l, foot_l, ball_l, the three phalanges of each finger). The export bakes the shape keys and the helper mask, so the
glTF holds plain meshes, one armature and the skin weights; the skin material is MPFB's "GAMEENGINE" one (images + Principled).

Units: 1 unit = 1 m, +Y up in the glTF (Blender's exporter converts), the character faces +Z in the glTF.
"""
import argparse
import json
import os
import sys

import addon_utils
import bpy
from mathutils import Vector

ADDON = "bl_ext.user_default.mpfb"


def parse_args() -> argparse.Namespace:
	argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	parser = argparse.ArgumentParser(prog="mpfb_body.py")
	parser.add_argument("--out", required=True, help="glb to write")
	parser.add_argument("--height", type=float, default=1.75, help="body height in metres (soles to the top of the skull)")
	parser.add_argument("--age", type=float, default=30.0, help="age in years (MakeHuman: 1 to 90, 25 is the young adult)")
	parser.add_argument("--muscle", type=float, default=0.55, help="macro slider 0..1 (0.5 is average)")
	parser.add_argument("--weight", type=float, default=0.45, help="macro slider 0..1 (0.5 is average)")
	parser.add_argument("--proportions", type=float, default=0.5, help="macro slider 0..1 (0.5 is average, 1 is idealised)")
	parser.add_argument("--skin", default="young_caucasian_male", help="skin of the system pack (skins/<name>/<name>.mhmat)")
	parser.add_argument("--eyes", default="low-poly", help="eyes asset of the system pack (eyes/<name>/<name>.mhclo)")
	parser.add_argument("--rig", default="game_engine", help="MPFB rig name (data/rigs/standard)")
	parser.add_argument("--no-face-parts", action="store_true", help="no eyebrows, eyelashes, teeth nor tongue")
	parser.add_argument("--blend", default="", help="also save the working .blend here")
	parser.add_argument("--report", default="", help="write measurements (height, bones, vertices, materials) as JSON here")
	return parser.parse_args(argv)


def enable_mpfb() -> None:
	addon_utils.enable(ADDON, default_set=True, persistent=False)
	if ADDON not in sys.modules:
		raise SystemExit("MPFB is not installed or not enabled: " + ADDON)


def mpfb_version() -> str:
	import tomllib
	with open(os.path.join(os.path.dirname(sys.modules[ADDON].__file__), "blender_manifest.toml"), "rb") as handle:
		return tomllib.load(handle)["version"]


def age_to_macro(years: float) -> float:
	# MakeHuman: slider 0 -> 1 year, 0.1875 -> 11, 0.5 -> 25, 1.0 -> 90 (linear between these points).
	points = [(0.0, 1.0), (0.1875, 11.0), (0.5, 25.0), (1.0, 90.0)]
	for (a0, y0), (a1, y1) in zip(points, points[1:]):
		if y0 <= years <= y1:
			return a0 + (years - y0) / (y1 - y0) * (a1 - a0)
	raise SystemExit(f"age {years} out of range")


def z_extent(obj: bpy.types.Object) -> tuple[float, float]:
	"""Lowest and highest Z of the evaluated mesh (shape keys and modifiers included: the Mask modifier hides the helper geometry)."""
	depsgraph = bpy.context.evaluated_depsgraph_get()
	evaluated = obj.evaluated_get(depsgraph)
	mesh = evaluated.to_mesh()
	try:
		zs = [(evaluated.matrix_world @ v.co).z for v in mesh.vertices]
		return min(zs), max(zs)
	finally:
		evaluated.to_mesh_clear()


def make_opaque(obj: bpy.types.Object) -> None:
	"""MPFB's game-engine material links an alpha map (a flat white image for skin, eyes, teeth, tongue): unlink it so that the
	glTF material is OPAQUE, not BLEND (blended skin sorts badly). Eyebrows and eyelashes keep their alpha."""
	for material in obj.data.materials:
		tree = material.node_tree
		for link in [l for l in tree.links if l.to_socket.name == "Alpha"]:
			source = link.from_node
			tree.links.remove(link)
			if not any(l.from_node == source for l in tree.links):
				tree.nodes.remove(source)


def asset_path(asset_dir: str, name: str, extension: str) -> str:
	from bl_ext.user_default.mpfb.services.assetservice import AssetService
	fragment = f"{name}/{name}.{extension}"
	path = AssetService.find_asset_absolute_path(fragment, asset_dir)
	if not path:
		raise SystemExit(f"asset not found: {asset_dir}/{fragment} (is the CC0 system pack installed?)")
	return path


def build(args: argparse.Namespace) -> dict:
	from bl_ext.user_default.mpfb.services.humanservice import HumanService
	from bl_ext.user_default.mpfb.services.targetservice import TargetService
	from bl_ext.user_default.mpfb.services.exportservice import ExportService
	from bl_ext.user_default.mpfb.services.assetservice import AssetService
	AssetService.update_all_asset_lists()

	macros = TargetService.get_default_macro_info_dict()
	macros.update({"gender": 1.0, "age": age_to_macro(args.age), "muscle": args.muscle, "weight": args.weight,
			"proportions": args.proportions, "height": 0.5, "race": {"asian": 0.0, "caucasian": 1.0, "african": 0.0}})
	basemesh = HumanService.create_human(mask_helpers=True, detailed_helpers=True, extra_vertex_groups=True, feet_on_ground=True,
			scale=0.1, macro_detail_dict=macros)

	# The height grows with the slider (a kink at 0.5, so no secant step): bisection to 0.2 mm.
	from bl_ext.user_default.mpfb.entities.objectproperties import HumanObjectProperties

	def height_at(slider: float) -> float:
		HumanObjectProperties.set_value("height", slider, entity_reference=basemesh)
		TargetService.reapply_macro_details(basemesh)
		low_z, high_z = z_extent(basemesh)
		return high_z - low_z

	low, high = 0.0, 1.0
	h_low, h_high = height_at(low), height_at(high)
	if not (h_low <= args.height <= h_high):
		raise SystemExit(f"height {args.height} m is outside what the sliders give for this body ({h_low:.3f}-{h_high:.3f} m)")
	for _ in range(24):
		slider = (low + high) / 2.0
		h = height_at(slider)
		if abs(h - args.height) < 0.0002:
			break
		if h < args.height:
			low = slider
		else:
			high = slider
	final_height = height_at(slider)

	# The sole must stay on the floor after the height change.
	basemesh.location.z -= z_extent(basemesh)[0]
	bpy.context.view_layer.update()
	bpy.ops.object.select_all(action="DESELECT")
	basemesh.select_set(True)
	bpy.context.view_layer.objects.active = basemesh
	bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

	armature = HumanService.add_builtin_rig(basemesh, args.rig, import_weights=True)

	skin = asset_path("skins", args.skin, "mhmat")
	HumanService.set_character_skin(skin, basemesh, skin_type="GAMEENGINE")

	parts = []
	eyes = HumanService.add_mhclo_asset(asset_path("eyes", args.eyes, "mhclo"), basemesh, asset_type="Eyes", material_type="GAMEENGINE",
			subdiv_levels=0)
	parts.append(eyes)
	if not args.no_face_parts:
		for directory, name, kind in (("eyebrows", "eyebrow001", "Eyebrows"), ("eyelashes", "eyelashes01", "Eyelashes"),
				("teeth", "teeth_base", "Teeth"), ("tongue", "tongue01", "Tongue")):
			parts.append(HumanService.add_mhclo_asset(asset_path(directory, name, "mhclo"), basemesh, asset_type=kind,
					material_type="GAMEENGINE", subdiv_levels=0))

	# Export copy: bake the shape keys and the helper mask into plain meshes.
	ExportService.bake_modifiers_remove_helpers(basemesh, bake_masks=True, bake_subdiv=False, remove_helpers=True)
	for obj in [basemesh] + parts:
		if obj.type == "MESH" and obj.data.shape_keys:
			TargetService.bake_targets(obj)

	for obj in [basemesh] + [p for p in parts if "eyebrow" not in p.name.lower() and "eyelash" not in p.name.lower()]:
		make_opaque(obj)

	basemesh.name = "MpfbBody"
	armature.name = armature.data.name = "MpfbSkeleton"
	for obj in parts:
		obj.name = "Mpfb" + obj.name.split(".")[-1].capitalize()

	report = {
		"blender": bpy.app.version_string,
		"mpfb": mpfb_version(),
		"height_slider": slider, "height_m": final_height, "age_years": args.age, "skin": args.skin, "rig": args.rig,
		"bones": [b.name for b in armature.data.bones],
		"meshes": {obj.name: {"vertices": len(obj.data.vertices), "triangles": sum(len(p.vertices) - 2 for p in obj.data.polygons),
				"materials": [m.name for m in obj.data.materials if m]} for obj in [basemesh] + parts},
	}
	return report, basemesh, armature, parts


def export(args: argparse.Namespace, basemesh, armature, parts) -> None:
	os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
	bpy.ops.object.select_all(action="DESELECT")
	for obj in [armature, basemesh] + parts:
		obj.select_set(True)
	bpy.context.view_layer.objects.active = armature
	bpy.ops.export_scene.gltf(filepath=args.out, export_format="GLB", use_selection=True, export_apply=False, export_skins=True,
			export_animations=False, export_yup=True, export_image_format="AUTO", export_cameras=False, export_lights=False)


def main() -> None:
	args = parse_args()
	enable_mpfb()
	bpy.ops.wm.read_factory_settings(use_empty=True)
	report, basemesh, armature, parts = build(args)
	if args.blend:
		bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.blend), copy=True)
	export(args, basemesh, armature, parts)
	if args.report:
		with open(args.report, "w", encoding="utf-8") as handle:
			json.dump(report, handle, indent=1, sort_keys=True)
	print("MPFB_BODY " + json.dumps({k: report[k] for k in ("height_m", "age_years", "rig")}) + f" bones={len(report['bones'])}")


main()
