"""Builds the soldier body of the game (phase 2b step 4, lot `mpfb2-body`) with MPFB2 and exports it as a glTF binary.

    blender5 -b --factory-startup --python-exit-code 1 --python tools/blender/mpfb_soldier.py -- --out <dir>/soldier_body.glb [--report <json>] [--blend <file>]

It is built on `tools/blender/mpfb_body.py` (same MPFB, same `game_engine` skeleton), then makes what the game needs:

* **the body**: 1.72 m (the project average; the game scales it +-6 cm per soldier at display time), a man-at-arms' build (muscle 0.70,
  weight 0.50), the upper arm lengthened with MPFB's own `measure-upperarm-length-incr` target (the base mesh has an upper arm of 0.249 m,
  20 % shorter than the anthropometric 0.32 m; the forearm and the hand were right);
* **the rest pose**: the `game_engine` skeleton rests in an A pose with the elbow bent 46 degrees, Godot's humanoid profile rests in a T.
  The arms are brought to a T (arms straight along X, the thumbs forward, the palms down) by posing the bones and applying the
  pose as the rest pose, on every mesh: the animations of the project (Quaternius, retargeted on the profile) then play on this body as they play on the mannequin;
* **clothes**: a linen shirt (chemise, to mid-thigh, long sleeves to the wrist) and braies (linen drawers to below the knee), cut from the body
  itself, pushed out along the normals (looser at the hem and the cuffs), with the weights of the body under them: provisional, until
  the lot `scripted-armour` brings the gambeson and the plates;
* **levels of detail**: LOD0 (the body 8 k triangles, the face parts), LOD1 (3 k, the eyes), LOD2 (1.2 k), made with the Decimate modifier
  (collapse, symmetric, the UV seams kept; the skin weights are interpolated by the modifier);
* **one face material**: the eyes, eyebrows, eyelashes, teeth and tongue share one 2048 x 1024 atlas (their UVs are remapped) and one material;
* **no textures in the glTF**: the skins (CC0 packs `makehuman_system_assets` and `skins02`) are copied by `tools/build_soldier_body.py`, the
  materials are made in Godot (`game/data/visual/soldier_*.tres`).

Names in the glTF: armature `MpfbSkeleton`; meshes `BodyLod0..2` (material `Skin`), `ClothLod0..2` (material `Cloth`), `FaceLod0`, `FaceLod1`
(material `Face`).

Units: 1 unit = 1 m, +Y up in the glTF, the character faces +Z. Nothing is random: same Blender, same MPFB, same arguments, same file.
"""
import argparse
import importlib.util
import json
import math
import os
import sys

import bmesh
import bpy
import mathutils
from mathutils import bvhtree
import numpy

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("mpfb_body", os.path.join(HERE, "mpfb_body.py"))
mpfb_body = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mpfb_body)

HEIGHT = 1.72
MUSCLE = 0.70
WEIGHT = 0.50
UPPER_ARM = 0.5
LOD_BODY_TRIANGLES = (8000, 3000, 1200)
LOD_CLOTH_TRIANGLES = (3600, 1500, 700)
TEETH_TRIANGLES = 700
TONGUE_TRIANGLES = 260


def parse_args() -> argparse.Namespace:
	argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	parser = argparse.ArgumentParser(prog="mpfb_soldier.py")
	parser.add_argument("--out", required=True, help="glb to write")
	parser.add_argument("--report", default="", help="measurements as JSON")
	parser.add_argument("--blend", default="", help="also save the working .blend")
	parser.add_argument("--atlas", default="", help="also write the face atlas (png) here")
	return parser.parse_args(argv)


# ---------------------------------------------------------------- the T pose

def world_pos(armature: bpy.types.Object, pose_bone: bpy.types.PoseBone, tail: bool = False) -> mathutils.Vector:
	return armature.matrix_world @ (pose_bone.tail if tail else pose_bone.head)


def rotate_about(armature: bpy.types.Object, pose_bone: bpy.types.PoseBone, pivot: mathutils.Vector, rotation: mathutils.Quaternion) -> None:
	"""Rotates `pose_bone` (and so its children) about the world point `pivot`."""
	move = mathutils.Matrix.Translation(pivot) @ rotation.to_matrix().to_4x4() @ mathutils.Matrix.Translation(-pivot)
	pose_bone.matrix = armature.matrix_world.inverted() @ (move @ (armature.matrix_world @ pose_bone.matrix))
	bpy.context.view_layer.update()


