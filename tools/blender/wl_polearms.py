"""Polearms of phase 2b (V2): the infantry spear (the game's "lance") and the Swiss halberd of the 15th century.

Origin at the butt (the iron ferrule), the shaft along +Y, the blade of the halberd along +X (the poll or fluke to -X).
Markers: Butt (the ferrule), Grip (rear hand), GripOff (front hand), TraceGuard (where the head starts), TraceTip (the point).
Spear: ash shaft 2.04 m, 2.43 m with the ferrule and the head, round, 29 mm, socketed leaf head with a midrib and two langets (iron straps along the shaft),
leather-wrapped hand-holds. Halberd: ash shaft of 1.80 m with a head of 0.40 m: an axe blade on one side, a curved fluke on the other,
a long central spike, a socket and two long langets (the Swiss ones go down 60 cm); 2.15 m in all.
"""
import math

from wl_lib import *  # noqa: F401,F403
from wl_melee import prism, wedge  # noqa: F401

SPEAR = dict(shaft=2.04, head=0.30, grip=(0.80, 1.38))
HALBERD = dict(shaft=1.74, grip=(0.78, 1.30))


def _shaft(mb: MB, length: float, radius: float, seg: int, count: int) -> None:
	ys = [length * k / (count - 1) for k in range(count)]
	sweep(mb, [G(0, y, 0) for y in ys], lambda i, t: circle(radius * (1.0 + 0.045 * math.sin(math.pi * t)) * (1.0 + 0.30 * max(0.0, 1.0 - ys[i] / 0.05)), seg), "ash", up=G(0, 0, 1), caps=(True, True), wear=0.9, dirt=1.1)


def _ferrule(mb: MB, seg: int) -> None:
	lathe(mb, [(0.0, -0.030), (0.0075, -0.028), (0.0165, -0.012, 'c'), (0.0200, 0.0), (0.0200, 0.095), (0.0180, 0.100, 'c'), (0.0170, 0.108)], "iron", G(0, 0, 0), G(0, 1, 0), seg, wear=1.3)


