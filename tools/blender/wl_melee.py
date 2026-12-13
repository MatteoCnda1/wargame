"""One-handed weapons of phase 2b (V2): the flanged mace and the bearded war axe. Also home of two helpers that the polearms use
(`prism`: a flat extruded polygon with hard edges; `wedge`: a forged blade that thins from the socket to the edge).

Origin at the lowest point of the pommel, the long axis along +Y.
Mace (c. 1450-1500): all steel, seven flanges (ogee profile), a leather-wrapped grip over the haft with its binding cords, two langets
along the haft, a knop at the bottom. 62 cm. Axe: a socketed bearded head (the lower corner of the blade hangs down, to hook a shield or
a leg), an ash haft of oval section that swells at the bottom, langets under the head. 70 cm, blade edge along +X, poll to -X.
Markers: Grip, TraceGuard and TraceTip (the line along the part that strikes: head of the mace from its base to its top, edge of the
blade from the beard to the horn for the axe).
"""
import math

from wl_lib import *  # noqa: F401,F403


def prism(mb: MB, pts: list, origin: Vector, radial: Vector, axial: Vector, thickness: float, mat: str, wear: float = 1.0, dirt: float = 1.0, tile: float = 0.4) -> None:
	"""A flat plate: the polygon `pts` (counter-clockwise in (radial, axial)) extruded `thickness` along radial x axial."""
	tangent = radial.cross(axial)
	n = len(pts)
	front, back = [], []
	for (r, h) in pts:
		base = origin + radial * r + axial * h
		front.append(mb.v(base + tangent * (thickness / 2), wear, dirt))
		back.append(mb.v(base - tangent * (thickness / 2), wear, dirt))
	for k in range(1, n - 1):
		mb.face([mb.v(mb.P[front[0]], wear, dirt), mb.v(mb.P[front[k]], wear, dirt), mb.v(mb.P[front[k + 1]], wear, dirt)],
				[(pts[0][0] / tile, pts[0][1] / tile), (pts[k][0] / tile, pts[k][1] / tile), (pts[k + 1][0] / tile, pts[k + 1][1] / tile)], mat, False)
		mb.face([mb.v(mb.P[back[0]], wear, dirt), mb.v(mb.P[back[k + 1]], wear, dirt), mb.v(mb.P[back[k]], wear, dirt)],
				[(pts[0][0] / tile, pts[0][1] / tile), (pts[k + 1][0] / tile, pts[k + 1][1] / tile), (pts[k][0] / tile, pts[k][1] / tile)], mat, False)
	run = 0.0
	for i in range(n):
		j = (i + 1) % n
		seg = math.hypot(pts[j][0] - pts[i][0], pts[j][1] - pts[i][1])
		ids = [mb.v(mb.P[back[i]], wear, dirt), mb.v(mb.P[back[j]], wear, dirt), mb.v(mb.P[front[j]], wear, dirt), mb.v(mb.P[front[i]], wear, dirt)]
		mb.face(ids, [(run / tile, 0.0), ((run + seg) / tile, 0.0), ((run + seg) / tile, thickness / tile), (run / tile, thickness / tile)], mat, False)
		run += seg


def wedge(mb: MB, outline: list, origin: Vector, thick_root: float, thick_edge: float, root_x: float, edge_x: float, mat: str,
		steps: list | None = None, wear: float = 1.0, dirt: float = 1.0) -> None:
	"""A forged blade in the XY plane (front +Z): `outline` (x, y), counter-clockwise, star-shaped around its centre, thickness
	`thick_root` at x = root_x thinning linearly to `thick_edge` at x = edge_x (the edge ground to a bevel)."""
	cx = sum(p[0] for p in outline) / len(outline)
	cy = sum(p[1] for p in outline) / len(outline)

	def thick(x: float, y: float) -> float:
		t = min(1.0, max(0.0, (x - root_x) / (edge_x - root_x)))
		return thick_root + (thick_edge - thick_root) * t ** 1.3

	plate(mb, outline, origin, G(1, 0, 0), G(0, 1, 0), G(0, 0, 1), mat, mat, mat, thick, dish=lambda x, y: thick(x, y) / 2,
		steps=steps or [1.0, 0.82, 0.64, 0.46, 0.28, 0.12, 0.0], center=(cx, cy), wear=wear, dirt=dirt)