def to_t_pose(armature: bpy.types.Object) -> dict:
	"""Poses the arms into a T: the upper arm, the forearm and the hand along the X axis (straight), then the roll of the hand so that the
	thumb points forward and the palm down. Returns what was measured (the angles, in degrees)."""
	bpy.context.view_layer.objects.active = armature
	bpy.ops.object.mode_set(mode="POSE")
	measured = {}
	for side, sign in (("l", 1.0), ("r", -1.0)):
		pose = armature.pose.bones
		target = mathutils.Vector((sign, 0.0, 0.0))
		chain = ((f"upperarm_{side}", f"lowerarm_{side}"), (f"lowerarm_{side}", f"hand_{side}"), (f"hand_{side}", f"middle_01_{side}"))
		for name, child in chain:
			bone = pose[name]
			head = world_pos(armature, bone)
			current = (world_pos(armature, pose[child]) - head).normalized()
			angle = math.degrees(current.angle(target))
			measured[f"{name}_to_T_deg"] = round(angle, 2)
			rotate_about(armature, bone, head, current.rotation_difference(target))
		# Roll of the hand about the X axis: the line from the index knuckle to the little finger knuckle must run backwards (+Y in Blender: the
		# character faces -Y), so that the thumb is in front.
		hand = pose[f"hand_{side}"]
		head = world_pos(armature, hand)
		across = world_pos(armature, pose[f"pinky_01_{side}"]) - world_pos(armature, pose[f"index_01_{side}"])
		across = mathutils.Vector((0.0, across.y, across.z)).normalized()
		roll = across.angle(mathutils.Vector((0.0, 1.0, 0.0)))
		signed = roll if across.z * sign * -1.0 >= 0 else -roll
		measured[f"hand_{side}_roll_deg"] = round(math.degrees(signed), 2)
		rotate_about(armature, hand, head, mathutils.Quaternion((1.0, 0.0, 0.0), signed * sign))
	bpy.ops.object.mode_set(mode="OBJECT")
	return measured


def bake_pose_as_rest(armature: bpy.types.Object, meshes: list) -> None:
	"""The posed meshes become the rest meshes (the evaluated vertices of the Armature modifier), then the pose becomes the rest pose."""
	bpy.context.view_layer.update()
	depsgraph = bpy.context.evaluated_depsgraph_get()
	for obj in meshes:
		evaluated = obj.evaluated_get(depsgraph)
		coords = numpy.empty(len(obj.data.vertices) * 3, dtype=numpy.float32)
		evaluated.data.vertices.foreach_get("co", coords)
		if len(evaluated.data.vertices) != len(obj.data.vertices):
			raise SystemExit(f"{obj.name}: the evaluated mesh has another vertex count")
		obj.data.vertices.foreach_set("co", coords)
		obj.data.update()
	bpy.context.view_layer.objects.active = armature
	bpy.ops.object.mode_set(mode="POSE")
	bpy.ops.pose.armature_apply(selected=False)
	bpy.ops.object.mode_set(mode="OBJECT")
	bpy.context.view_layer.update()


def centre_spine_pivots(armature: bpy.types.Object, body: bpy.types.Object, report: dict) -> None:
	"""The spine bones of the `game_engine` rig lie 4 to 7 cm behind the middle of the trunk (they follow the vertebral column). The animations turn
	and lean the upper body about them, which swings the shoulders sideways by 6 to 9 cm when the trunk turns by 40 degrees (the mannequin's spine runs
	through the middle of its trunk: the shield arm, the bow arm and the volumes of the simulation were set for that). Each spine bone is moved, head and
	tail together (so its axes stay the same), to the middle of the trunk at its height; the mesh and the weights do not change (the rest pose is the pose)."""
	bpy.context.view_layer.update()
	coords = numpy.array([tuple(body.matrix_world @ v.co) for v in body.data.vertices])
	moved = {}
	bpy.context.view_layer.objects.active = armature
	bpy.ops.object.mode_set(mode="EDIT")
	for name in ("spine_01", "spine_02", "spine_03"):
		bone = armature.data.edit_bones[name]
		height = bone.head.z
		slab = coords[(abs(coords[:, 2] - height) < 0.03) & (abs(coords[:, 0]) < 0.14)]
		if not len(slab):
			raise SystemExit(f"no trunk at the height of {name}")
		middle = (float(slab[:, 1].min()) + float(slab[:, 1].max())) * 0.5
		shift = mathutils.Vector((0.0, middle - bone.head.y, 0.0))
		bone.use_connect = False
		moved[name] = round(shift.y, 4)
		bone.head += shift
		bone.tail += shift
	bpy.ops.object.mode_set(mode="OBJECT")
	bpy.context.view_layer.update()
	report["spine_pivot_shift_m"] = moved


