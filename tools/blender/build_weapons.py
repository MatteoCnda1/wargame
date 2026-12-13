"""Builds the modelled weapons of phase 2b (all of them, or the ones named) and writes the glb files.

    blender -b --factory-startup --python-exit-code 1 --python tools/blender/build_weapons.py -- [--only arming_sword,longbow] [--out assets/models/weapons]

Each weapon is a function of (detail, state) in its own module (wl_*.py); wl_specs.py is the catalogue. The script
prints, per weapon, the triangles of the three levels, the size of LOD0 and the markers, checks the budget and the
historical size ranges (a failure makes Blender exit with code 1), and writes weapons_catalog.json next to the models.
"""
import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import wl_lib  # noqa: E402
import wl_specs  # noqa: E402


def main() -> int:
	args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	only = None
	out = os.path.abspath(os.path.join(HERE, "..", "..", "assets", "models", "weapons"))
	i = 0
	while i < len(args):
		if args[i] == "--only":
			only = set(args[i + 1].split(","))
			i += 2
		elif args[i] == "--out":
			out = os.path.abspath(args[i + 1])
			i += 2
		else:
			raise SystemExit(f"unknown argument {args[i]}")
	failed = []
	for name, spec in wl_specs.WEAPONS.items():
		if only is not None and name not in only:
			continue
		module = importlib.import_module(spec["module"])
		build = getattr(module, spec["build"])
		states = getattr(module, "STATES", {}).get(name)
		report = wl_lib.build_weapon(name, build, out, states=states, uv2=spec.get("uv2", False), budget=None)
		lo, hi = report["bounds"]
		size = hi - lo
		problems = []
		if not (spec["budget"][0] <= report["tris"][0] <= spec["budget"][1]):
			problems.append(f"LOD0 triangles {report['tris'][0]} outside {spec['budget']}")
		if not (report["tris"][1] < report["tris"][0] and report["tris"][2] < report["tris"][1]):
			problems.append(f"levels not decreasing {report['tris']}")
		for axis, value in zip("xyz", size):
			lo_r, hi_r = spec["aabb"][axis]
			if not (lo_r <= value <= hi_r):
				problems.append(f"size {axis}={value:.3f} outside {lo_r}-{hi_r}")
		for marker in spec["markers"]:
			if marker not in report["markers"]:
				problems.append(f"marker {marker} missing")
		if report["volume"] <= 0.0:
			problems.append("negative volume: windings look inwards")
		print(f"[{name}] tris {report['tris']} verts {report['vertices']} size x={size.x:.3f} y={size.y:.3f} z={size.z:.3f} "
				f"min=({lo.x:.3f},{lo.y:.3f},{lo.z:.3f}) volume={report['volume'] * 1000:.2f} L " + ("PROBLEMS " + "; ".join(problems) if problems else "ok"))
		if problems:
			failed.append(name)
	wl_specs.write_catalog(os.path.join(out, "weapons_catalog.json"))
	if failed:
		print("FAILED: " + ", ".join(failed), file=sys.stderr)
		return 1
	return 0


if __name__ == "__main__":
	code = main()
	if code:
		sys.exit(code)
