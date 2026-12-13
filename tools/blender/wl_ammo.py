"""Ammunition of phase 2b (V1): the bodkin arrow, the barbed arrow, the crossbow bolt and the archer's arrow bag.

Projectiles: origin at the NOCK (the notch that takes the string), the shaft along +Z (the direction of flight); the same
convention as the bow and the crossbow, so a projectile put at the string marker flies along its own +Z.
Markers: Nock (origin), Tip (the point), CenterOfMass.

Arrow: ash shaft 76 cm (30 inches; the Mary Rose arrows are 61 to 82 cm, Hildred 2011) with a bobtail swelling towards the
head, a horn nock, three goose-feather vanes 14 cm long set in a slight helix (one cock feather is the one that points away
from the bow), thread whipping at both ends of the fletching, an iron head on a socket: a bodkin (square pyramid, for mail and
plate) or a barbed broadhead (leaf blade with two swept-back barbs, for the unarmoured).
Bolt: beech shaft 34 cm and 11 mm, two short low vanes, square-section quarrel head.
Arrow bag: a linen bag with a leather mouth and a belt loop, holding ten arrows, nocks up.
"""
import math

from wl_lib import *  # noqa: F401,F403

# Distinct seeds for the little irregularities of the arrows in the bag.
_BAG_ANGLES = [0.4, 1.7, 2.9, 4.2, 5.1, 0.9, 2.3, 3.6, 4.6, 5.8, 1.2, 3.2]


def _frame(axis: Vector, side: Vector) -> tuple:
	a = Vector(axis).normalized()
	s = (Vector(side) - a * Vector(side).dot(a)).normalized()
	return a, s, a.cross(s)


def _rot(v: Vector, axis: Vector, angle: float) -> Vector:
	return v * math.cos(angle) + axis.cross(v) * math.sin(angle) + axis * axis.dot(v) * (1 - math.cos(angle))


def _vanes(mb: MB, o: Vector, a: Vector, s: Vector, z0: float, z1: float, count: int, height: float, radius: float, twist: float, segs: int, phase: float = 0.0) -> None:
	"""Feather vanes: quads (the material has no culling) with the feather texture: the quill along the shaft, the cut of the
	feather (low at the head end, full at the nock end) from the texture."""
	for k in range(count):
		base_angle = phase + 2 * math.pi * k / count
		for j in range(segs):
			za, zb = z0 + (z1 - z0) * j / segs, z0 + (z1 - z0) * (j + 1) / segs
			ra = _rot(s, a, base_angle + twist * (za - z0))
			rb = _rot(s, a, base_angle + twist * (zb - z0))
			pts = [o + a * za + ra * (radius - 0.0004), o + a * za + ra * (radius + height), o + a * zb + rb * (radius + height), o + a * zb + rb * (radius - 0.0004)]
			# v = 1 at the nock end (the tail of the feather, full height), 0 at the head end.
			va, vb = 1.0 - j / segs, 1.0 - (j + 1) / segs
			ids = [mb.v(p, 0.3, 0.5) for p in pts]
			mb.face(ids, [(0.0, va), (1.0, va), (1.0, vb), (0.0, vb)], "feather", False)


def _shaft(mb: MB, o: Vector, a: Vector, s: Vector, z0: float, z1: float, r: float, seg: int, mat: str = "ash") -> None:
	"""Shaft with the bobtail: thin at the nock, a little thicker at the head."""
	n = 9
	path = [o + a * (z0 + (z1 - z0) * k / (n - 1)) for k in range(n)]
	radii = [r * (0.92 + 0.15 * (k / (n - 1)) ** 1.5) for k in range(n)]
	sweep(mb, path, lambda i, t: circle(radii[i], seg), mat, up=s, caps=(True, True), wear=0.8)


def _head_bodkin(mb: MB, o: Vector, a: Vector, s: Vector, z: float, d: Detail) -> float:
	e1 = (s - a * s.dot(a)).normalized()
	lathe(mb, [(0.0052, 0.0, 'c'), (0.0064, 0.016, 'c')], "iron", o + a * z, a, d.pick(10, 8, 6), ref=e1, wear=1.3)
	lathe(mb, [(0.0072, 0.016, 'c'), (0.0100, 0.030, 'c'), (0.0, 0.064, 'c')], "steel", o + a * z, a, 4, ref=e1, smooth=False, wear=1.4)
	return z + 0.064