# ---------------------------------------------------------------- measurements and helpers

def bone_names(armature: bpy.types.Object) -> set:
	return {b.name for b in armature.data.bones}


def dominant_bones(obj: bpy.types.Object, names: set) -> list:
	"""The bone of the biggest skin weight of each vertex (None when it has none of the skeleton)."""
	groups = {g.index: g.name for g in obj.vertex_groups if g.name in names}
	result = []
	for v in obj.data.vertices:
		best, best_w = None, 0.0
		for g in v.groups:
			if g.group in groups and g.weight > best_w:
				best, best_w = groups[g.group], g.weight
		result.append(best)
	return result


def triangles(obj: bpy.types.Object) -> int:
	return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def copy_object(obj: bpy.types.Object, name: str) -> bpy.types.Object:
	copy = obj.copy()
	copy.data = obj.data.copy()
	copy.name = name
	copy.data.name = name
	bpy.context.scene.collection.objects.link(copy)
	return copy


def keep_faces(obj: bpy.types.Object, keep: set) -> None:
	"""Deletes every face of `obj` whose index is not in `keep`, and the vertices left alone."""
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	bm.faces.ensure_lookup_table()
	bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
	bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
	bm.to_mesh(obj.data)
	bm.free()
	obj.data.update()


def triangulate(obj: bpy.types.Object) -> None:
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	bmesh.ops.triangulate(bm, faces=bm.faces[:])
	bm.to_mesh(obj.data)
	bm.free()
	obj.data.update()


def decimate(obj: bpy.types.Object, armature: bpy.types.Object, target: int) -> None:
	"""Collapse decimation to about `target` triangles: symmetric, the UV seams kept, the vertex groups interpolated by the modifier."""
	triangulate(obj)
	before = triangles(obj)
	if before <= target:
		return
	for modifier in list(obj.modifiers):
		obj.modifiers.remove(modifier)
	modifier = obj.modifiers.new("Decimate", "DECIMATE")
	modifier.decimate_type = "COLLAPSE"
	modifier.ratio = target / before
	modifier.use_collapse_triangulate = True
	modifier.use_symmetry = True
	modifier.symmetry_axis = "X"
	modifier.delimit = {"UV", "SHARP"} if obj.data.uv_layers else set()
	bpy.context.view_layer.objects.active = obj
	bpy.ops.object.select_all(action="DESELECT")
	obj.select_set(True)
	bpy.ops.object.modifier_apply(modifier="Decimate")
	arm_mod = obj.modifiers.new("Armature", "ARMATURE")
	arm_mod.object = armature


def smooth_field(bm: bmesh.types.BMesh, values: list, rounds: int) -> list:
	for _ in range(rounds):
		nxt = values[:]
		for v in bm.verts:
			ring = [e.other_vert(v).index for e in v.link_edges]
			if ring:
				nxt[v.index] = 0.5 * values[v.index] + 0.5 * sum(values[i] for i in ring) / len(ring)
		values = nxt
	return values


def smoothstep(a: float, b: float, x: float) -> float:
	t = min(1.0, max(0.0, (x - a) / (b - a)))
	return t * t * (3.0 - 2.0 * t)


def inflate(obj: bpy.types.Object, thickness) -> None:
	"""Pushes every vertex of `obj` out along its normal by thickness(vertex position, normal) metres (the field is smoothed)."""
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	bm.normal_update()
	bm.verts.ensure_lookup_table()
	field = smooth_field(bm, [thickness(v.co, v.normal) for v in bm.verts], 3)
	for v in bm.verts:
		v.co = v.co + v.normal * field[v.index]
	bm.to_mesh(obj.data)
	bm.free()
	obj.data.update()


