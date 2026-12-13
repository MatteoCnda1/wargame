"""The 15th-century crossbow of phase 2b (V1) and its cranequin.

Crossbow: steel prod (the bow) in a walnut stock, a stirrup of forged iron at the front, a horn nut (the roller that holds the
string) in an iron-plated slot, a long iron trigger lever under the stock, hemp string, linen bridle cords. It is spanned with
a cranequin (rack and pinion with a crank), which is the method chosen for this model (see docs/ASSET_PIPELINE.md 3.7): a
steel prod of this size (150 to 400 kg of draw) cannot be spanned by hand or with a belt claw, and the cranequin is the
spanning device of the 15th-century infantry and hunting crossbow. The cranequin is a separate model.

Axes: shooting direction +Z, stock along Z, prod along X, up +Y. Origin: the centre of the nut on the top of the stock (the
rail where the bolt lies is the plane y = 0). Butt at z = -0.36, prod at z = +0.24, stirrup in front at z = +0.36.

Two states with the same topology (blend shape `string_spanned` in Godot): relaxed (the string taut between the tips of the
prod, 10 cm in front of the prod's centre line towards the shooter) and spanned (the string held by the nut: the prod is bent
more, the string keeps the same length: the bend is solved for it, the way wl_bow.py does).
"""
import math

from wl_lib import *  # noqa: F401,F403

STATES = {"crossbow": {"string_spanned": "spanned"}}

PROD_Z = 0.24  # centre line of the prod
PROD_Y = 0.0075  # height of the string and of the prod (bolt axis)
HALF = 0.37  # arc length from the middle of the prod to a tip
BRACE = 0.10  # string to prod centre line, relaxed
NUT_Z = 0.0
KINK_Z = -0.014  # the string held by the nut, spanned
NOCK_OFFSET = 0.012


def _smooth(a: float, b: float, x: float) -> float:
	t = min(1.0, max(0.0, (x - a) / (b - a)))
	return t * t * (3.0 - 2.0 * t)


def _half_prod(bend: float, count: int) -> tuple:
	"""Right half of the prod: points (x, z relative to the centre line) and tangents. The bend is shared by the arm, the
	middle (the part held in the stock) being stiff."""
	pts, tans = [], []
	x = z = angle = 0.0
	ds = HALF / (count - 1)
	for i in range(count):
		s = i * ds
		pts.append(G(x, PROD_Y, PROD_Z + z))
		tans.append(G(math.cos(angle), 0, -math.sin(angle)))
		angle += bend * _smooth(0.03, 0.17, s + ds / 2) * ds
		x += math.cos(angle) * ds
		z -= math.sin(angle) * ds
	return pts, tans


def _end(bend: float) -> Vector:
	pts, tans = _half_prod(bend, 96)
	return pts[-1] + tans[-1] * NOCK_OFFSET


def _solve() -> tuple:
	lo, hi = 0.0, 8.0
	for _ in range(60):
		mid = (lo + hi) / 2
		if PROD_Z - _end(mid).z < BRACE:
			lo = mid
		else:
			hi = mid
	relaxed = (lo + hi) / 2
	length = 2.0 * _end(relaxed).x
	lo, hi = relaxed, relaxed * 5.0
	for _ in range(60):
		mid = (lo + hi) / 2
		e = _end(mid)
		if 2.0 * math.hypot(e.x, e.z - KINK_Z) > length:
			lo = mid
		else:
			hi = mid
	return relaxed, (lo + hi) / 2


BEND_RELAXED, BEND_SPANNED = _solve()

# Stock: (z, top, bottom, width) along the stock; the top is the plane of the rail (y = 0) except at the butt.
STOCK = [(-0.36, 0.014, -0.094, 0.050), (-0.31, 0.008, -0.090, 0.047), (-0.22, 0.0, -0.078, 0.044), (-0.12, 0.0, -0.064, 0.041),
	(-0.03, 0.0, -0.057, 0.042), (0.06, 0.0, -0.051, 0.040), (0.17, 0.0, -0.050, 0.043), (0.24, 0.0, -0.053, 0.050), (0.31, 0.0, -0.051, 0.045)]


def _stock_at(z: float) -> tuple:
	for a, b in zip(STOCK, STOCK[1:]):
		if a[0] <= z <= b[0]:
			t = (z - a[0]) / (b[0] - a[0])
			return tuple(a[k] + (b[k] - a[k]) * t for k in (1, 2, 3))
	return STOCK[-1][1:]


