"""Compares two glTF binaries (or two folders of them) accessor by accessor, to measure what a Blender version changed.

    python3 -I tools/blender/compare_glb.py <a.glb|folder> <b.glb|folder>

Per mesh primitive it reports the vertex and index counts and the largest absolute difference of positions, normals,
vertex colours (the baked wear) and UVs; then whether the node tree, the materials and the extras are identical.
Stdlib plus numpy only. Exit code 0 always: this measures, it does not judge.
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np

COMPONENT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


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


def accessor(doc: dict, blob: bytes, index: int) -> np.ndarray:
	acc = doc["accessors"][index]
	view = doc["bufferViews"][acc["bufferView"]]
	dtype = np.dtype(COMPONENT[acc["componentType"]])
	width = WIDTH[acc["type"]]
	stride = view.get("byteStride") or dtype.itemsize * width
	start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
	count = acc["count"]
	raw = np.frombuffer(blob, dtype=np.uint8, count=(count - 1) * stride + dtype.itemsize * width, offset=start)
	rows = [np.frombuffer(raw[i * stride:i * stride + dtype.itemsize * width].tobytes(), dtype=dtype) for i in range(count)]
	out = np.array(rows).reshape(count, width).astype(np.float64)
	if acc.get("normalized"):
		out /= np.iinfo(dtype).max
	return out


def primitives(doc: dict, blob: bytes) -> dict[str, dict[str, np.ndarray]]:
	result = {}
	for mesh in doc.get("meshes", []):
		for number, prim in enumerate(mesh["primitives"]):
			entry = {name: accessor(doc, blob, index) for name, index in prim["attributes"].items()}
			if "indices" in prim:
				entry["INDICES"] = accessor(doc, blob, prim["indices"])
			result[f"{mesh.get('name', '?')}#{number}"] = entry
	return result


def worst(a: np.ndarray, b: np.ndarray) -> str:
	if a.shape != b.shape:
		return f"shape {a.shape} vs {b.shape}"
	return f"{np.abs(a - b).max():.2e}" if a.size else "0"


def normal_angle(a: np.ndarray, b: np.ndarray) -> str:
	if a.shape != b.shape:
		return "-"
	dots = np.clip((a * b).sum(axis=1), -1.0, 1.0)
	return f"{np.degrees(np.arccos(dots)).max():.3f} deg"


def strip(doc: dict) -> dict:
	keep = {key: doc.get(key) for key in ("scene", "scenes", "nodes", "materials", "textures", "images", "samplers")}
	return keep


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
		parts = [f"verts {len(a['POSITION'])}/{len(b['POSITION'])}"]
		parts.append(f"idx {len(a.get('INDICES', []))}/{len(b.get('INDICES', []))}")
		for name in ("POSITION", "COLOR_0", "TEXCOORD_0", "TEXCOORD_1"):
			if name in a or name in b:
				parts.append(f"{name} {worst(a[name], b[name]) if name in a and name in b else 'missing'}")
		if "NORMAL" in a and "NORMAL" in b:
			parts.append(f"NORMAL max angle {normal_angle(a['NORMAL'], b['NORMAL'])}")
		if "INDICES" in a and "INDICES" in b and a["INDICES"].shape == b["INDICES"].shape:
			parts.append("indices " + ("same" if np.array_equal(a["INDICES"], b["INDICES"]) else "DIFFER"))
		print(f"   {key}: " + "; ".join(parts))
	same = strip(doc_a) == strip(doc_b)
	print(f"   nodes/materials/images: {'identical' if same else 'DIFFER'}")
	if not same:
		for key, value in strip(doc_a).items():
			if value != strip(doc_b)[key]:
				print(f"     {key} differs")


def main() -> None:
	if len(sys.argv) != 3:
		raise SystemExit(__doc__)
	a, b = Path(sys.argv[1]), Path(sys.argv[2])
	if a.is_dir():
		for path in sorted(a.glob("*/*.glb")):
			other = b / path.parent.name / path.name
			if other.exists():
				compare(path, other)
	else:
		compare(a, b)


if __name__ == "__main__":
	main()