def border_planes(obj: bpy.types.Object, planes: tuple) -> dict:
	"""vertex index -> (axis, value) for the border vertices that lie on one of the cutting planes `planes` ((axis, value) pairs): to be called before `inflate`."""
	fixed = {}
	for v in obj.data.vertices:
		for axis, value in planes:
			if abs(v.co[axis] - value) < 0.0005:
				fixed[v.index] = (axis, v.co[axis])
				break
	return fixed


def drape(obj: bpy.types.Object, body: bpy.types.Object, rounds: int, factor: float, gap, fixed: dict) -> None:
	"""Makes the shell of a garment hang like linen instead of following the muscles: the vertices are smoothed (Laplacian, `rounds` times by `factor`, the
	hem and the cuffs too, so that the border has no points), then none is left nearer than `gap(position)` metres to the skin (nearest point of the body,
	along its normal): the cloth bridges the hollows between the pectorals, the buttocks and the groin and rests on what sticks out."""
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	bm.verts.ensure_lookup_table()
	tree = bvhtree.BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
	for _ in range(rounds):
		nxt = [v.co.copy() for v in bm.verts]
		for v in bm.verts:
			ring = [e.other_vert(v).co for e in v.link_edges]
			if ring:
				mean = sum(ring, mathutils.Vector()) / len(ring)
				nxt[v.index] = v.co.lerp(mean, factor)
		for v in bm.verts:
			v.co = nxt[v.index]
			if v.index in fixed:
				v.co[fixed[v.index][0]] = fixed[v.index][1]
		for v in bm.verts:
			hit = tree.find_nearest(v.co)
			if hit[0] is not None:
				needed = gap(v.co)
				signed = (v.co - hit[0]).dot(hit[1])
				if signed < needed:
					v.co = hit[0] + hit[1] * needed
					if v.index in fixed:
						v.co[fixed[v.index][0]] = fixed[v.index][1]
	bm.to_mesh(obj.data)
	bm.free()
	obj.data.update()


def smooth_weights(obj: bpy.types.Object, armature: bpy.types.Object, rounds: int, factor: float, region) -> None:
	"""Smooths the skin weights of the vertices where `region(position)` is true (every vertex group of the skeleton, averaged with the neighbours, then
	normalised): a garment does not follow the muscle under it, so the buttock that swings with the thigh does not make the braies bulge."""
	names = bone_names(armature)
	groups = {g.index: g.name for g in obj.vertex_groups if g.name in names}
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	bm.verts.ensure_lookup_table()
	layer = bm.verts.layers.deform.verify()
	for _ in range(rounds):
		nxt = []
		for v in bm.verts:
			own = {g: w for g, w in v[layer].items() if g in groups}
			if not region(v.co):
				nxt.append(own)
				continue
			total = {g: w * (1.0 - factor) for g, w in own.items()}
			ring = [e.other_vert(v) for e in v.link_edges]
			for other in ring:
				for g, w in other[layer].items():
					if g in groups:
						total[g] = total.get(g, 0.0) + w * factor / len(ring)
			nxt.append(total)
		for v in bm.verts:
			for g in list(v[layer].keys()):
				if g in groups:
					del v[layer][g]
			norm = sum(nxt[v.index].values())
			if norm > 0.0:
				for g, w in nxt[v.index].items():
					if w / norm > 0.002:
						v[layer][g] = w / norm
	bm.to_mesh(obj.data)
	bm.free()
	obj.data.update()


def crotch_height(body: bpy.types.Object) -> float:
	"""Where the legs part: the lowest vertex of the body within 3 cm of the median plane, above the knees."""
	return min(v.co.z for v in body.data.vertices if abs(v.co.x) < 0.03 and 0.6 < v.co.z < 1.0)


# ---------------------------------------------------------------- clothes

NECK_Z = 1.43      # the neckline of the shirt (m)
KNEE_Z = 0.46      # the bottom of the braies (m)
CUFF_BACK = 0.025  # the cuffs stop this far (m) before the wrist joint