def build_crossbow(d: Detail, state=None) -> Model:
	m = Model()
	mb = m.mb
	spanned = state == "spanned"
	bend = BEND_SPANNED if spanned else BEND_RELAXED
	# --- Stock: walnut, chamfered, a leather pad on the butt, a horn rail on top and horn inlays where the hands go.
	steps = d.pick(3, 2, 1)
	zs = []
	for a, b in zip(STOCK, STOCK[1:]):
		for k in range(steps):
			zs.append(a[0] + (b[0] - a[0]) * k / steps)
	zs.append(STOCK[-1][0])
	path, dims = [], []
	for z in zs:
		top, bottom, width = _stock_at(z)
		path.append(G(0, (top + bottom) / 2, z))
		dims.append((width, top - bottom))
	sweep(mb, path, lambda i, t: rect(dims[i][0], dims[i][1], 0.006), "walnut", up=G(0, 1, 0), caps=(True, True), smooth=False, wear=1.0)
	sweep(mb, [G(0, -0.047, -0.362), G(0, -0.047, -0.352)], rect(0.052, 0.112, 0.004), "leather_dark", smooth=False)
	# Rail: a strip of horn on top from the nut to the prod, and two thin horn inlays on the sides of the grip.
	box(mb, G(0, 0.0015, 0.005), G(0, 0.0015, 0.26), 0.022, 0.003, "horn", up=G(0, 1, 0), chamfer=0.0007)
	for sx in (-1, 1):
		box(mb, G(sx * 0.0212, -0.030, -0.205), G(sx * 0.0212, -0.030, -0.095), 0.006, 0.0016, "horn", up=G(1, 0, 0), chamfer=0.0005)
		box(mb, G(sx * 0.0212, -0.030, 0.060), G(sx * 0.0212, -0.030, 0.150), 0.006, 0.0016, "horn", up=G(1, 0, 0), chamfer=0.0005)
	# --- Nut: a roller of horn in an iron-plated slot.
	nut = 0.0105
	cyl(mb, G(-0.0165, 0.0030, NUT_Z), G(0.0165, 0.0030, NUT_Z), nut, nut, d.pick(14, 10, 6), "horn", up=G(0, 1, 0))
	for sx in (-1, 1):
		cyl(mb, G(sx * 0.0185, 0.0030, NUT_Z), G(sx * 0.0215, 0.0030, NUT_Z), 0.0165, 0.0165, d.pick(16, 10, 6), "iron", up=G(0, 1, 0), wear=1.2)
		cyl(mb, G(sx * 0.0215, 0.0030, NUT_Z), G(sx * 0.0232, 0.0030, NUT_Z), 0.0042, 0.0042, d.pick(8, 6, 4), "iron", up=G(0, 1, 0))
	# --- Trigger: a long iron lever hinged under the nut.
	lever = polyline_rounded([G(0, -0.048, -0.002), G(0, -0.083, -0.030), G(0, -0.090, -0.19)], 0.03, d.pick(5, 3, 1))
	sweep(mb, lever, lambda i, t: rect(0.007, 0.016 - 0.007 * t, 0.0012), "iron", up=G(1, 0, 0), caps=(True, True), smooth=False, wear=1.2)
	box(mb, G(0, -0.028, -0.001), G(0, -0.056, -0.001), 0.012, 0.009, "iron", up=G(1, 0, 0))
	# --- Prod: steel, curved, thicker at the middle; bound to the stock with leather and two bridle cords of linen.
	count = d.pick(26, 12, 6)
	half, tans = _half_prod(bend, count)
	full = [G(-p.x, p.y, p.z) for p in reversed(half)] + half[1:]
	span = len(half) - 1

	def prod_section(i: int, t: float) -> list:
		f = abs(i - span) / span
		return rect(0.0125 - 0.0058 * f, 0.031 - 0.0150 * f ** 1.1, 0.0022)

	sweep(mb, full, prod_section, "steel", up=G(0, 1, 0), caps=(True, True), smooth=False, wear=1.0)
	tip_pts = []
	for sign, tip, tan in ((-1, full[0], G(-tans[-1].x, 0, tans[-1].z)), (1, full[-1], tans[-1])):
		cap_a, cap_b = tip - tan * 0.006, tip + tan * 0.016
		sweep(mb, [cap_a, tip + tan * 0.002, cap_b], lambda i, t: circle([0.0075, 0.0085, 0.0042][i], d.pick(8, 6, 4)), "iron", up=G(0, 1, 0), caps=(True, True), wear=1.1)
		tip_pts.append(tip + tan * NOCK_OFFSET)
	sweep(mb, [G(-0.036, PROD_Y, PROD_Z), G(0.036, PROD_Y, PROD_Z)], rect(0.0165, 0.0405, 0.002), "leather_dark", up=G(0, 1, 0), caps=(True, True), smooth=False)
	for sx in (-1, 1):
		a = G(sx * 0.052, PROD_Y, PROD_Z - 0.0075)
		b = G(sx * 0.030, -0.002, PROD_Z - 0.06)
		sweep(mb, [a, (a + b) / 2 + G(0, 0.0, -0.002), b], lambda i, t: circle(0.0036, d.pick(6, 4, 3)), "linen", caps=(True, True), wear=0.2)
	# --- Stirrup: an oval iron ring in the XY plane in front of the prod, held to the stock by two prongs.
	ring_z, ring_c = 0.362, G(0, -0.030, 0.362)
	rx, ry = 0.068, 0.094
	n = d.pick(28, 16, 10)
	ring = [ring_c + G(rx * math.cos(2 * math.pi * k / n), ry * math.sin(2 * math.pi * k / n), 0) for k in range(n)]
	sweep(mb, ring, lambda i, t: circle(0.0078, d.pick(8, 6, 4)), "iron", up=G(0, 0, 1), closed_path=True, wear=1.2)
	box(mb, G(0, ring_c.y + ry - 0.003, ring_z), G(0, -0.002, 0.292), 0.015, 0.009, "iron", up=G(1, 0, 0), chamfer=0.0015, wear=1.2)
	box(mb, G(0, ring_c.y - ry + 0.003, ring_z), G(0, -0.046, 0.292), 0.015, 0.009, "iron", up=G(1, 0, 0), chamfer=0.0015, wear=1.2)
	# --- String: hemp, served at the middle; relaxed it is straight between the nocks of the prod, spanned it is held by the nut.
	e_left, e_right = tip_pts
	kink = G(0, PROD_Y, KINK_Z if spanned else e_right.z)
	to_l, to_r = (e_left - kink).normalized(), (e_right - kink).normalized()
	spath = [e_left, kink + to_l * 0.055, kink + to_l * 0.050, kink, kink + to_r * 0.050, kink + to_r * 0.055, e_right]
	radii = [0.0021, 0.0021, 0.0030, 0.0030, 0.0030, 0.0021, 0.0021]
	sweep(mb, spath, lambda i, t: circle(radii[i], d.pick(6, 4, 3)), "linen", up=G(0, 1, 0), caps=(True, True), wear=0.2, dirt=0.5)
	# --- Markers.
	m.marker("Grip", G(0, -0.032, -0.125), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("GripOff", G(0, -0.028, 0.105), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("Shoulder", G(0, -0.040, -0.362), up=G(0, 1, 0), forward=G(0, 0, -1))
	m.marker("BoltRest", G(0, 0.003, KINK_Z), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("Nut", G(0, 0.0030, NUT_Z), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("TriggerPoint", G(0, -0.090, -0.165), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("StringCentre", G(0, PROD_Y, _end(BEND_RELAXED).z), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("StringCentreSpanned", G(0, PROD_Y, KINK_Z), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("CranequinMount", G(0, 0.0, -0.285), up=G(0, 1, 0), forward=G(0, 0, 1))
	# --- Collision: stock, a hull per half of the prod, stirrup.
	m.hull("Stock", [G(sx * 0.024, y, z) for sx in (-1, 1) for (y, z) in ((0.014, -0.36), (-0.094, -0.36), (0.0, 0.31), (-0.051, 0.31), (-0.09, -0.19), (-0.06, 0.05))])
	for name, pts_half in (("ProdLeft", [G(-p.x, p.y, p.z) for p in half]), ("ProdRight", half)):
		hull_pts = []
		for p in pts_half:
			hull_pts += [p + G(0, sy * 0.016, sz * 0.007) for sy in (-1, 1) for sz in (-1, 1)]
		m.hull(name, hull_pts)
	m.hull("Stirrup", [ring_c + G(sx * (rx + 0.008), sy * (ry + 0.008), sz * 0.008) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)])
	return m


# --- Cranequin -----------------------------------------------------------------------------------------------------------

def build_cranequin(d: Detail, state=None) -> Model:
	"""Origin at the rear mount (the loop that is tied to the stock), the rack along +Z, the crank on the right (+X).
	Rack bar with teeth, a housing of two iron plates around the pinion, a crank with a wooden handle, and at the front the
	two claws (the cord hooks) that hook the string."""
	m = Model()
	mb = m.mb
	seg = d.pick(16, 10, 6)
	# Rear mount: an iron eye lying flat (the loop is tied to the stock).
	ring = [G(0.0135 * math.cos(2 * math.pi * k / seg), 0.0, 0.0125 + 0.0135 * math.sin(2 * math.pi * k / seg)) for k in range(seg)]
	sweep(mb, ring, lambda i, t: circle(0.0042, d.pick(6, 4, 3)), "iron", up=G(0, 1, 0), closed_path=True, wear=1.2)
	# Rack: a bar of iron with teeth on its top face.
	z0, z1 = 0.030, 0.392
	box(mb, G(0, 0.0, z0), G(0, 0.0, z1), 0.024, 0.013, "iron", up=G(0, 1, 0), chamfer=0.0015, wear=1.3)
	teeth = d.pick(18, 8, 0)
	for k in range(teeth):
		z = z0 + 0.020 + (z1 - z0 - 0.060) * k / max(teeth - 1, 1)
		box(mb, G(0, 0.0065, z), G(0, 0.0105, z), 0.016, 0.006, "steel", up=G(0, 0, 1), wear=1.3)
	# Housing: two iron cheek plates held by four rivets, with the pinion between them.
	for sx in (-1, 1):
		box(mb, G(sx * 0.0225, 0.004, 0.065), G(sx * 0.0225, 0.004, 0.185), 0.058, 0.007, "iron", up=G(1, 0, 0), chamfer=0.003, wear=1.3)
		for dz in (0.075, 0.175):
			for dy in (-0.017, 0.025):
				cyl(mb, G(sx * 0.0255, 0.004 + dy, dz), G(sx * 0.0290, 0.004 + dy, dz), 0.0048, 0.0036, d.pick(8, 5, 4), "steel", up=G(0, 1, 0))
	box(mb, G(0, 0.0335, 0.065), G(0, 0.0335, 0.185), 0.040, 0.007, "iron", up=G(0, 1, 0), chamfer=0.002, wear=1.3)
	# Pinion and crank: a shaft through the housing, a toothed pinion, the crank arm and a wooden handle.
	shaft_z, shaft_y = 0.125, 0.0125
	sweep(mb, [G(-0.036, shaft_y, shaft_z), G(0.097, shaft_y, shaft_z)], lambda i, t: circle(0.0072, seg), "iron", up=G(0, 1, 0), wear=1.2)
	pinion = d.pick(10, 6, 0)
	if pinion:
		prof = [(0.0, -0.014, 'c'), (0.0125, -0.014, 'c'), (0.0125, 0.014, 'c'), (0.0, 0.014, 'c')]
		lathe(mb, prof, "steel", G(0, shaft_y, shaft_z), G(1, 0, 0), pinion, ref=G(0, 1, 0), wear=1.3)
	box(mb, G(0.097, shaft_y, shaft_z), G(0.097, shaft_y + 0.078, shaft_z), 0.016, 0.009, "iron", up=G(1, 0, 0), chamfer=0.0015, wear=1.3)
	sweep(mb, [G(0.088, shaft_y + 0.078, shaft_z), G(0.100, shaft_y + 0.078, shaft_z), G(0.148, shaft_y + 0.078, shaft_z)],
		lambda i, t: circle([0.0075, 0.0105, 0.0090][i], seg), "walnut", up=G(0, 1, 0), caps=(True, True), wear=1.0)
	# Claws: two hooks at the front of the rack that take the string, and a stop plate.
	box(mb, G(0, 0.0, 0.385), G(0, 0.0, 0.400), 0.042, 0.021, "iron", up=G(0, 1, 0), chamfer=0.002, wear=1.3)
	for sx in (-1, 1):
		hook = polyline_rounded([G(sx * 0.016, 0.002, 0.395), G(sx * 0.016, 0.016, 0.402), G(sx * 0.016, 0.030, 0.388), G(sx * 0.016, 0.031, 0.372)], 0.008, d.pick(4, 3, 1))
		sweep(mb, hook, lambda i, t: rect(0.009, 0.0085, 0.0012), "iron", up=G(1, 0, 0), caps=(True, True), smooth=False, wear=1.3)
	m.marker("CranequinMount", G(0, 0, 0), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.marker("Grip", G(0.124, shaft_y + 0.078, shaft_z), up=G(1, 0, 0), forward=G(0, 0, 1))
	m.marker("StringHook", G(0, 0.022, 0.388), up=G(0, 1, 0), forward=G(0, 0, 1))
	m.hull("Rack", box_points(G(0, 0.0, 0.21), G(0.013, 0.014, 0.18)))
	m.hull("Housing", box_points(G(0, 0.018, 0.125), G(0.030, 0.034, 0.063)))
	m.hull("Crank", box_points(G(0.098, 0.052, 0.125), G(0.052, 0.045, 0.014)))
	return m