def _head_barbed(mb: MB, o: Vector, a: Vector, s: Vector, z: float, d: Detail) -> float:
	e1 = (s - a * s.dot(a)).normalized()
	e2 = a.cross(e1)
	lathe(mb, [(0.0052, 0.0, 'c'), (0.0064, 0.016, 'c')], "iron", o + a * z, a, d.pick(10, 8, 6), ref=e1, wear=1.3)
	# Leaf blade, flat: width along e1, a flattened hexagonal section; widest at 2.5 cm, then a long taper to the point.
	prof = [(0.016, 0.0100), (0.021, 0.0165), (0.030, 0.0225), (0.044, 0.0185), (0.058, 0.0090), (0.0735, 0.0)]
	path = [o + a * (z + p[0]) for p in prof]
	widths = [p[1] for p in prof]
	sweep(mb, path, lambda i, t: hexagon(max(widths[i], 0.0004), 0.0030 * (0.5 + 0.5 * (1 - i / 5.0)) + 0.0004, 0.5), "steel", up=e2, caps=(True, True), smooth=False, wear=1.5)
	# The two barbs: thin tilted bars from the widest part of the blade swept back towards the socket.
	for sign in (-1, 1):
		tip = o + a * (z + 0.0085) + e1 * (sign * 0.0155)
		root = o + a * (z + 0.030) + e1 * (sign * 0.0075)
		box(mb, tip, root, 0.0052, 0.0028, "steel", up=e2, chamfer=0.0005, wear=1.5)
	return z + 0.0735


def _arrow(mb: MB, o: Vector, a: Vector, s: Vector, length: float, head: str | None, d: Detail, fletch: bool = True, from_z: float = 0.0, whipping: bool = True) -> None:
	a, s, _ = _frame(a, s)
	seg = d.pick(12, 8, 5)
	head_len = {"bodkin": 0.064, "barbed": 0.0735, None: 0.0}[head]
	shaft_end = length - head_len
	_shaft(mb, o, a, s, from_z, shaft_end + 0.012, 0.0046, seg)
	if from_z <= 0.0:
		# Horn nock: a flared end with the slot cut across it (two horns).
		sweep(mb, [o, o + a * 0.003, o + a * 0.013, o + a * 0.017], lambda i, t: circle([0.0036, 0.0058, 0.0058, 0.0046][i], seg), "horn", up=s, caps=(True, True), wear=1.2)
		slot = d.pick(1, 1, 0)
		if slot:
			box(mb, o + a * 0.000, o + a * 0.008, 0.0010, 0.0140, "iron", up=s.cross(a), wear=0.0, dirt=2.0)
	if fletch:
		f0, f1 = 0.034, 0.174
		if f1 > from_z:
			_vanes(mb, o, a, s, max(f0, from_z), f1, 3, 0.0125, 0.0042, 0.9, d.pick(8, 4, 2))
			if whipping and from_z <= f0 + 1e-6:
				for z in (f0 - 0.001, f1 - 0.007):
					sweep(mb, [o + a * z, o + a * (z + 0.007)], lambda i, t: circle(0.0054, seg), "linen", up=s, caps=(True, True), wear=0.2)
	if head == "bodkin":
		_head_bodkin(mb, o, a, s, shaft_end, d)
	elif head == "barbed":
		_head_barbed(mb, o, a, s, shaft_end, d)