def cut(obj: bpy.types.Object, point: tuple, normal: tuple, keep_normal_side: bool) -> None:
	"""Cuts `obj` along a plane (the new edge follows the plane exactly, the weights are interpolated) and removes one side."""
	bm = bmesh.new()
	bm.from_mesh(obj.data)
	geometry = bm.verts[:] + bm.edges[:] + bm.faces[:]
	bmesh.ops.bisect_plane(bm, geom=geometry, dist=0.00005, plane_co=point, plane_no=normal,
			clear_inner=keep_normal_side, clear_outer=not keep_normal_side)
	bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
	bm.to_mesh(obj.data)
	bm.free()
	obj.data.update()


def make_clothes(body: bpy.types.Object, armature: bpy.types.Object, report: dict) -> tuple:
	"""Returns (shirt, braies, body without the skin they hide). The garments are cut from the body along planes (clean hems, no staircase), so their
	weights are the body's."""
	hem = crotch_height(body) + 0.05
	cuff_x = abs(armature.data.bones["lowerarm_l"].tail_local.x) - CUFF_BACK
	braies_top = hem + 0.04
	report["hem_height_m"] = round(hem, 3)

	shirt = copy_object(body, "ShirtHigh")
	cut(shirt, (0, 0, hem), (0, 0, 1), True)
	cut(shirt, (0, 0, NECK_Z), (0, 0, 1), False)
	cut(shirt, (cuff_x, 0, 0), (1, 0, 0), False)
	cut(shirt, (-cuff_x, 0, 0), (1, 0, 0), True)
	braies = copy_object(body, "BraiesHigh")
	cut(braies, (0, 0, KNEE_Z), (0, 0, 1), True)
	cut(braies, (0, 0, braies_top), (0, 0, 1), False)

	def shirt_thickness(co: mathutils.Vector, normal: mathutils.Vector) -> float:
		if abs(co.x) > 0.17 and co.z > 1.3:  # sleeve: loose towards the cuff
			return 0.014 + 0.022 * smoothstep(0.25, cuff_x, abs(co.x))
		skirt = 0.045 * (1.0 - smoothstep(hem, hem + 0.30, co.z))  # the body of the shirt flares towards the hem
		return 0.022 + skirt

	def braies_thickness(co: mathutils.Vector, normal: mathutils.Vector) -> float:
		towards_middle = max(0.0, -math.copysign(1.0, co.x) * normal.x)
		loose = 0.018 + 0.026 * (1.0 - smoothstep(KNEE_Z, braies_top, co.z))
		return loose * (1.0 - 0.7 * towards_middle)

	def shirt_gap(co: mathutils.Vector) -> float:
		return 0.013 + (0.012 if co.z < hem + 0.30 else 0.0)

	def braies_gap(co: mathutils.Vector) -> float:
		return 0.010 + 0.016 * (1.0 - smoothstep(KNEE_Z, braies_top, co.z))

	shirt_fixed = border_planes(shirt, ((2, hem), (2, NECK_Z), (0, cuff_x), (0, -cuff_x)))
	braies_fixed = border_planes(braies, ((2, KNEE_Z), (2, braies_top)))
	inflate(shirt, shirt_thickness)
	inflate(braies, braies_thickness)
	drape(shirt, body, 26, 0.55, shirt_gap, shirt_fixed)
	drape(braies, body, 30, 0.55, braies_gap, braies_fixed)
	# Hips and thighs: the weights of the garment are smoothed over the pelvis, so that the support leg does not make a buttock stand out of the braies.
	hips = lambda co: hem - 0.18 < co.z < hem + 0.28
	smooth_weights(braies, armature, 8, 0.6, hips)
	smooth_weights(shirt, armature, 6, 0.6, hips)

	# The skin under the garments is never seen: its faces go, except the three rings of faces along the border of each garment (a sleeve that
	# swings must not show the inside of the body), which stay.
	def under_shirt(co: mathutils.Vector) -> bool:
		return hem <= co.z <= NECK_Z and abs(co.x) <= cuff_x

	def under_braies(co: mathutils.Vector) -> bool:
		return KNEE_Z <= co.z < hem

	covered = set()
	for p in body.data.polygons:
		if all(under_shirt(body.data.vertices[i].co) or under_braies(body.data.vertices[i].co) for i in p.vertices):
			covered.add(p.index)
	inside = set(covered)
	for _ in range(3):
		border_verts = {i for p in body.data.polygons if p.index not in inside for i in p.vertices}
		inside = {i for i in inside if not any(v in border_verts for v in body.data.polygons[i].vertices)}
	skin = copy_object(body, "SkinHigh")
	keep_faces(skin, {p.index for p in body.data.polygons} - inside)
	report["skin_faces_hidden"] = len(inside)
	return shirt, braies, skin


