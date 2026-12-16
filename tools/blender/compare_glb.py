"""Compares two glTF binaries (or two folders of them) accessor by accessor, to measure what a Blender version changed.

    python3 -I tools/blender/compare_glb.py <a.glb|folder> <b.glb|folder>

Per mesh primitive it reports the vertex and index counts and the largest absolute difference of positions, vertex colours
(the baked wear) and UVs, the largest angle between normals (atan2 of the cross and dot products, exact near 0), and the
largest absolute difference for every other attribute and every morph target (shape key; sparse and empty accessors included). Per mesh it compares `weights` and `extras`;
per file the nodes (by name: the order and the content are reported apart), the materials, the images and the samplers.
Files present in one folder only are listed. Stdlib plus numpy only.

Exit code: 0 when something was compared, 2 when nothing was (no common file); it measures, it does not judge differences.
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np

COMPONENT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT2": 4, "MAT3": 9, "MAT4": 16}


def load(path: Path) -> tuple[dict, bytes]:
	data = path.read_bytes()
	magic, _version, _length = struct.unpack_from("<4sII", data, 0)
	assert magic == b"glTF", path
	offset = 12
	doc, blob = {}, b""
	while offset < len(data):
		length, kind = struct.unpack_from("<I4s", data, offset)
		chunk = data[offset + 8:offset + 8 + length]
		if kind == b"JSON":
			doc = json.loads(chunk)
		elif kind == b"BIN\x00":
			blob = chunk
		offset += 8 + length
	return doc, blob


def _read(doc: dict, blob: bytes, view_index: int, byte_offset: int, dtype: np.dtype, count: int, width: int) -> np.ndarray:
	view = doc["bufferViews"][view_index]
	stride = view.get("byteStride") or dtype.itemsize * width
	start = view.get("byteOffset", 0) + byte_offset
	return np.ndarray(shape=(count, width), dtype=dtype, buffer=blob, offset=start, strides=(stride, dtype.itemsize))


def accessor(doc: dict, blob: bytes, index: int) -> np.ndarray:
	"""An accessor as float64 (count, width). No bufferView means zeros; a `sparse` block overrides the listed rows."""
	acc = doc["accessors"][index]
	dtype = np.dtype(COMPONENT[acc["componentType"]])
	width = WIDTH[acc["type"]]
	count = acc["count"]
	if "bufferView" in acc:
		out = _read(doc, blob, acc["bufferView"], acc.get("byteOffset", 0), dtype, count, width).astype(np.float64)
	else:
		out = np.zeros((count, width), dtype=np.float64)
	sparse = acc.get("sparse")
	if sparse:
		idx = sparse["indices"]
		rows = _read(doc, blob, idx["bufferView"], idx.get("byteOffset", 0), np.dtype(COMPONENT[idx["componentType"]]), sparse["count"], 1)[:, 0]
		values = sparse["values"]
		out[rows.astype(np.int64)] = _read(doc, blob, values["bufferView"], values.get("byteOffset", 0), dtype, sparse["count"], width)
	if acc.get("normalized"):
		out /= np.iinfo(dtype).max
	return out


def primitives(doc: dict, blob: bytes) -> dict[str, dict[str, np.ndarray]]:
	"""Per primitive "<mesh>#<n>": the attributes, INDICES, and the morph targets as "target<k>:<attribute>"."""
	result = {}
	for mesh in doc.get("meshes", []):
		for number, prim in enumerate(mesh["primitives"]):
			entry = {name: accessor(doc, blob, index) for name, index in prim["attributes"].items()}
			if "indices" in prim:
				entry["INDICES"] = accessor(doc, blob, prim["indices"])
			for k, target in enumerate(prim.get("targets", [])):
				for name, index in target.items():
					entry[f"target{k}:{name}"] = accessor(doc, blob, index)
			result[f"{mesh.get('name', '?')}#{number}"] = entry
	return result


def worst(a: np.ndarray, b: np.ndarray) -> str:
	if a.shape != b.shape:
		return f"shape {a.shape} vs {b.shape}"
	return f"{np.abs(a - b).max():.2e}" if a.size else "0"


def normal_angle(a: np.ndarray, b: np.ndarray) -> str:
	"""Largest angle between matching vectors, atan2(|a x b|, a . b): exact for tiny angles (arccos of a dot near 1 is not)."""
	if a.shape != b.shape:
		return "shape differs"
	if not a.size:
		return "0.000 deg"
	cross = np.linalg.norm(np.cross(a, b), axis=1)
	dots = (a * b).sum(axis=1)
	return f"{np.degrees(np.arctan2(cross, dots)).max():.3f} deg"


def normalised_nodes(doc: dict) -> dict[str, dict]:
	"""Nodes keyed by name, with the indices (mesh, children, skin) replaced by names, so that the order does not matter."""
	nodes = doc.get("nodes", [])
	meshes = doc.get("meshes", [])
	out = {}
	for node in nodes:
		entry = {k: v for k, v in node.items() if k not in ("mesh", "children", "skin", "name")}
		if "mesh" in node:
			entry["mesh"] = meshes[node["mesh"]].get("name", "?")
		if "children" in node:
			entry["children"] = sorted(nodes[c].get("name", "?") for c in node["children"])
		if "skin" in node:
			entry["skin"] = "yes"
		out[node.get("name", "?")] = entry
	return out


def compare_mesh_fields(doc_a: dict, doc_b: dict) -> list[str]:
	lines = []
	by_name_a = {m.get("name", "?"): m for m in doc_a.get("meshes", [])}
	by_name_b = {m.get("name", "?"): m for m in doc_b.get("meshes", [])}
	for name in sorted(by_name_a.keys() & by_name_b.keys()):
		for field in ("weights", "extras"):
			if by_name_a[name].get(field) != by_name_b[name].get(field):
				lines.append(f"   mesh {name}: {field} {by_name_a[name].get(field)} -> {by_name_b[name].get(field)}")
	return lines


def compare(path_a: Path, path_b: Path) -> None:
	doc_a, blob_a = load(path_a)
	doc_b, blob_b = load(path_b)
	prims_a, prims_b = primitives(doc_a, blob_a), primitives(doc_b, blob_b)
	print(f"== {path_a.stem}: {path_a.stat().st_size} -> {path_b.stat().st_size} bytes ({path_b.stat().st_size - path_a.stat().st_size:+d}); "
			f"generator {doc_a['asset'].get('generator')!r} -> {doc_b['asset'].get('generator')!r}")
	if prims_a.keys() != prims_b.keys():
		print(f"   primitives differ: {sorted(set(prims_a) ^ set(prims_b))}")
	for key in sorted(prims_a.keys() & prims_b.keys()):
		a, b = prims_a[key], prims_b[key]
		parts = [f"verts {len(a['POSITION'])}/{len(b['POSITION'])}", f"idx {len(a.get('INDICES', []))}/{len(b.get('INDICES', []))}"]
		for name in sorted(set(a) | set(b)):
			if name == "INDICES":
				if name in a and name in b and a[name].shape == b[name].shape:
					parts.append("indices " + ("same" if np.array_equal(a[name], b[name]) else "DIFFER"))
			elif name not in a or name not in b:
				parts.append(f"{name} only in {'A' if name in a else 'B'}")
			elif name == "NORMAL":
				parts.append(f"NORMAL max angle {normal_angle(a[name], b[name])} (abs {worst(a[name], b[name])})")
			else:
				parts.append(f"{name} {worst(a[name], b[name])}")
		print(f"   {key}: " + "; ".join(parts))
	for line in compare_mesh_fields(doc_a, doc_b):
		print(line)
	nodes_a, nodes_b = normalised_nodes(doc_a), normalised_nodes(doc_b)
	names_a = [n.get("name", "?") for n in doc_a.get("nodes", [])]
	names_b = [n.get("name", "?") for n in doc_b.get("nodes", [])]
	if nodes_a != nodes_b:
		print(f"   nodes: CONTENT differs ({sorted(k for k in nodes_a.keys() | nodes_b.keys() if nodes_a.get(k) != nodes_b.get(k))})")
	elif names_a != names_b:
		print("   nodes: same content, different ORDER")
	else:
		print("   nodes: identical")
	for key in ("materials", "textures", "images", "samplers", "skins", "scenes"):
		if doc_a.get(key) != doc_b.get(key):
			print(f"   {key}: differ")


def main() -> int:
	if len(sys.argv) != 3:
		raise SystemExit(__doc__)
	a, b = Path(sys.argv[1]), Path(sys.argv[2])
	compared = 0
	if a.is_dir():
		files_a = {p.relative_to(a) for p in a.glob("*/*.glb")}
		files_b = {p.relative_to(b) for p in b.glob("*/*.glb")}
		for name in sorted(files_a - files_b):
			print(f"only in A: {name}")
		for name in sorted(files_b - files_a):
			print(f"only in B: {name}")
		for name in sorted(files_a & files_b):
			compare(a / name, b / name)
			compared += 1
	else:
		compare(a, b)
		compared = 1
	if compared == 0:
		print("nothing compared: no .glb in common", file=sys.stderr)
		return 2
	return 0


if __name__ == "__main__":
	sys.exit(main())