def _wraps(mb: MB, y0: float, y1: float, radius: float, count: int, seg: int) -> None:
	sweep(mb, [G(0, y0, 0), G(0, y1, 0)], lambda i, t: circle(radius * 1.12, seg), "leather_dark", up=G(0, 0, 1), caps=(True, True), wear=0.8, dirt=1.2)
	for k in range(count):
		y = y0 + 0.008 + (y1 - y0 - 0.020) * k / max(count - 1, 1)
		cyl(mb, G(0, y, 0), G(0, y + 0.004, 0), radius * 1.18, radius * 1.18, max(seg // 2, 8), "leather_tan", wear=0.6)


def _langets(mb: MB, y_top: float, length: float, radius: float, rivets: int, seg: int, width: float = 0.020) -> None:
	for sx in (-1, 1):
		box(mb, G(sx * radius, y_top, 0), G(sx * radius, y_top - length, 0), width, 0.0036, "iron", up=G(1, 0, 0), chamfer=0.0006, wear=1.5)
		for k in range(rivets):
			y = y_top - 0.04 - k * (length - 0.08) / max(rivets - 1, 1)
			cyl(mb, G(sx * (radius + 0.0016), y, 0), G(sx * (radius + 0.0055), y, 0), 0.0046, 0.0032, seg, "steel", up=G(0, 0, 1))


def build_spear(d: Detail, state=None) -> Model:
	m = Model()
	mb = m.mb
	seg = d.pick(18, 12, 8)
	shaft, head = SPEAR["shaft"], SPEAR["head"]
	_ferrule(mb, seg)
	_shaft(mb, shaft, 0.0146, seg, d.pick(18, 8, 4))
	for g in SPEAR["grip"]:
		_wraps(mb, g - 0.12, g + 0.12, 0.0146, d.pick(14, 5, 0), d.pick(18, 12, 8))
	# Socket: a tapered tube with a swelling and a flat ring where the blade starts, riveted to the shaft.
	y = shaft
	lathe(mb, [(0.0160, y - 0.030, 'c'), (0.0230, y - 0.018, 'c'), (0.0185, y + 0.020), (0.0165, y + 0.070), (0.0178, y + 0.082, 'c'), (0.0100, y + 0.090, 'c')], "iron", G(0, 0, 0), G(0, 1, 0), seg, wear=1.3)
	# Blade: long leaf, thickest at a midrib (hexagonal section), widest at one third of its length.
	by = y + 0.088
	prof = [(0.0, 0.010), (0.020, 0.021), (0.050, 0.028), (0.090, 0.0275), (0.140, 0.0215), (0.190, 0.0135), (0.230, 0.0070), (0.260, 0.0030), (0.2760, 0.0008)]
	path = [G(0, by + p[0], 0) for p in prof]
	sweep(mb, path, lambda i, t: hexagon(max(prof[i][1] * 2, 0.001), 0.0105 * (1.0 - 0.55 * t) + 0.0012, 0.45), "steel", up=G(0, 0, 1), caps=(True, True), smooth=False, wear=1.5)
	_langets(mb, y - 0.015, 0.40, 0.0150, d.pick(5, 3, 0), d.pick(8, 6, 4), 0.019)
	tip = by + 0.2768
	m.marker("Butt", G(0, 0, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("Grip", G(0, SPEAR["grip"][0], 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("GripOff", G(0, SPEAR["grip"][1], 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("TraceGuard", G(0, by, 0))
	m.marker("TraceTip", G(0, tip, 0))
	m.hull("Shaft", capsule_points(G(0, 0.03, 0), G(0, y - 0.03, 0), 0.0185, 8))
	m.hull("Head", [G(sx * 0.026, by + 0.07, sz * 0.012) for sx in (-1, 1) for sz in (-1, 1)] + [G(0, tip, 0), G(0, y - 0.02, 0.022), G(0, y - 0.02, -0.022), G(0.022, y - 0.02, 0), G(-0.022, y - 0.02, 0)])
	return m


def build_halberd(d: Detail, state=None) -> Model:
	m = Model()
	mb = m.mb
	seg = d.pick(18, 12, 8)
	shaft = HALBERD["shaft"]
	_ferrule(mb, seg)
	_shaft(mb, shaft, 0.0160, seg, d.pick(18, 8, 4))
	for g in HALBERD["grip"]:
		_wraps(mb, g - 0.12, g + 0.12, 0.0160, d.pick(12, 5, 0), d.pick(18, 12, 8))
	y = shaft
	# Socket (a rectangular-ish cap that the shaft goes into) and the central spike: square section, long, ending in a point.
	lathe(mb, [(0.0172, y - 0.030, 'c'), (0.0250, y - 0.018, 'c'), (0.0240, y + 0.060), (0.0200, y + 0.075, 'c')], "iron", G(0, 0, 0), G(0, 1, 0), seg, wear=1.3)
	spike_len = 0.31
	path = [G(0, y + 0.07 + spike_len * k / 7, 0) for k in range(8)]
	sweep(mb, path, lambda i, t: rect(0.0235 * (1.0 - 0.93 * t ** 1.2) + 0.0006, 0.0200 * (1.0 - 0.93 * t ** 1.2) + 0.0006, 0.0014), "steel", up=G(0, 0, 1), caps=(True, True), smooth=False, wear=1.5)
	# Axe blade (to +X): a broad crescent that thins to the edge; the lower horn reaches down along the shaft.
	hy = y + 0.075
	blade = [(0.020, -0.130), (0.075, -0.168), (0.140, -0.214), (0.185, -0.205), (0.2015, -0.090), (0.206, 0.020), (0.196, 0.098), (0.168, 0.150), (0.112, 0.128), (0.066, 0.098), (0.030, 0.082), (0.020, 0.0)]
	wedge(mb, blade, G(0, hy, 0), 0.016, 0.0022, 0.04, 0.206, "steel", steps=d.pick([1.0, 0.85, 0.7, 0.55, 0.4, 0.25, 0.1, 0.0], [1.0, 0.6, 0.25, 0.0], [1.0, 0.0]), wear=1.5)
	# Fluke (to -X): a curved beak, square section, tapering to a point.
	fluke = bezier([G(-0.018, hy + 0.045, 0), G(-0.070, hy + 0.060, 0), G(-0.118, hy + 0.030, 0), G(-0.132, hy - 0.040, 0)], d.pick(9, 5, 3))
	sweep(mb, fluke, lambda i, t: rect(0.0200 * (1.0 - 0.9 * t) + 0.0006, 0.0140 * (1.0 - 0.9 * t) + 0.0006, 0.0010), "steel", up=G(0, 0, 1), caps=(True, True), smooth=False, wear=1.5)
	# Langets: two long straps (Swiss halberds go far down the shaft), riveted.
	_langets(mb, y - 0.015, 0.62, 0.0160, d.pick(7, 4, 0), d.pick(8, 6, 4), 0.022)
	# A collar of cloth-bound cord where the head meets the shaft is left to the baker (crevice).
	tip = y + 0.07 + spike_len
	m.marker("Butt", G(0, 0, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("Grip", G(0, HALBERD["grip"][0], 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("GripOff", G(0, HALBERD["grip"][1], 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("TraceGuard", G(0, hy, 0))
	m.marker("TraceTip", G(0, tip, 0))
	m.hull("Shaft", capsule_points(G(0, 0.03, 0), G(0, y - 0.03, 0), 0.0195, 8))
	m.hull("Spike", [G(sx * 0.014, y + 0.07, sz * 0.012) for sx in (-1, 1) for sz in (-1, 1)] + [G(0, tip, 0)])
	m.hull("Blade", [G(x, hy + yy, sz * 0.010) for (x, yy) in blade for sz in (-1, 1)])
	m.hull("Fluke", [G(-0.018, hy + 0.04, 0.010), G(-0.018, hy + 0.04, -0.010), G(-0.130, hy - 0.04, 0), G(-0.07, hy + 0.06, 0.008), G(-0.07, hy + 0.06, -0.008)])
	return m