def join(objects: list, name: str) -> bpy.types.Object:
	bpy.ops.object.select_all(action="DESELECT")
	for obj in objects:
		obj.select_set(True)
	bpy.context.view_layer.objects.active = objects[0]
	bpy.ops.object.join()
	joined = bpy.context.view_layer.objects.active
	joined.name = joined.data.name = name
	return joined


# ---------------------------------------------------------------- face parts and the atlas

ATLAS_TILE = 512
ATLAS_SIZE = (2048, 1024)
ATLAS_MARGIN = 3.0 / 512.0  # fraction of a tile left unused along each edge (mip maps do not bleed one tile into the next)
FACE_TILES = (("MpfbLow-poly", 0, 0), ("MpfbEyebrow001", 1, 0), ("MpfbEyelashes01", 2, 0), ("MpfbTeeth_base", 3, 0), ("MpfbTongue01", 0, 1))


def diffuse_image(obj: bpy.types.Object) -> bpy.types.Image:
	for node in obj.data.materials[0].node_tree.nodes:
		if node.type == "TEX_IMAGE" and node.image is not None and node.image.size[0] > 0 and node.image.name != "":
			return node.image
	raise SystemExit(f"{obj.name}: no image in its material")


def tile_pixels(image: bpy.types.Image) -> numpy.ndarray:
	"""The image as a 512 x 512 x 4 float array (box filter when it is bigger)."""
	width, height = image.size
	pixels = numpy.empty(width * height * 4, dtype=numpy.float32)
	image.pixels.foreach_get(pixels)
	pixels = pixels.reshape(height, width, 4)
	if image.channels == 3 or not image.alpha_mode:
		pass
	factor_y, factor_x = height // ATLAS_TILE, width // ATLAS_TILE
	if factor_x < 1 or factor_y < 1:
		raise SystemExit(f"{image.name}: smaller than a tile")
	return pixels.reshape(ATLAS_TILE, factor_y, ATLAS_TILE, factor_x, 4).mean(axis=(1, 3))


def make_face_atlas(parts: list, atlas_path: str) -> None:
	"""One atlas for the eyes, the eyebrows, the eyelashes, the teeth and the tongue; their UVs are moved into their tiles."""
	atlas = numpy.zeros((ATLAS_SIZE[1], ATLAS_SIZE[0], 4), dtype=numpy.float32)
	by_name = {o.name: o for o in parts}
	for name, column, row in FACE_TILES:
		obj = by_name[name]
		atlas[row * ATLAS_TILE:(row + 1) * ATLAS_TILE, column * ATLAS_TILE:(column + 1) * ATLAS_TILE] = tile_pixels(diffuse_image(obj))
		layer = obj.data.uv_layers.active
		for loop in layer.data:
			u, v = loop.uv
			u = min(1.0, max(0.0, u))
			v = min(1.0, max(0.0, v))
			loop.uv = ((column + ATLAS_MARGIN + u * (1.0 - 2.0 * ATLAS_MARGIN)) * ATLAS_TILE / ATLAS_SIZE[0],
					(row + ATLAS_MARGIN + v * (1.0 - 2.0 * ATLAS_MARGIN)) * ATLAS_TILE / ATLAS_SIZE[1])
	if atlas_path:
		image = bpy.data.images.new("face_atlas", ATLAS_SIZE[0], ATLAS_SIZE[1], alpha=True)
		image.pixels.foreach_set(atlas.reshape(-1))
		os.makedirs(os.path.dirname(os.path.abspath(atlas_path)), exist_ok=True)
		image.filepath_raw = os.path.abspath(atlas_path)
		image.file_format = "PNG"
		image.save()


def plain_material(name: str, color: tuple, roughness: float) -> bpy.types.Material:
	material = bpy.data.materials.new(name)
	material.use_nodes = True
	bsdf = material.node_tree.nodes["Principled BSDF"]
	bsdf.inputs["Base Color"].default_value = color
	bsdf.inputs["Roughness"].default_value = roughness
	return material


def set_single_material(obj: bpy.types.Object, material: bpy.types.Material) -> None:
	obj.data.materials.clear()
	obj.data.materials.append(material)
	for polygon in obj.data.polygons:
		polygon.material_index = 0
		polygon.use_smooth = True