MACE = dict(grip_y=(0.050, 0.268), haft_y=(0.268, 0.470), head_y=(0.500, 0.586), finial=0.036)


def build_mace(d: Detail, state=None) -> Model:
	m = Model()
	mb = m.mb
	seg = d.pick(24, 14, 8)
	# Knop and pommel: a turned steel knob with a hole for the lanyard.
	lathe(mb, [(0.0, 0.0), (0.014, 0.003), (0.024, 0.014), (0.0262, 0.026), (0.021, 0.040), (0.0155, 0.050, 'c')], "steel", G(0, 0, 0), G(0, 1, 0), seg, wear=1.2)
	g0, g1 = MACE["grip_y"]
	# Grip: leather over the haft, bound with cord (rings), flared at the top and bottom.
	sweep(mb, [G(0, g0 + (g1 - g0) * k / 6, 0) for k in range(7)], lambda i, t: circle([0.0165, 0.0170, 0.0170, 0.0170, 0.0170, 0.0170, 0.0185][i], seg), "leather_dark", up=G(0, 0, 1), caps=(True, True), wear=0.8, dirt=1.2)
	rings = d.pick(18, 7, 0)
	for k in range(rings):
		y = g0 + 0.010 + (g1 - g0 - 0.026) * k / max(rings - 1, 1)
		cyl(mb, G(0, y, 0), G(0, y + 0.0045, 0), 0.0182, 0.0182, d.pick(14, 8, 6), "leather_tan", wear=0.6)
	# Haft: steel, eight-sided, thinning towards the head; two langets (strips riveted along it).
	h0, h1 = MACE["haft_y"]
	sweep(mb, [G(0, h0, 0), G(0, h1, 0)], lambda i, t: circle(0.0148 - 0.0035 * t, 8), "steel", up=G(0, 0, 1), caps=(True, True), smooth=False, wear=1.3)
	for sx in (-1, 1):
		box(mb, G(sx * 0.0152, h0 + 0.005, 0), G(sx * 0.0130, h1 - 0.020, 0), 0.0075, 0.0030, "iron", up=G(1, 0, 0), chamfer=0.0005, wear=1.5)
	# Collar and head: a turned core with seven flanges.
	y0, y1 = MACE["head_y"]
	lathe(mb, [(0.0125, 0.470, 'c'), (0.0215, 0.480, 'c'), (0.0235, 0.492), (0.0200, 0.500, 'c'), (0.0230, 0.504), (0.0235, y1 - 0.004), (0.0170, y1 + 0.002, 'c')], "steel", G(0, 0, 0), G(0, 1, 0), seg, wear=1.3)
	count = 7
	flange = [(0.019, 0.006), (0.034, 0.010), (0.044, 0.022), (0.0485, 0.040), (0.0465, 0.057), (0.039, 0.070), (0.027, 0.079), (0.019, 0.081)]
	for k in range(count):
		ang = 2 * math.pi * k / count
		radial = G(math.cos(ang), 0, math.sin(ang))
		prism(mb, [(r, h) for (r, h) in flange], G(0, y0, 0), radial, G(0, 1, 0), 0.0072, "steel", wear=1.6, dirt=0.9)
	# Top: a short finial.
	lathe(mb, [(0.0170, y1 + 0.002, 'c'), (0.0142, y1 + 0.010), (0.0105, y1 + 0.022), (0.0, y1 + MACE["finial"])], "steel", G(0, 0, 0), G(0, 1, 0), seg, wear=1.4)
	top = y1 + MACE["finial"]
	m.marker("Grip", G(0, (g0 + g1) / 2, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("TraceGuard", G(0, y0, 0))
	m.marker("TraceTip", G(0, top, 0))
	m.hull("Handle", capsule_points(G(0, 0.02, 0), G(0, h1, 0), 0.020, 8))
	m.hull("Head", capsule_points(G(0, y0 + 0.005, 0), G(0, y1, 0), 0.049, 10))
	return m


AXE = dict(length=0.70, head_y=0.585, grip_y=0.20)


def build_axe(d: Detail, state=None) -> Model:
	m = Model()
	mb = m.mb
	seg = d.pick(22, 12, 8)
	top = AXE["length"]
	# Haft: ash, an oval section (wider along the blade), a swelling knob at the bottom, a slight belly at the grip.
	count = d.pick(40, 10, 5)
	ys = [0.0 + (top - 0.02) * k / (count - 1) for k in range(count)]

	def haft_section(i: int, t: float) -> list:
		y = ys[i]
		swell = 1.0 + 0.55 * max(0.0, 1.0 - y / 0.075) ** 2 + 0.10 * math.sin(math.pi * min(1.0, y / 0.45)) ** 2
		return circle(0.0158 * swell, seg, 1.12, 0.96)

	sweep(mb, [G(0, y, 0) for y in ys], haft_section, "ash", up=G(0, 0, 1), caps=(True, True), wear=0.9, dirt=1.1)
	# Head: the eye (socket collar) around the haft and the bearded blade.
	hy = AXE["head_y"]
	sweep(mb, [G(0, hy - 0.055, 0), G(0, hy - 0.050, 0), G(0, hy + 0.060, 0), G(0, hy + 0.065, 0)],
		lambda i, t: circle([0.0215, 0.0235, 0.0235, 0.0215][i], seg, 1.35, 1.0), "iron", up=G(0, 0, 1), caps=(True, True), wear=1.3)
	outline = [(-0.030, -0.030), (0.020, -0.046), (0.062, -0.078), (0.100, -0.117), (0.128, -0.129), (0.148, -0.064), (0.157, -0.004),
		(0.152, 0.054), (0.136, 0.098), (0.106, 0.088), (0.066, 0.070), (0.026, 0.056), (-0.024, 0.045), (-0.036, 0.008)]
	wedge(mb, outline, G(0, hy, 0), 0.026, 0.0022, 0.02, 0.157, "iron", steps=d.pick([1.0, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2, 0.1, 0.0], [1.0, 0.6, 0.25, 0.0], [1.0, 0.0]), wear=1.5)
	# Langets: two straps down the haft, with their rivets.
	for sz in (-1, 1):
		box(mb, G(0, hy - 0.052, sz * 0.0148), G(0, hy - 0.250, sz * 0.0148), 0.0210, 0.0034, "iron", up=G(0, 0, 1), chamfer=0.0006, wear=1.5)
		for k in range(3):
			y = hy - 0.075 - k * 0.07
			cyl(mb, G(0, y, sz * 0.0160), G(0, y, sz * 0.0192), 0.0045, 0.0032, d.pick(8, 6, 4), "steel", up=G(1, 0, 0))
	m.marker("Grip", G(0, AXE["grip_y"], 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("TraceGuard", G(0.128, hy - 0.129, 0))
	m.marker("TraceTip", G(0.136, hy + 0.098, 0))
	m.hull("Haft", capsule_points(G(0, 0.02, 0), G(0, top - 0.02, 0), 0.0215, 8))
	m.hull("Blade", [G(x, hy + y, sz * 0.012) for (x, y) in outline if x > 0.02 for sz in (-1, 1)] + [G(0.02, hy - 0.05, 0.015), G(0.02, hy + 0.06, 0.015), G(-0.03, hy, 0.012)])
	return m