def _projectile(head: str, length: float, d: Detail) -> Model:
	m = Model()
	_arrow(m.mb, G(0, 0, 0), G(0, 0, 1), G(0, 1, 0), length, head, d)
	m.marker("Nock", G(0, 0, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("Tip", G(0, 0, length), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("CenterOfMass", G(0, 0, length * 0.55), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.hull("Body", capsule_points(G(0, 0, 0.01), G(0, 0, length - 0.01), 0.008, 6))
	return m


def build_arrow_bodkin(d: Detail, state=None) -> Model:
	return _projectile("bodkin", 0.76, d)


def build_arrow_barbed(d: Detail, state=None) -> Model:
	return _projectile("barbed", 0.76, d)


def build_bolt(d: Detail, state=None) -> Model:
	"""Crossbow quarrel: beech shaft, two low vanes, a square-section quarrel head, nock end flat (the string pushes on it)."""
	m = Model()
	mb = m.mb
	o, a, s = G(0, 0, 0), G(0, 0, 1), G(0, 1, 0)
	seg = d.pick(14, 10, 6)
	length, head_len = 0.345, 0.050
	sweep(mb, [o + a * (0.002 + 0.0 * k) + a * (length - head_len + 0.010 - 0.002) * k / 8 for k in range(9)], lambda i, t: circle(0.0050 + 0.0010 * i / 8, seg), "ash", up=s, caps=(True, True), wear=0.9)
	sweep(mb, [o + a * 0.001, o + a * 0.009], lambda i, t: circle(0.0042, seg), "iron", up=s, caps=(True, True), wear=0.2, dirt=2.0)
	_vanes(mb, o, a, s, 0.012, 0.082, 2, 0.0085, 0.0052, 0.0, d.pick(6, 3, 2), math.pi / 2)
	z = length - head_len
	lathe(mb, [(0.0062, 0.0, 'c'), (0.0075, 0.012, 'c')], "iron", o + a * z, a, d.pick(14, 10, 6), ref=s, wear=1.3)
	lathe(mb, [(0.0086, 0.012, 'c'), (0.0100, 0.024, 'c'), (0.0, 0.050, 'c')], "steel", o + a * z, a, 4, ref=s, smooth=False, wear=1.4)
	m.marker("Nock", G(0, 0, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("Tip", G(0, 0, length), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("CenterOfMass", G(0, 0, length * 0.58), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.hull("Body", capsule_points(G(0, 0, 0.01), G(0, 0, length - 0.01), 0.008, 6))
	return m


def build_arrow_bag(d: Detail, state=None) -> Model:
	"""Origin at the middle of the mouth of the bag, +Y up. The bag hangs from the belt on the right hip, the arrows go in with the
	head down: the nocks and the fletchings stand above the mouth, the hand takes them there."""
	m = Model()
	mb = m.mb
	seg = d.pick(16, 10, 7)
	# The bag: linen, a tapered tube closed at the bottom, a wrinkle by an irregular radius.
	prof = [(0.0, -0.395), (0.040, -0.392), (0.060, -0.365), (0.070, -0.30), (0.078, -0.20), (0.083, -0.10), (0.085, -0.04), (0.084, -0.005)]
	lathe(mb, prof, "linen", G(0, 0, 0), G(0, 1, 0), seg, ref=G(0, 0, 1), scale=(0.88, 1.0), wear=0.3, dirt=1.4)
	# Leather: the mouth (a band), the bottom cap and a belt loop at the back.
	lathe(mb, [(0.0905, -0.058, 'c'), (0.0925, -0.050), (0.0925, 0.012), (0.0905, 0.016, 'c')], "leather_tan", G(0, 0, 0), G(0, 1, 0), seg, ref=G(0, 0, 1), scale=(0.88, 1.0), wear=1.0)
	lathe(mb, [(0.0, -0.402), (0.040, -0.400, 'c'), (0.064, -0.372, 'c'), (0.060, -0.352, 'c')], "leather_dark", G(0, 0, 0), G(0, 1, 0), seg, ref=G(0, 0, 1), scale=(0.88, 1.0), wear=1.0)
	back = -0.092
	loop = polyline_rounded([G(0, 0.040, back - 0.004), G(0, 0.040, back - 0.026), G(0, -0.120, back - 0.026), G(0, -0.120, back - 0.004)], 0.012, d.pick(3, 2, 1))
	sweep(mb, loop, lambda i, t: rect(0.034, 0.005, 0.0008), "leather_dark", up=G(1, 0, 0), caps=(True, True), smooth=False, wear=1.0)
	# The arrows: shafts with fletching (the heads are inside), spread a little in the mouth.
	count = d.pick(10, 6, 4)
	for k in range(count):
		ang = _BAG_ANGLES[k]
		radius = 0.018 + 0.026 * ((k * 5) % 4) / 3.0
		lean = 0.020 + 0.012 * (k % 3)
		base = G(radius * math.cos(ang), -0.010, radius * math.sin(ang) * 0.88)
		axis = G(lean * math.cos(ang + 0.7), 1.0, lean * math.sin(ang + 0.7))
		a = axis.normalized()
		nock = base + a * (0.40 + 0.012 * (k % 4))
		# The nock is `nock`; the axis points from the nock towards the head (down). Only the 46 cm from the nock are modelled:
		# the part above the mouth and a little below it (the rest is inside the bag).
		_arrow(mb, nock, -a, G(1, 0, 0) if abs(a.x) < 0.9 else G(0, 0, 1), 0.46, None, Detail(min(d.level + 1, 2)), True, 0.0, d.level == 0)
	m.marker("BeltLoop", G(0, -0.04, back - 0.026), up=G(0, 1, 0), forward=G(0, 0, -1))
	m.marker("ArrowDraw", G(0, 0.40, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("Grip", G(0, 0.34, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.hull("Bag", [G(0.075 * math.cos(2 * math.pi * k / 10), y, 0.066 * math.sin(2 * math.pi * k / 10)) for k in range(10) for y in (-0.39, -0.02)])
	m.hull("Arrows", [G(0.05 * math.cos(2 * math.pi * k / 8), y, 0.05 * math.sin(2 * math.pi * k / 8)) for k in range(8) for y in (0.0, 0.40)])
	return m