def clean_weights(obj: bpy.types.Object, armature: bpy.types.Object) -> None:
	"""Only the groups of the skeleton, 4 influences at most (what glTF keeps), normalised."""
	names = bone_names(armature)
	for group in [g for g in obj.vertex_groups if g.name not in names]:
		obj.vertex_groups.remove(group)
	bpy.context.view_layer.objects.active = obj
	bpy.ops.object.select_all(action="DESELECT")
	obj.select_set(True)
	bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
	bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)


def rename(obj: bpy.types.Object, name: str) -> None:
	obj.name = obj.data.name = name


def main() -> None:
	args = parse_args()
	mpfb_body.enable_mpfb()
	bpy.ops.wm.read_factory_settings(use_empty=True)
	body_args = mpfb_body.parse_args(["--out", args.out, "--height", str(HEIGHT), "--muscle", str(MUSCLE), "--weight", str(WEIGHT),
			"--upper-arm", str(UPPER_ARM)])
	report, basemesh, armature, parts = mpfb_body.build(body_args)
	meshes = [basemesh] + parts
	report["t_pose"] = to_t_pose(armature)
	bake_pose_as_rest(armature, meshes)
	centre_spine_pivots(armature, basemesh, report)
	shirt, braies, skin = make_clothes(basemesh, armature, report)
	report["triangles_high"] = {"body": triangles(basemesh), "skin_visible": triangles(skin), "shirt": triangles(shirt), "braies": triangles(braies)}

	by_name = {o.name: o for o in parts}
	make_face_atlas(parts, args.atlas)
	decimate(by_name["MpfbTeeth_base"], armature, TEETH_TRIANGLES)
	decimate(by_name["MpfbTongue01"], armature, TONGUE_TRIANGLES)
	skin_mat = plain_material("Skin", (0.8, 0.6, 0.5, 1.0), 0.62)
	cloth_mat = plain_material("Cloth", (0.82, 0.78, 0.68, 1.0), 0.9)
	face_mat = plain_material("Face", (1.0, 1.0, 1.0, 1.0), 0.5)

	cloth_high = join([shirt, braies], "ClothHigh")
	lods = {}
	for level in range(3):
		skin_lod = copy_object(skin, f"BodyLod{level}")
		decimate(skin_lod, armature, LOD_BODY_TRIANGLES[level])
		set_single_material(skin_lod, skin_mat)
		cloth_lod = copy_object(cloth_high, f"ClothLod{level}")
		decimate(cloth_lod, armature, LOD_CLOTH_TRIANGLES[level])
		set_single_material(cloth_lod, cloth_mat)
		lods[skin_lod.name], lods[cloth_lod.name] = skin_lod, cloth_lod
	eyes = by_name["MpfbLow-poly"]
	face1 = copy_object(eyes, "FaceLod1")
	face0 = join([copy_object(by_name[n], n + "_c") for n, _, _ in FACE_TILES], "FaceLod0")
	for obj in (face0, face1):
		set_single_material(obj, face_mat)
		lods[obj.name] = obj
	for obj in lods.values():
		clean_weights(obj, armature)
		for modifier in obj.modifiers:
			if modifier.type == "ARMATURE":
				modifier.object = armature
		obj.parent = armature
	report["lods"] = {name: {"triangles": triangles(obj), "vertices": len(obj.data.vertices)} for name, obj in sorted(lods.items())}
	if args.blend:
		bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.blend), copy=True)
	export(args, armature, list(lods.values()))
	if args.report:
		with open(args.report, "w", encoding="utf-8") as handle:
			json.dump(report, handle, indent=1, sort_keys=True)
	print("MPFB_SOLDIER " + json.dumps(report["lods"], sort_keys=True))


def export(args: argparse.Namespace, armature: bpy.types.Object, objects: list) -> None:
	os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
	bpy.ops.object.select_all(action="DESELECT")
	for obj in [armature] + objects:
		obj.select_set(True)
	bpy.context.view_layer.objects.active = armature
	bpy.ops.export_scene.gltf(filepath=args.out, export_format="GLB", use_selection=True, export_apply=False, export_skins=True,
			export_animations=False, export_yup=True, export_image_format="NONE", export_cameras=False, export_lights=False)


main()
